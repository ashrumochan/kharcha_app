import Foundation

public enum AutoLogStatus: Equatable, Sendable {
    case ready
    case duplicate
    case ignored
}

public struct AutoLogResult: Equatable, Sendable {
    public var status: AutoLogStatus
    public var entry: LedgerEntry?
    public var reason: String

    public init(status: AutoLogStatus, entry: LedgerEntry? = nil, reason: String = "") {
        self.status = status
        self.entry = entry
        self.reason = reason
    }
}

/// Turns alert text handed over by a Shortcuts Message automation into a
/// transaction. It is deliberately strict: only messages where both an amount
/// and a debit/credit/refund direction are clearly detected are accepted, so
/// OTPs, promotions, balance alerts and declined payments are ignored.
public enum AlertAutoLogger {
    /// Words that mean a payment did not happen. They are still ignored for
    /// refunds, because a real refund alert can mention a failed transaction.
    private static let failureWords = [
        "declined", "failed", "unsuccessful", "rejected", "not successful", "cancelled",
        "canceled", "not processed", "insufficient balance",
        "could not be processed", "cannot be processed", "could not be credited",
        "could not be completed", "unable to process",
        "not debited", "not charged", "not deducted", "not paid", "not completed",
        "not credited", "not deposited", "not received", "not transferred",
        "not authorised", "not authorized", "not approved", "not yet", "yet to be",
        "not used"
    ]

    /// Successful alerts sometimes append advice such as "If the transaction
    /// failed, the amount will be credited back". Do not treat that footer as
    /// a failed payment.
    private static let conditionalFailure = #"\b(?:if|in\s+case(?:\s+of)?|should)\b[^.!?\n]{0,80}\b(?:failed|declined|unsuccessful|cancelled|canceled|not\s+successful|not\s+credited|not\s+received|not\s+processed)\b[^.!?\n]*"#

    /// A completed refund can mention the failed purchase it reverses, for
    /// example "refund for your failed transaction was credited". Remove only
    /// that origin phrase before checking failure wording for refunds.
    private static let refundOriginFailure = #"\b(?:failed|declined|unsuccessful|cancelled|canceled)\s+(?:[a-z0-9]+\s+){0,2}(?:transaction|transactions|payment|payments|purchase|purchases|txn|order|orders)\b"#

    private static let nonTransactionWords = [
        "offer", "coupon", "discount", "reward points", "cashback offer",
        "cashback on", "win", "won",
        "pending", "initiated", "scheduled", "will be", "request to pay",
        "payment request", "collect request", "request for payment",
        "eligible", "eligibility", "voucher", "assured", "no amount", "no money"
    ]

    /// Genuine bank alerts can end with safety advice such as "Never share your
    /// OTP" or "No OTP is required". Remove those clauses before rejecting any
    /// message that still talks about an OTP or one-time password.
    private static let otpSafetyFooter = #"\b(?:never|do\s+not|don't|does\s+not|doesn't|will\s+never|will\s+not|won't|not)\s+(?:share|disclose|reveal|provide|ask|request|call|contact|need|require)s?[^.!?\n]{0,100}\b(?:otp|one[- ]time\s+(?:password|pin|code)|pin|password)\b[^.!?\n]*"#
    private static let otpNotRequired = #"\b(?:no\s+)?(?:otp|one[- ]time\s+(?:password|pin|code))\s+(?:is\s+)?not\s+(?:required|needed)\b|\bno\s+otp\b"#
    private static let otpKeywords = #"\b(?:otp|one[- ]time\s+(?:password|pin|code))\b"#

    /// Whole-word matching avoids rejecting merchants such as "Hotpot" (contains
    /// "otp") or "Darwin Cafe" (contains "win").
    private static func containsPhrase(_ phrase: String, in text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        return text.range(
            of: "(?<![a-z0-9])\(escaped)s?(?![a-z0-9])",
            options: .regularExpression
        ) != nil
    }

