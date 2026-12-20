import Foundation

public struct DailyTotal: Equatable, Identifiable, Sendable {
    public var date: Date
    public var spend: Decimal

    public var id: Date { date }

    public init(date: Date, spend: Decimal) {
        self.date = date
        self.spend = spend
    }
}

public struct CategoryTotal: Equatable, Identifiable, Sendable {
    public var category: SpendCategory
    public var spend: Decimal

    public var id: String { category.rawValue }

    public init(category: SpendCategory, spend: Decimal) {
        self.category = category
        self.spend = spend
    }
}

public struct MonthlyTotal: Equatable, Identifiable, Sendable {
    public var monthStart: Date
    public var spend: Decimal

    public var id: Date { monthStart }

    public init(monthStart: Date, spend: Decimal) {
        self.monthStart = monthStart
        self.spend = spend
    }
}

public struct MonthSummary: Equatable, Sendable {
    public var monthStart: Date
    public var spend: Decimal
    public var income: Decimal
    public var previousSpend: Decimal
    public var changeFraction: Double?
    public var daily: [DailyTotal]
    public var categoryTotals: [CategoryTotal]

    public init(
        monthStart: Date,
        spend: Decimal,
        income: Decimal,
        previousSpend: Decimal,
        changeFraction: Double?,
        daily: [DailyTotal],
        categoryTotals: [CategoryTotal]
    ) {
        self.monthStart = monthStart
        self.spend = spend
        self.income = income
        self.previousSpend = previousSpend
        self.changeFraction = changeFraction
        self.daily = daily
        self.categoryTotals = categoryTotals
    }

    public var topCategories: [CategoryTotal] {
        Array(categoryTotals.prefix(5))
    }
}

public enum SpendMath {
    public static func contribution(_ entry: LedgerEntry) -> Decimal {
        switch entry.direction {
        case .debit:
            return entry.category.countsAsSpend ? entry.amount : 0
        case .refund:
            return entry.category.countsAsSpend ? -entry.amount : 0
        case .credit:
            return 0
        }
    }

    public static func changeFraction(current: Decimal, previous: Decimal) -> Double? {
        guard previous != 0 else { return nil }
        let value = (current - previous) / abs(previous)
        return NSDecimalNumber(decimal: value).doubleValue
    }
}

public enum Insights {
    public static func summary(
        entries: [LedgerEntry],
        month: Date,
        calendar: Calendar = .current
    ) -> MonthSummary {
        guard let monthStart = calendar.dateInterval(of: .month, for: month)?.start else {
            return MonthSummary(
                monthStart: month,
                spend: 0,
                income: 0,
                previousSpend: 0,
                changeFraction: nil,
                daily: [],
                categoryTotals: []
            )
        }
        let previousAnchor = calendar.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        let spend = totalSpend(entries: entries, month: monthStart, calendar: calendar)
        let previous = totalSpend(entries: entries, month: previousAnchor, calendar: calendar)
        return MonthSummary(
            monthStart: monthStart,
            spend: spend,
            income: totalIncome(entries: entries, month: monthStart, calendar: calendar),
            previousSpend: previous,
            changeFraction: SpendMath.changeFraction(current: spend, previous: previous),
            daily: dailyTotals(entries: entries, month: monthStart, calendar: calendar),
            categoryTotals: categoryTotals(entries: entries, month: monthStart, calendar: calendar)
        )
    }

    public static func categoryTotals(
        entries: [LedgerEntry],
        month: Date,
        calendar: Calendar = .current
    ) -> [CategoryTotal] {
        var totals: [SpendCategory: Decimal] = [:]
        for entry in entries where isInMonth(entry.occurredAt, month, calendar: calendar) {
            let amount = SpendMath.contribution(entry)
            guard amount != 0 else { continue }
            totals[entry.category, default: 0] += amount
        }
        return totals
            .map { CategoryTotal(category: $0.key, spend: $0.value) }
            .filter { $0.spend != 0 }
            .sorted {
                if $0.spend == $1.spend { return $0.category.rawValue < $1.category.rawValue }
                return $0.spend > $1.spend
            }
    }

    /// Total spending for each of the last `months` months, oldest first,
    /// ending with the month containing `endingAt`.
    public static func monthlyTotals(
        entries: [LedgerEntry],
        endingAt: Date,
        months: Int = 6,
        calendar: Calendar = .current
    ) -> [MonthlyTotal] {
        guard months > 0,
              let endStart = calendar.dateInterval(of: .month, for: endingAt)?.start else {
            return []
        }
        return (0..<months).reversed().compactMap { offset in
            guard let month = calendar.date(byAdding: .month, value: -offset, to: endStart) else {
                return nil
            }
            return MonthlyTotal(
                monthStart: month,
                spend: totalSpend(entries: entries, month: month, calendar: calendar)
            )
        }
    }

    public static func entries(
        _ entries: [LedgerEntry],
        in month: Date,
        category: SpendCategory? = nil,
        calendar: Calendar = .current
    ) -> [LedgerEntry] {
        entries.filter { entry in
            guard isInMonth(entry.occurredAt, month, calendar: calendar) else { return false }
            if let category, entry.category != category { return false }
            return true
        }
        .sorted { $0.occurredAt > $1.occurredAt }
    }

    private static func totalSpend(entries: [LedgerEntry], month: Date, calendar: Calendar) -> Decimal {
        entries.reduce(0) { partial, entry in
            guard isInMonth(entry.occurredAt, month, calendar: calendar) else { return partial }
            return partial + SpendMath.contribution(entry)
        }
    }

    private static func totalIncome(entries: [LedgerEntry], month: Date, calendar: Calendar) -> Decimal {
        entries.reduce(0) { partial, entry in
            guard entry.direction == .credit, entry.category != .transfers,
                  isInMonth(entry.occurredAt, month, calendar: calendar) else {
                return partial
            }
            return partial + entry.amount
        }
    }

    private static func dailyTotals(
        entries: [LedgerEntry],
        month: Date,
        calendar: Calendar
    ) -> [DailyTotal] {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        var totals: [Date: Decimal] = [:]
        for entry in entries where isInMonth(entry.occurredAt, month, calendar: calendar) {
            let day = calendar.startOfDay(for: entry.occurredAt)
            totals[day, default: 0] += SpendMath.contribution(entry)
        }
        var days: [DailyTotal] = []
        var cursor = interval.start
        while cursor < interval.end {
            days.append(DailyTotal(date: cursor, spend: totals[cursor] ?? 0))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return days
    }

    private static func isInMonth(_ date: Date, _ month: Date, calendar: Calendar) -> Bool {
        calendar.isDate(date, equalTo: month, toGranularity: .month)
    }
}
