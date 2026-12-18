import Foundation

public struct AlertParser: Sendable {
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
        let cleaned = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let (direction, directionConfidence) = detectDirection(cleaned)
        let amountHit = preferredAmount(in: cleaned)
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

    private func detectDirection(_ text: String) -> (TransactionDirection, DetectionConfidence) {
        let lower = text.lowercased()
        if lower.contains("refund") {
            return (.refund, .detected)
        }
        let creditPhrases = ["credited", "credit of", "received rs", "received inr", "received ₹", "salary"]
        let debitPhrases = ["debited", "spent", "paid", "sent ", "withdrawn", "purchase", "payment of", "upi payment"]
        let creditIndex = firstIndex(of: creditPhrases, in: lower)
        let debitIndex = firstIndex(of: debitPhrases, in: lower)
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

    private func firstIndex(of phrases: [String], in text: String) -> String.Index? {
        phrases.compactMap { text.range(of: $0)?.lowerBound }.min()
    }

    private struct AmountHit {
        var value: Decimal
        var location: Int
    }

    private func preferredAmount(in text: String) -> AmountHit? {
        let pattern = #"(?:₹\s*|Rs\.?\s*|INR\s+)(\d{1,3}(?:,\d{2,3})+|\d+)(?:\.(\d{1,2}))?"#
        let hits = captures(pattern, in: text).compactMap { match -> AmountHit? in
            guard match.groups.count > 1 else { return nil }
            let whole = match.groups[0]
            let number = match.groups[1] + (match.groups.count > 2 && !match.groups[2].isEmpty ? ".\(match.groups[2])" : "")
            guard let value = decimal(from: number) else { return nil }
            if isBalanceContext(text, location: match.location) { return nil }
            if whole.range(of: "avl", options: .caseInsensitive) != nil { return nil }
            return AmountHit(value: value, location: match.location)
        }
        return hits.min { $0.location < $1.location }
    }

    private func isBalanceContext(_ text: String, location: Int) -> Bool {
        let ns = text as NSString
        let start = max(0, location - 24)
        let prefix = ns.substring(with: NSRange(location: start, length: location - start)).lowercased()
        return prefix.contains("bal") || prefix.contains("lmt") || prefix.contains("limit") || prefix.contains("available")
    }

    private struct DateHit {
        var date: Date
        var timeFound: Bool
    }

    private func detectDate(in text: String) -> DateHit? {
        let numeric = #"\b(\d{1,2})[-/](\d{1,2})[-/](\d{2,4})\b"#
        if let match = captures(numeric, in: text).first, match.groups.count >= 4 {
            let day = Int(match.groups[1])
            let month = Int(match.groups[2])
            let year = expandYear(Int(match.groups[3]))
            if let date = makeDate(year: year, month: month, day: day, text: text) {
                return date
            }
        }

        let named = #"\b(\d{1,2})\s*(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s*[-/]?\s*(\d{2,4})\b"#
        if let match = captures(named, in: text).first, match.groups.count >= 4 {
            let day = Int(match.groups[1])
            let month = monthNumber(match.groups[2])
            let year = expandYear(Int(match.groups[3]))
            if let date = makeDate(year: year, month: month, day: day, text: text) {
                return date
            }
        }
        return nil
    }

    private func makeDate(year: Int?, month: Int?, day: Int?, text: String) -> DateHit? {
        guard let year, let month, let day else { return nil }
        let time = detectTime(in: text)
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = time?.hour ?? 12
        components.minute = time?.minute ?? 0
        components.second = 0
        guard let date = calendar.date(from: components) else { return nil }
        return DateHit(date: date, timeFound: time != nil)
    }

    private func detectTime(in text: String) -> (hour: Int, minute: Int)? {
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

    private struct MerchantHit {
        var name: String
    }

    private func detectMerchant(in text: String) -> MerchantHit? {
        let patterns = [
            #"\bVPA\s+([A-Za-z0-9._-]+@[A-Za-z0-9.-]+)"#,
            #"\bto\s+([A-Za-z0-9._-]+@[A-Za-z0-9.-]+)"#,
            #"\bat\s+([A-Za-z][A-Za-z0-9 &'.-]{1,48}?)(?=\s+(?:on|avl|ref|available|for)\b|[.]|$)"#,
            #"\bto\s+([A-Za-z][A-Za-z0-9 &'.-]{1,48}?)(?=\s+(?:via|on|is|from|for)\b|[.]|$)"#,
            #"\bInfo:\s*([A-Za-z0-9][A-Za-z0-9 &'.-]{1,48})"#,
            #"\bfrom\s+([A-Za-z][A-Za-z0-9 &'.-]{1,48}?)(?=\s+(?:credited|on|via|is)\b|[.]|$)"#
        ]
        for pattern in patterns {
            guard let match = captures(pattern, in: text).first, match.groups.count > 1 else { continue }
            let raw = match.groups[1].trimmingCharacters(in: CharacterSet(charactersIn: " .,"))
            let name = MerchantNormalizer.displayName(from: raw)
            if isPlausibleMerchant(name) {
                return MerchantHit(name: name)
            }
        }
        return nil
    }

    private func isPlausibleMerchant(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower.isEmpty || lower.count < 2 { return false }
        let rejected = ["your", "vpa", "a c", "ac", "the", "rs", "inr"]
        return !rejected.contains(lower)
    }

    private func detectPayment(in text: String) -> (value: String, found: Bool) {
        var account: String?
        var card: String?
        let accountPattern = #"\b(?:A/c|Acct|Account)\s*(?:no\.?|number)?\s*([*Xx]{0,6}\d{2,6})"#
        if let match = captures(accountPattern, in: text).first, match.groups.count > 1 {
            account = match.groups[1]
        }
        let cardPattern = #"\bCard\s+([*Xx]{2,}\d{2,6})"#
        if let match = captures(cardPattern, in: text).first, match.groups.count > 1 {
            card = match.groups[1]
        }
        let mentionsUPI = text.range(of: "upi", options: .caseInsensitive) != nil
            || text.range(of: "vpa", options: .caseInsensitive) != nil
        if let card {
            return ("Card \(card)", true)
        }
        if let account, mentionsUPI {
            return ("UPI · A/c \(account)", true)
        }
        if let account {
            return ("A/c \(account)", true)
        }
        if mentionsUPI {
            return ("UPI", true)
        }
        return ("", false)
    }

    private struct RegexMatch {
        var groups: [String]
        var location: Int
    }

    private func captures(_ pattern: String, in text: String) -> [RegexMatch] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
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
        Decimal(string: numeric.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX"))
    }
}