    private static func receivedPreview(_ text: String, limit: Int = 90) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > limit else { return collapsed }
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    public static func prepare(
        text: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        rules: [String: SpendCategory] = [:],
        existing: [LedgerEntry] = []
    ) -> AutoLogResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return AutoLogResult(status: .ignored, reason: "No alert text was provided.")
        }

        // Successful alerts often append advice such as "If the transaction
        // failed, the amount will be credited back." Strip that conditional
        // clause before checking for pending wording, parsing direction, or
        // scanning for failure words.
        let transactionText = trimmed.replacingOccurrences(
            of: conditionalFailure,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        let lower = transactionText
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        if nonTransactionWords.contains(where: { containsPhrase($0, in: lower) }) {
            return AutoLogResult(status: .ignored, reason: "OTPs, promotions, requests and pending alerts are not recorded.")
        }
        let otpContext = lower
            .replacingOccurrences(of: otpSafetyFooter, with: "", options: .regularExpression)
            .replacingOccurrences(of: otpNotRequired, with: "", options: .regularExpression)
        if otpContext.range(of: otpKeywords, options: .regularExpression) != nil {
            return AutoLogResult(status: .ignored, reason: "One-time password messages are not recorded.")
        }
        let promotion = #"\bcashback\s+(?:is\s+)?(?:available|up to)\b|\b(?:get|earn|win|avail)\b.{0,60}\b(?:cashback|rewards?)\b|\bon\s+successful\s+(?:purchase|payment|transaction)\b|\b(?:can|could|may|might)\s+be\s+(?:used|charged|availed|earned|redeemed)\b|\d+\s*%\s*(?:back|cashback|off|savings?)\b|\bwhen\s+(?:[a-z0-9]+\s+){0,3}(?:use|used|spend|shop|pay|charged)\b"#
        if lower.range(of: promotion, options: .regularExpression) != nil {
            return AutoLogResult(status: .ignored, reason: "Promotional messages are not recorded.")
        }

        let draft = AlertParser(now: now, calendar: calendar, rules: rules).parse(transactionText)
        // A real refund alert may say "refund for your failed transaction was
        // credited"; ignore only failure wording that describes the old
        // purchase, not a failed refund itself.
        let failureContext: String
        if draft.direction == .refund {
            failureContext = lower.replacingOccurrences(
                of: refundOriginFailure,
                with: "",
                options: .regularExpression
            )
        } else {
            failureContext = lower
        }
        if failureWords.contains(where: { containsPhrase($0, in: failureContext) }) {
            return AutoLogResult(status: .ignored, reason: "Declined or failed payments are not recorded.")
        }
        guard draft.amountConfidence == .detected, draft.amount > 0 else {
            let preview = receivedPreview(transactionText)
            return AutoLogResult(
                status: .ignored,
                reason: "No transaction amount was found in the received text (\"\(preview)\"), so this message was ignored."
            )
        }
        guard draft.directionConfidence == .detected else {
            return AutoLogResult(status: .ignored, reason: "This did not look like a debit, credit or refund alert, so it was ignored.")
        }
        // A payment or cashback mention alone does not establish completion.
        let completed = #"\b(?:debited|credited|spent|paid|sent|transferred|charged|withdrawn|purchased|deducted|deposited|received|refunded|reversed)\b|\b(?:has\s+been|have\s+been|was|were|is|are)\s+used\s+(?:at|for|on|with)\b|\bused\s+(?:at|for|on|with)\b[^!\n]{0,40}(?:₹|rs\.?|inr)|\b(?:payment|transaction|purchase)\b[^!\n]{0,120}\b(?:was|is|has been|have been|were)\s+(?:successfully\s+)?(?:successful|completed|processed)\b(?:\s+successfully)?|\bsuccessfully\s+(?:completed|processed|paid|debited|credited|sent|transferred)\b|\b(?:refund|reversal)\b[^!\n]{0,100}\b(?:has\s+been|have\s+been|was|were|is)?\s*(?:successfully\s+)?(?:completed|credited|successful)\b(?:\s+successfully)?|\b(?:refund|reversal)\b[^!\n]{0,100}\b(?<!being )(?<!not )processed\b(?:\s+successfully)?"#
        guard lower.range(of: completed, options: .regularExpression) != nil else {
            return AutoLogResult(status: .ignored, reason: "No completed transaction was found.")
        }

        let merchant = draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = LedgerEntry(
            amount: draft.amount,
            occurredAt: draft.occurredAt,
            merchant: merchant.isEmpty ? "Unknown" : merchant,
            paymentMethod: draft.paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: "",
            category: draft.category,
            direction: draft.direction,
            source: .automation,
            rawAlertText: trimmed
        )

        if DuplicateDetector.confirmedDuplicate(of: entry, in: existing) != nil {
            return AutoLogResult(status: .duplicate, reason: "Already recorded — skipped duplicate.")
        }
        return AutoLogResult(status: .ready, entry: entry)
    }
}
