import Foundation

public struct BudgetLimit: Equatable, Identifiable, Sendable {
    public var category: SpendCategory
    public var limit: Decimal

    public var id: String { category.rawValue }

    public init(category: SpendCategory, limit: Decimal) {
        self.category = category
        self.limit = limit
    }
}

public enum BudgetState: String, Sendable {
    case onTrack
    case nearing
    case exceeded

    public var title: String {
        switch self {
        case .onTrack: "On track"
        case .nearing: "Nearing limit"
        case .exceeded: "Over budget"
        }
    }
}

public struct BudgetProgress: Equatable, Identifiable, Sendable {
    public var category: SpendCategory
    public var limit: Decimal
    public var spent: Decimal
    public var fraction: Double
    public var remaining: Decimal
    public var state: BudgetState

    public var id: String { category.rawValue }

    public var percentUsed: Int {
        Int((fraction * 100).rounded())
    }

    public var overBy: Decimal {
        spent > limit ? spent - limit : 0
    }

    public init(
        category: SpendCategory,
        limit: Decimal,
        spent: Decimal,
        fraction: Double,
        remaining: Decimal,
        state: BudgetState
    ) {
        self.category = category
        self.limit = limit
        self.spent = spent
        self.fraction = fraction
        self.remaining = remaining
        self.state = state
    }
}

public enum BudgetEngine {
    /// Categories at or above this share of their limit are treated as nearing.
    public static let warningThreshold = 0.8

    public static func progress(
        limits: [BudgetLimit],
        entries: [LedgerEntry],
        month: Date,
        calendar: Calendar = .current
    ) -> [BudgetProgress] {
        let totals = Insights.categoryTotals(entries: entries, month: month, calendar: calendar)
        var spendByCategory: [SpendCategory: Decimal] = [:]
        for item in totals {
            spendByCategory[item.category] = item.spend
        }

        let rows: [BudgetProgress] = limits.compactMap { limit in
            guard limit.limit > 0, limit.category.supportsBudget else { return nil }
            let rawSpent = spendByCategory[limit.category] ?? 0
            let spent = rawSpent > 0 ? rawSpent : 0
            let ratioDecimal = spent / limit.limit
            let fraction = NSDecimalNumber(decimal: ratioDecimal).doubleValue
            let state: BudgetState
            if spent > limit.limit {
                state = .exceeded
            } else if fraction >= warningThreshold {
                state = .nearing
            } else {
                state = .onTrack
            }
            return BudgetProgress(
                category: limit.category,
                limit: limit.limit,
                spent: spent,
                fraction: fraction,
                remaining: limit.limit - spent,
                state: state
            )
        }

        return rows.sorted { lhs, rhs in
            if lhs.state != rhs.state {
                return sortOrder(lhs.state) < sortOrder(rhs.state)
            }
            if lhs.fraction != rhs.fraction {
                return lhs.fraction > rhs.fraction
            }
            return lhs.category.rawValue < rhs.category.rawValue
        }
    }

    public static func alerts(
        limits: [BudgetLimit],
        entries: [LedgerEntry],
        month: Date,
        calendar: Calendar = .current
    ) -> [BudgetProgress] {
        progress(limits: limits, entries: entries, month: month, calendar: calendar)
            .filter { $0.state != .onTrack }
    }

    private static func sortOrder(_ state: BudgetState) -> Int {
        switch state {
        case .exceeded: 0
        case .nearing: 1
        case .onTrack: 2
        }
    }
}
