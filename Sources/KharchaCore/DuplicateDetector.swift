import Foundation

/// Guards against entering the same alert twice — for example when the same
/// text is shared from Messages, delivered again by a Shortcut, or imported
/// twice from a file. It never deletes anything by itself; callers ask the user
/// before keeping a possible duplicate.
public enum DuplicateDetector {
    private struct ChargeKey: Hashable {
        var amount: Decimal
        var direction: TransactionDirection
        var merchant: String

        init(_ entry: LedgerEntry) {
            amount = entry.amount
            direction = entry.direction
            let normalized = MerchantNormalizer.key(for: entry.merchant)
            merchant = normalized.isEmpty
                ? entry.merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                : normalized
        }
    }

    private struct ChargeIndex {
        private var alerts: [ChargeKey: Set<String>] = [:]
        private var times: [ChargeKey: [Double: (first: Date, last: Date)]] = [:]

        private func bucket(_ date: Date) -> Double {
            floor(date.timeIntervalSinceReferenceDate / 300)
        }

        mutating func insert(_ entry: LedgerEntry) {
            let key = ChargeKey(entry)
            let text = normalizedAlertText(entry.rawAlertText)
            if !text.isEmpty { alerts[key, default: []].insert(text) }
            let slot = bucket(entry.occurredAt)
            if let bounds = times[key]?[slot] {
                times[key]?[slot] = (min(bounds.first, entry.occurredAt), max(bounds.last, entry.occurredAt))
            } else {
                times[key, default: [:]][slot] = (entry.occurredAt, entry.occurredAt)
            }
        }

        func contains(_ entry: LedgerEntry) -> Bool {
            let key = ChargeKey(entry)
            let text = normalizedAlertText(entry.rawAlertText)
            if !text.isEmpty, alerts[key]?.contains(text) == true { return true }
            guard let slots = times[key] else { return false }
            let date = entry.occurredAt
            let slot = bucket(date)
            if slots[slot] != nil { return true }
            if let previous = slots[slot - 1], date.timeIntervalSince(previous.last) <= 300 { return true }
            if let next = slots[slot + 1], next.first.timeIntervalSince(date) <= 300 { return true }
            return false
        }
    }

    private struct AlertKey: Hashable {
        var amount: Decimal
        var direction: TransactionDirection
        var merchant: String
        var text: String

        init?(_ entry: LedgerEntry) {
            let text = normalizedAlertText(entry.rawAlertText)
            guard !text.isEmpty else { return nil }
            self.amount = entry.amount
            self.direction = entry.direction
            self.merchant = MerchantNormalizer.key(for: entry.merchant)
            self.text = text
        }
    }

    /// Index identical alerts by time window so repeated charges remain linear
    /// in the number of imported rows.
    private struct ConfirmedIndex {
        private struct Bounds {
            var first: Date
            var last: Date
        }
        private var buckets: [AlertKey: [Double: Bounds]] = [:]

        private func bucket(_ date: Date) -> Double {
            floor(date.timeIntervalSinceReferenceDate / 300)
        }

        mutating func insert(_ entry: LedgerEntry) {
            guard let key = AlertKey(entry) else { return }
            let date = entry.occurredAt
            let slot = bucket(date)
            if let bounds = buckets[key]?[slot] {
                buckets[key]?[slot] = Bounds(first: min(bounds.first, date), last: max(bounds.last, date))
            } else {
                buckets[key, default: [:]][slot] = Bounds(first: date, last: date)
            }
        }

        func contains(_ entry: LedgerEntry) -> Bool {
            guard let key = AlertKey(entry), let slots = buckets[key] else { return false }
            if transactionReference(entry.rawAlertText) != nil { return true }
            let date = entry.occurredAt
            let slot = bucket(date)
            if slots[slot] != nil { return true }
            if let previous = slots[slot - 1], date.timeIntervalSince(previous.last) <= 300 { return true }
            if let next = slots[slot + 1], next.first.timeIntervalSince(date) <= 300 { return true }
            return false
        }
    }

