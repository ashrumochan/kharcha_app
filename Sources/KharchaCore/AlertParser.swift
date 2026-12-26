import Foundation

/// Rule-based parser for common Indian bank, UPI, card and wallet alerts.
/// It never uses the network; every detected field carries a confidence value
/// so the review screen can show what was found versus assumed.
public struct AlertParser: Sendable {
    private static let regexCache = NSCache<NSString, NSRegularExpression>()
    /// Common Indian UPI handle endings; used to avoid treating a customer-care
    /// email address in an alert footer as a UPI payment.
    private static let upiSuffixes = #"(?:ok[a-z0-9]+|ybl|ibl|axl|apl|upi|paytm|wa[a-z0-9]+|jio[a-z0-9]*|freecharge|barodampay|barodacb|kotak|kmbl|yesbank|yesg|idfcbank|idfcfirst|federal|rbl|cnrb|airtel[a-z]*|mobikwik|payu|icici|sbi|hdfcbank|axisbank)"#

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        let key = pattern as NSString
        if let cached = regexCache.object(forKey: key) { return cached }
        guard let compiled = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        regexCache.setObject(compiled, forKey: key)
        return compiled
    }
    public var now: Date
    public var calendar: Calendar
    public var rules: [String: SpendCategory]

    public init(
        now: Date = Date(),
        calendar: Calendar = .current,
        rules: [String: SpendCategory] = [:]
    ) {
        self.now = now
        self.calendar = calendar
        self.rules = rules
    }

    public func parse(_ text: String) -> TransactionDraft {
        let cleaned = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let (direction, directionConfidence) = detectDirection(cleaned)
        let amountHit = preferredAmount(in: cleaned, direction: direction)
        let dateHit = detectDate(in: cleaned)
        let merchantHit = detectMerchant(in: cleaned)
        let payment = detectPayment(in: cleaned)
        let occurredAt = dateHit?.date ?? now
        let category = CategoryEngine.suggest(
            merchant: merchantHit?.name ?? "",
            text: cleaned,
            direction: direction,
            rules: rules
        )

        return TransactionDraft(
            amount: amountHit?.value ?? 0,
            occurredAt: occurredAt,
            merchant: merchantHit?.name ?? "",
            paymentMethod: payment.value,
            notes: "",
            category: category,
            direction: direction,
            rawText: text.trimmingCharacters(in: .whitespacesAndNewlines),
            amountConfidence: amountHit == nil ? .missing : .detected,
            dateConfidence: dateHit == nil ? .assumed : .detected,
            timeConfidence: dateHit?.timeFound == true ? .detected : .assumed,
            merchantConfidence: merchantHit == nil ? .missing : .detected,
            paymentConfidence: payment.found ? .detected : .missing,
            directionConfidence: directionConfidence
        )
    }

    // MARK: - Direction

    private func detectDirection(_ text: String) -> (TransactionDirection, DetectionConfidence) {
        let lower = text.lowercased()
        let debitPattern = #"\b(?:debited|debit(?!\s*card)|spent|paid|sent|charged|withdrawn|purchase|deducted|transferred|payment|autopay|auto-pay|used\s+(?:at|for|on|with))\b"#

        // A footer such as "Refund of failed transaction will be credited" is
        // not a refund transaction when a debit already happened earlier.
        let refundPattern = #"\b(?:refunded|reversed|refund\s+(?:of|for|was|has|credited|received)|reversal\s+(?:of|for|was|has|credited))\b|\brefund\s*(?=₹|rs\.?\s*\d|inr\s*\d)"#
        if let refundLocation = firstMatchLocation(pattern: refundPattern, in: lower) {
            let debitLocation = firstMatchLocation(pattern: debitPattern, in: lower)
            if debitLocation == nil || refundLocation <= debitLocation! {
                return (.refund, .detected)
            }
        }

        // "Payment of Rs 500 received from X" is incoming money even though the
        // word "payment" appears earlier than "received".
        if lower.range(
            of: #"\bpayment\b[^!\n]{0,60}\breceived\b|\breceived\s+payment\b"#,
            options: .regularExpression
        ) != nil {
            return (.credit, .detected)
        }

        // "credit card" describes a payment method, not incoming money.
        let creditPattern = #"\b(?:credited|credit(?!\s*card)|received|deposited)\b"#
        let creditIndex = firstMatchLocation(pattern: creditPattern, in: lower)
        let debitIndex = firstMatchLocation(pattern: debitPattern, in: lower)

        switch (creditIndex, debitIndex) {
        case let (credit?, debit?) where credit < debit:
            return (.credit, .detected)
        case (_?, _?):
            return (.debit, .detected)
        case (_?, nil):
            return (.credit, .detected)
        case (nil, _?):
            return (.debit, .detected)
        default:
            return (.debit, .assumed)
        }
    }

    private func firstMatchLocation(pattern: String, in text: String) -> Int? {
        guard let regex = Self.regex(pattern) else {
            return nil
        }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.firstMatch(in: text, range: range)?.range.location
    }

    // MARK: - Amount

    private struct AmountHit {
        var value: Decimal
        var location: Int
    }

    private func preferredAmount(in text: String, direction: TransactionDirection) -> AmountHit? {
        let pattern = #"(?:₹\s*|Rs\.?\s*|INR\.?\s*)(\d{1,3}(?:,\d{2,3})+|\d+)(?:\.(\d{1,2}))?"#
        let hits = captures(pattern, in: text).compactMap { match -> AmountHit? in
            guard match.groups.count > 1 else { return nil }
            let number = match.groups[1] + (match.groups.count > 2 && !match.groups[2].isEmpty ? ".\(match.groups[2])" : "")
            guard let value = decimal(from: number), value > 0 else { return nil }
            if isBalanceContext(text, location: match.location) { return nil }
            return AmountHit(value: value, location: match.location)
        }
        guard !hits.isEmpty else { return nil }

        // If a debit alert mentions a cashback or reward amount, prefer the
        // transaction amount rather than the reward.
        if direction == .debit {
            let spendHits = hits.filter { !isRewardContext(text, location: $0.location) }
            return spendHits.first
        }
        return hits.first
    }

    private func isBalanceContext(_ text: String, location: Int) -> Bool {
        let ns = text as NSString
        let start = max(0, location - 36)
        let prefix = ns.substring(with: NSRange(location: start, length: location - start)).lowercased()
        return prefix.range(
            of: #"\b(?:bal(?:ance)?\.?|(?:available|avl)\.?(?:\s+(?:credit\s+)?(?:bal(?:ance)?|limit|lmt)\.?)?|(?:credit\s+)?limit\.?|lmt\.?)\s*(?:is|:|=|-)?\s*$"#,
            options: .regularExpression
        ) != nil
    }

    private func isRewardContext(_ text: String, location: Int) -> Bool {
        let ns = text as NSString
        let start = max(0, location - 28)
        let prefix = ns.substring(with: NSRange(location: start, length: location - start)).lowercased()
        if prefix.range(
            of: #"\b(?:cashback|reward|discount|saved)\.?(?:\s+(?:of|worth|up to))?\s*[:=-]?\s*$"#,
            options: .regularExpression
        ) != nil {
            return true
        }
        // Also treat a postfix reward label as a reward, for example
        // "₹50 cashback on purchase of ₹500".
        let suffixLength = min(40, ns.length - location)
        guard suffixLength > 0 else { return false }
        let suffix = ns.substring(with: ns.rangeOfComposedCharacterSequences(
            for: NSRange(location: location, length: suffixLength)
        )).lowercased()
        return suffix.range(
            of: #"^(?:₹\s*|rs\.?\s*|inr\.?\s*)?[\d,]+(?:\.\d{1,2})?\s*(?:cashback|reward|discount|saved)\b"#,
            options: .regularExpression
        ) != nil
    }

    // MARK: - Date & time

    private struct DateHit {
        var date: Date
        var timeFound: Bool
    }

    private func detectDate(in text: String) -> DateHit? {
        // ISO: 2026-12-18
        if let match = captures(#"\b(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\b"#, in: text).first,
           match.groups.count >= 4,
           let date = makeDate(
               year: Int(match.groups[1]),
               month: Int(match.groups[2]),
               day: Int(match.groups[3]),
               text: text
           ) {
            return date
        }

        // Day first with a named month: 18-12-26 style handled below; 18 Dec 2026, 18Dec26, 18th December 26
        let namedDayFirst = #"\b(\d{1,2})(?:st|nd|rd|th)?[\s.,/-]*(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*[\s,./-]*(\d{2,4})\b"#
        if let match = captures(namedDayFirst, in: text).first,
           match.groups.count >= 4,
           let date = makeDate(
               year: expandYear(Int(match.groups[3])),
               month: monthNumber(match.groups[2]),
               day: Int(match.groups[1]),
               text: text
           ) {
            return date
        }

        // Month first with a named month: Dec 18, 2026
        let namedMonthFirst = #"\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*[\s.-]+(\d{1,2})(?:st|nd|rd|th)?[\s,.-]+(\d{2,4})\b"#
        if let match = captures(namedMonthFirst, in: text).first,
           match.groups.count >= 4,
           let date = makeDate(
               year: expandYear(Int(match.groups[3])),
               month: monthNumber(match.groups[1]),
               day: Int(match.groups[2]),
               text: text
           ) {
            return date
        }

        // Day first numeric (Indian convention): 18-12-26, 18/12/2026, 18.12.26
        let numeric = #"\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b"#
        if let match = captures(numeric, in: text).first, match.groups.count >= 4 {
            let first = Int(match.groups[1])
            let second = Int(match.groups[2])
            let year = expandYear(Int(match.groups[3]))
            if let date = makeDate(year: year, month: second, day: first, text: text) {
                return date
            }
            // Fall back to month-first only when the day-first reading is invalid.
            if let date = makeDate(year: year, month: first, day: second, text: text) {
                return date
            }
        }
        return nil
    }

    private func makeDate(year: Int?, month: Int?, day: Int?, text: String) -> DateHit? {
        guard let year, let month, let day, (1...12).contains(month), (1...31).contains(day) else {
            return nil
        }
        let time = detectTime(in: text)
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = time?.hour ?? 12
        components.minute = time?.minute ?? 0
        components.second = 0
        guard let date = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return DateHit(date: date, timeFound: time != nil)
    }

    private func detectTime(in text: String) -> (hour: Int, minute: Int)? {
        // 12-hour clock first so "02:35 PM" becomes 14:35.
        let amPM = #"\b(0?[1-9]|1[0-2]):([0-5]\d)(?::[0-5]\d)?\s*([AaPp])\.?[Mm]\.?\b"#
        if let match = captures(amPM, in: text).first, match.groups.count >= 4 {
            guard var hour = Int(match.groups[1]), let minute = Int(match.groups[2]) else { return nil }
            if match.groups[3].lowercased() == "p", hour < 12 { hour += 12 }
            if match.groups[3].lowercased() == "a", hour == 12 { hour = 0 }
            return (hour, minute)
        }

        let pattern = #"\b([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?\b"#
        guard let match = captures(pattern, in: text).first, match.groups.count >= 3 else { return nil }
        guard let hour = Int(match.groups[1]), let minute = Int(match.groups[2]), hour < 24 else { return nil }
        return (hour, minute)
    }

    private func expandYear(_ year: Int?) -> Int? {
        guard let year else { return nil }
        if year < 100 { return 2000 + year }
        return year
    }

    private func monthNumber(_ name: String) -> Int? {
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let prefix = name.lowercased().prefix(3)
        return months.firstIndex(of: String(prefix)).map { $0 + 1 }
    }

    // MARK: - Merchant

    private struct MerchantHit {
        var name: String
    }

    private func detectMerchant(in text: String) -> MerchantHit? {
        let handle = #"[A-Za-z0-9._-]+@"# + Self.upiSuffixes + #"(?![A-Za-z0-9-])(?!\.[A-Za-z0-9])"#
        let patterns: [(pattern: String, isInfo: Bool)] = [
            (#"\b(?:VPA|UPI\s*ID|UPI\s*Handle)\s*[:\-]?\s*([A-Za-z0-9._-]+@[A-Za-z0-9.-]+)"#, false),
            (#"\b(?:to|from)\s+(?:VPA\s+)?("# + handle + #")"#, false),
            // YES BANK card alerts put the merchant after an @, e.g.
            // "Card X1017 @UPI_RAJENDRA POOJARY 26-12-2026 10:19:08 am".
            (#"(?<![A-Za-z0-9._-])@([A-Za-z][A-Za-z0-9._-]*(?:\s+[A-Za-z][A-Za-z0-9&'.-]*){0,4}?)(?=\s+(?:(?:on|avl|avail|available|using|via|for|is|was|has|successfully|through)\b|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}\b)|\s*[.,;]|$)"#, false),
            (#"\bInfo\s*[:\-]\s*([^\n\r]+)"#, true),
            // ICICI-style alerts name the beneficiary after a semicolon:
            // "Acct XX469 debited for Rs 1.00 on 20-Dec-26; SUSMITA SETHI credited."
            (#"[;|]\s*([A-Za-z][A-Za-z0-9&'.-]*(?:\s+[A-Za-z0-9&'.-]+){0,5}?)\s+(?:credited|debited)\b"#, false),
            (#"\bfrom\s+([A-Za-z][A-Za-z0-9&'.-]*(?:\s+[A-Za-z0-9&'.-]+){0,5}?)(?=\s+(?:credited|has been|on|via|towards|for|to|is)\b|[.,;]|$)"#, false),
            (#"\b(?:paid|sent|transferred|payment|payout|money)\s+(?:to|towards)\s+([A-Za-z][A-Za-z0-9&'.-]*(?:\s+[A-Za-z0-9&'.-]+){0,5}?)(?=\s+(?:using|via|on|for|from|is|was|has|successfully|through)\b|[.,;]|$)"#, false),
            (#"\bto\s+([A-Za-z][A-Za-z0-9&'.-]*(?:\s+[A-Za-z0-9&'.-]+){0,5}?)(?=\s+(?:using|via|on|for|from|is|was|has|successfully|through)\b|[.,;]|$)"#, false),
            (#"\bat\s+([A-Za-z][A-Za-z0-9&'.-]*(?:\s+[A-Za-z0-9&'.-]+){0,5}?)(?=\s+(?:on|avl|available|using|via|for|is|was|has|successfully|through)\b|[.,;]|$)"#, false),
            (#"\bfrom\s+([A-Za-z][A-Za-z0-9&'.-]*(?:\s+[A-Za-z0-9&'.-]+){0,5}?)(?=\s+(?:credited|on|via|is|using|for)\b|[.,;]|$)"#, false)
        ]

        for entry in patterns {
            for match in captures(entry.pattern, in: text) {
                guard match.groups.count > 1 else { continue }
                if let name = sanitizeMerchant(match.groups[1], fromInfo: entry.isInfo) {
                    return MerchantHit(name: name)
                }
            }
        }
        return nil
    }

    private func sanitizeMerchant(_ raw: String, fromInfo: Bool) -> String? {
        var value = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip a leading payment rail token and trailing reference from
        // narrations such as "to NEFT Rahul Sharma-123456" or "UPI-SWIGGY-123456".
        value = value.replacingOccurrences(
            of: #"(?i)^(?:neft|imps|rtgs|upi|pos|atm|ach|nach)(?:\s+|[-:/])+(?=\S)"#,
            with: "",
            options: .regularExpression
        )
        // YES BANK alerts encode UPI merchants as "@UPI_NAME".
        value = value.replacingOccurrences(
            of: #"(?i)^upi[_:-]\s*"#,
            with: "",
            options: .regularExpression
        )
        value = value.replacingOccurrences(
            of: #"(?i)[\s/|:-]+\d{4,}\s*$"#,
            with: "",
            options: .regularExpression
        )
        // Drop trailing bank boilerplate that sometimes follows an Info field.
        value = value.replacingOccurrences(
            of: #"(?i)\s+(?:avl|avail|available|bal|balance|ref|txn|transaction|upi\s+ref|limit|lmt)\b.*$"#,
            with: "",
            options: .regularExpression
        )
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-"))

        if value.contains("@") {
            if let handle = value.split(separator: " ").first(where: { $0.contains("@") }) {
                value = String(handle)
            }
        }

        if fromInfo || value.contains("/") {
            let segments = value
                .split(whereSeparator: { $0 == "/" || $0 == "|" })
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let candidates = segments.compactMap { segment -> String? in
                let candidate = MerchantNormalizer.displayName(from: segment)
                guard isPlausibleMerchant(candidate) else { return nil }
                return candidate
            }
            if let best = candidates.max(by: { letterCount($0) < letterCount($1) }) {
                value = best
            }
        }

        let name = MerchantNormalizer.displayName(from: value)
        return isPlausibleMerchant(name) ? name : nil
    }

    private func letterCount(_ value: String) -> Int {
        value.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
    }

    private func isPlausibleMerchant(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard lower.count >= 2, lower.rangeOfCharacter(from: .letters) != nil else { return false }
        let rejected: Set<String> = [
            "your", "my", "our", "the", "a", "an", "this", "that", "his", "her", "their",
            "account", "ac", "a c", "card", "bank", "vpa", "upi", "rs", "inr", "avl", "bal",
            "balance", "available", "limit", "lmt", "payment", "successful", "success",
            "transaction", "txn", "info", "refund", "credited", "debited", "spent", "paid",
            "sent", "transfer", "wallet", "netbanking", "none", "na", "null", "customer",
            "dear", "savings", "current", "value", "date", "reference", "ref", "charges",
            "amount", "total", "rs", "inr"
        ]
        if rejected.contains(lower) { return false }
        if let first = lower.split(separator: " ").first, rejected.contains(String(first)) {
            return false
        }
        // Phrases containing "your account/card" are pronouns, not merchants.
        if lower.hasPrefix("your ") || lower.hasPrefix("my ") || lower.hasPrefix("our ") {
            return false
        }
        return true
    }

    // MARK: - Payment method

    private func detectPayment(in text: String) -> (value: String, found: Bool) {
        var account: String?
        var card: String?

        let accountPattern = #"\b(?:A/c|A/C|Acct|Account)\s*(?:no\.?|number|ending)?\s*[:#-]?\s*([*Xx•]{0,8}\d{2,10})\b"#
        if let match = captures(accountPattern, in: text).first, match.groups.count > 1 {
            account = match.groups[1]
        }

        let cardPattern = #"\b(?:card|cc)\s*(?:no\.?|number|ending)?\s*[:#-]?\s*([*Xx•]{1,8}\d{2,6}|\d{4})\b"#
        if let match = captures(cardPattern, in: text).first, match.groups.count > 1 {
            card = match.groups[1]
        }

        let lower = text.lowercased()
        let walletPattern = #"\b(paytm\s+wallet|phonepe\s+wallet|amazon\s+pay|mobikwik|freecharge|airtel\s+money|jiomoney|wallet)\b"#
        let wallet = captures(walletPattern, in: text).first?.groups.first.map(canonicalWallet)

        let handlePattern = #"[A-Za-z0-9._-]+@"# + Self.upiSuffixes + #"(?![A-Za-z0-9-])(?!\.[A-Za-z0-9])"#
        let mentionsHandle = firstMatchLocation(pattern: handlePattern, in: text) != nil
        let mentionsUPIWords = lower.range(of: #"\b(?:upi|vpa|phonepe|gpay|google\s+pay|bhim|paytm)\b"#, options: .regularExpression) != nil
        let mentionsUPI = mentionsHandle || mentionsUPIWords

        if let card {
            return ("Card \(card)", true)
        }
        if let wallet {
            return (wallet, true)
        }
        if mentionsUPI {
            if let account {
                return ("UPI · A/c \(account)", true)
            }
            return ("UPI", true)
        }
        for rail in ["NEFT", "IMPS", "RTGS"] {
            if lower.range(of: "\\b\(rail.lowercased())\\b", options: .regularExpression) != nil {
                if let account {
                    return ("\(rail) · A/c \(account)", true)
                }
                return (rail, true)
            }
        }
        if lower.range(of: #"\bcard\b"#, options: .regularExpression) != nil {
            return ("Card", true)
        }
        if let account {
            return ("A/c \(account)", true)
        }
        return ("", false)
    }

    private func canonicalWallet(_ raw: String) -> String {
        let lower = raw.lowercased().replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        switch lower {
        case "paytm wallet": return "Paytm Wallet"
        case "phonepe wallet": return "PhonePe Wallet"
        case "amazon pay": return "Amazon Pay"
        case "mobikwik": return "MobiKwik"
        case "freecharge": return "Freecharge"
        case "airtel money": return "Airtel Money"
        case "jiomoney": return "JioMoney"
        default: return "Wallet"
        }
    }

    // MARK: - Regex helpers

    private struct RegexMatch {
        var groups: [String]
        var location: Int
    }

    private func captures(_ pattern: String, in text: String) -> [RegexMatch] {
        guard let regex = Self.regex(pattern) else { return [] }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        return regex.matches(in: text, range: range).map { match in
            let groups = (0..<match.numberOfRanges).map { index -> String in
                let groupRange = match.range(at: index)
                guard groupRange.location != NSNotFound else { return "" }
                return ns.substring(with: groupRange)
            }
            return RegexMatch(groups: groups, location: match.range.location)
        }
    }

    private func decimal(from numeric: String) -> Decimal? {
        Decimal(
            string: numeric.replacingOccurrences(of: ",", with: ""),
            locale: Locale(identifier: "en_US_POSIX")
        )
    }
}
