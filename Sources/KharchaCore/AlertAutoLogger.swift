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
    private static let rejectionWords = [
        "declined", "failed", "unsuccessful", "not successful", "cancelled",
        "canceled", "not processed", "insufficient balance",
        "offer", "coupon", "discount", "reward points", "cashback offer",
        "cashback on", "win ", "won "
    ]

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

        let lower = trimmed.lowercased()
        if rejectionWords.contains(where: { lower.contains($0) }) {
            return AutoLogResult(status: .ignored, reason: "Declined or failed payments are not recorded.")
        }

        let draft = AlertParser(now: now, calendar: calendar, rules: rules).parse(trimmed)
        guard draft.amountConfidence == .detected, draft.amount > 0 else {
            return AutoLogResult(status: .ignored, reason: "No transaction amount was found, so this message was ignored.")
        }
        guard draft.directionConfidence == .detected else {
            return AutoLogResult(status: .ignored, reason: "This did not look like a debit, credit or refund alert, so it was ignored.")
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

        if DuplicateDetector.duplicate(of: entry, in: existing) != nil {
            return AutoLogResult(status: .duplicate, reason: "Already recorded — skipped duplicate.")
        }
        return AutoLogResult(status: .ready, entry: entry)
    }
}