    public static func possibleDuplicateIndices(in candidates: [LedgerEntry], existing: [LedgerEntry]) -> Set<Int> {
        var chargeIndex = ChargeIndex()
        for entry in existing { chargeIndex.insert(entry) }
        var indices: Set<Int> = []
        for (index, entry) in candidates.enumerated() {
            // The index includes earlier candidates, even if they are duplicates.
            if chargeIndex.contains(entry) { indices.insert(index) }
            chargeIndex.insert(entry)
        }
        return indices
    }

    /// Only an identical alert with a matching reference or nearby timestamp
    /// is strong enough for unattended deduplication.
    public static func confirmedDuplicate(of entry: LedgerEntry, in existing: [LedgerEntry]) -> LedgerEntry? {
        let text = normalizedAlertText(entry.rawAlertText)
        guard !text.isEmpty else { return nil }
        return existing.first { candidate in
            guard candidate.direction == entry.direction, candidate.amount == entry.amount,
                  MerchantNormalizer.key(for: candidate.merchant) == MerchantNormalizer.key(for: entry.merchant),
                  normalizedAlertText(candidate.rawAlertText) == text else { return false }
            return abs(candidate.occurredAt.timeIntervalSince(entry.occurredAt)) <= 300
                || transactionReference(entry.rawAlertText) != nil
        }
    }

    private static func transactionReference(_ text: String?) -> String? {
        guard let text, let range = text.range(
            of: #"\b(?:utr|rrn|ref(?:erence)?|txn(?:\s*id)?)\s*[:#-]?\s*[a-z0-9]*\d[a-z0-9]{5,}\b"#,
            options: [.regularExpression, .caseInsensitive]
        ) else { return nil }
        return String(text[range])
    }

    /// A duplicate must match direction, amount and merchant. It is then either
    /// the same alert text, or a very close charge in time.
    public static func duplicate(
        of entry: LedgerEntry,
        in existing: [LedgerEntry],
        timeWindow: TimeInterval = 300
    ) -> LedgerEntry? {
        let merchantKey = MerchantNormalizer.key(for: entry.merchant)
        let alertKey = normalizedAlertText(entry.rawAlertText)

        return existing.first { candidate in
            guard candidate.direction == entry.direction,
                  candidate.amount == entry.amount else {
                return false
            }

            let candidateMerchantKey = MerchantNormalizer.key(for: candidate.merchant)
            let sameMerchant: Bool
            if merchantKey.isEmpty || candidateMerchantKey.isEmpty {
                sameMerchant = candidate.merchant
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(entry.merchant.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
            } else {
                sameMerchant = candidateMerchantKey == merchantKey
            }
            guard sameMerchant else { return false }

            if !alertKey.isEmpty, normalizedAlertText(candidate.rawAlertText) == alertKey {
                return true
            }

            return abs(candidate.occurredAt.timeIntervalSince(entry.occurredAt)) <= timeWindow
        }
    }

    /// Filters an import batch against existing transactions and against earlier
    /// rows in the same batch. Returns the entries that are safe to add.
    public static func removingDuplicates(
        from candidates: [LedgerEntry],
        existing: [LedgerEntry],
        confirmedOnly: Bool = false
    ) -> (accepted: [LedgerEntry], skipped: Int) {
        if confirmedOnly {
            var index = ConfirmedIndex()
            for entry in existing { index.insert(entry) }
            var accepted: [LedgerEntry] = []
            var skipped = 0
            for entry in candidates {
                if index.contains(entry) {
                    skipped += 1
                } else {
                    accepted.append(entry)
                    index.insert(entry)
                }
            }
            return (accepted, skipped)
        }
        var known = ChargeIndex()
        for entry in existing { known.insert(entry) }
        var accepted: [LedgerEntry] = []
        var skipped = 0
        for candidate in candidates {
            if known.contains(candidate) {
                skipped += 1
                continue
            }
            accepted.append(candidate)
            known.insert(candidate)
        }
        return (accepted, skipped)
    }

    /// Collapses whitespace, casing and punctuation so the same bank alert
    /// shared twice is recognised even if formatting differs slightly.
    public static func normalizedAlertText(_ text: String?) -> String {
        guard let text else { return "" }
        return text
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
