import Foundation

public enum RecurringCadence: String, Sendable {
    case weekly
    case monthly
    case yearly

    public var title: String {
        switch self {
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .yearly: "Yearly"
        }
    }

    public var component: Calendar.Component {
        switch self {
        case .weekly: .day
        case .monthly: .month
        case .yearly: .year
        }
    }

    public var step: Int {
        switch self {
        case .weekly: 7
        case .monthly: 1
        case .yearly: 1
        }
    }
}

public struct RecurringExpense: Equatable, Identifiable, Sendable {
    public var id: String
    public var merchant: String
    public var merchantKey: String
    public var category: SpendCategory
    public var cadence: RecurringCadence
    public var averageAmount: Decimal
    public var lastAmount: Decimal
    public var lastDate: Date
    public var nextExpectedDate: Date
    public var occurrences: Int
    public var monthlyEquivalent: Decimal

    public init(
        id: String,
        merchant: String,
        merchantKey: String,
        category: SpendCategory,
        cadence: RecurringCadence,
        averageAmount: Decimal,
        lastAmount: Decimal,
        lastDate: Date,
        nextExpectedDate: Date,
        occurrences: Int,
        monthlyEquivalent: Decimal
    ) {
        self.id = id
        self.merchant = merchant
        self.merchantKey = merchantKey
        self.category = category
        self.cadence = cadence
        self.averageAmount = averageAmount
        self.lastAmount = lastAmount
        self.lastDate = lastDate
        self.nextExpectedDate = nextExpectedDate
        self.occurrences = occurrences
        self.monthlyEquivalent = monthlyEquivalent
    }
}

/// Finds regular debits such as subscriptions and utility bills from local history.
/// It is intentionally conservative: at least two matching intervals are needed
/// for each cadence and stale or wildly varying charges are ignored.
public enum RecurringDetector {
    public static func detect(
        entries: [LedgerEntry],
        reference: Date = Date(),
        calendar: Calendar = .current
    ) -> [RecurringExpense] {
        let debits = entries.filter {
            $0.occurredAt <= reference && $0.direction == .debit && $0.category.supportsRecurringDetection && $0.amount > 0
                && !$0.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let grouped = Dictionary(grouping: debits) { MerchantNormalizer.key(for: $0.merchant) }
        var results: [RecurringExpense] = []

        for (key, items) in grouped where !key.isEmpty {
            let history = items.sorted { $0.occurredAt < $1.occurredAt }
            guard history.count >= 3 else { continue }
            // An old interruption should not hide a regular recent sequence.
            var match: ([LedgerEntry], RecurringCadence)?
            for count in stride(from: min(history.count, 12), through: 3, by: -1) {
                let recent = Array(history.suffix(count))
                let amounts = recent.map(\.amount)
                guard let minimum = amounts.min(), let maximum = amounts.max(), maximum <= minimum * 3 else { continue }
                let gaps = zip(recent, recent.dropFirst()).map { pair -> Int in
                let days = calendar.dateComponents(
                    [.day],
                    from: calendar.startOfDay(for: pair.0.occurredAt),
                    to: calendar.startOfDay(for: pair.1.occurredAt)
                ).day ?? 0
                return days
                }
                if let cadence = cadence(for: gaps, count: count) {
                    match = (recent, cadence)
                    break
                }
            }
            guard let (sorted, cadence) = match else { continue }
            let amounts = sorted.map(\.amount)
            guard let last = sorted.last else { continue }
            guard !isStale(last: last.occurredAt, cadence: cadence, reference: reference) else { continue }

            let average = roundedCurrency(amounts.reduce(0, +) / Decimal(sorted.count))
            // Anchor each projection to the last charge so month-end dates do
            // not drift after February or another short month.
            var step = 1
            var nextDate = calendar.date(byAdding: cadence.component, value: cadence.step, to: last.occurredAt)
                ?? last.occurredAt
            let today = calendar.startOfDay(for: reference)
            while calendar.startOfDay(for: nextDate) < today {
                step += 1
                guard let projected = calendar.date(
                    byAdding: cadence.component, value: cadence.step * step, to: last.occurredAt
                ), projected > nextDate else { break }
                nextDate = projected
            }
            let category = dominantCategory(in: sorted)

            results.append(
                RecurringExpense(
                    id: "\(key)-\(cadence.rawValue)",
                    merchant: last.merchant,
                    merchantKey: key,
                    category: category,
                    cadence: cadence,
                    averageAmount: average,
                    lastAmount: last.amount,
                    lastDate: last.occurredAt,
                    nextExpectedDate: nextDate,
                    occurrences: sorted.count,
                    monthlyEquivalent: monthlyEquivalent(average: average, cadence: cadence)
                )
            )
        }

        return results.sorted { lhs, rhs in
            if lhs.nextExpectedDate != rhs.nextExpectedDate {
                return lhs.nextExpectedDate < rhs.nextExpectedDate
            }
            return lhs.merchant.localizedCaseInsensitiveCompare(rhs.merchant) == .orderedAscending
        }
    }

    private static func cadence(for gaps: [Int], count: Int) -> RecurringCadence? {
        guard count >= 2, gaps.count == count - 1 else { return nil }
        if count >= 4, gaps.allSatisfy({ (5...9).contains($0) }) {
            return .weekly
        }
        if gaps.allSatisfy({ (25...38).contains($0) }) {
            return .monthly
        }
        if gaps.allSatisfy({ (330...400).contains($0) }) {
            return .yearly
        }
        return nil
    }

    private static func isStale(last: Date, cadence: RecurringCadence, reference: Date) -> Bool {
        let age = reference.timeIntervalSince(last)
        let limit: TimeInterval
        switch cadence {
        case .weekly: limit = 16 * 86_400
        case .monthly: limit = 50 * 86_400
        case .yearly: limit = 400 * 86_400
        }
        return age > limit
    }

    private static func dominantCategory(in entries: [LedgerEntry]) -> SpendCategory {
        var counts: [SpendCategory: Int] = [:]
        for entry in entries {
            counts[entry.category, default: 0] += 1
        }
        let lastCategory = entries.last?.category ?? .other
        let bestCount = counts.values.max() ?? 0
        let tied = counts.filter { $0.value == bestCount }.map(\.key)
        if tied.contains(lastCategory) { return lastCategory }
        return tied.min { $0.rawValue < $1.rawValue } ?? lastCategory
    }

    private static func monthlyEquivalent(average: Decimal, cadence: RecurringCadence) -> Decimal {
        switch cadence {
        case .monthly:
            return average
        case .weekly:
            return roundedCurrency(average * Decimal(52) / Decimal(12))
        case .yearly:
            return roundedCurrency(average / Decimal(12))
        }
    }

    private static func roundedCurrency(_ value: Decimal) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, 2, .plain)
        return output
    }
}
