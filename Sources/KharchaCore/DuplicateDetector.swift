import Foundation

/// Guards against entering the same alert twice — for example when the same
/// text is shared from Messages, delivered again by a Shortcut, or imported
/// twice from a file. It never deletes anything by itself; callers ask the user
/// before keeping a possible duplicate.
public enum DuplicateDetector {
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
        existing: [LedgerEntry]
    ) -> (accepted: [LedgerEntry], skipped: Int) {
        var known = existing
        var accepted: [LedgerEntry] = []
        var skipped = 0
        for candidate in candidates {
            if duplicate(of: candidate, in: known) != nil {
                skipped += 1
                continue
            }
            accepted.append(candidate)
            known.append(candidate)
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
