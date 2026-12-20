import XCTest
@testable import KharchaCore

final class InsightsTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testSpendSubtractsRefundsAndSkipsTransfersAndIncome() {
        let december = date(2026, 12, 18)
        let entries = [
            item(100, 2026, 12, 2, .foodDining, .debit),
            item(20, 2026, 12, 3, .foodDining, .refund),
            item(500, 2026, 12, 4, .transfers, .debit),
            item(1000, 2026, 12, 5, .income, .credit),
            item(50, 2026, 11, 20, .foodDining, .debit)
        ]
        let summary = Insights.summary(entries: entries, month: december, calendar: calendar)
        XCTAssertEqual(summary.spend, 80)
        XCTAssertEqual(summary.income, 1000)
        XCTAssertEqual(summary.previousSpend, 50)
        XCTAssertEqual(summary.changeFraction ?? 0, 0.6, accuracy: 0.0001)
        XCTAssertEqual(summary.categoryTotals, [CategoryTotal(category: .foodDining, spend: 80)])
        XCTAssertEqual(summary.daily.count, 31)
    }

    func testNoPreviousSpendLeavesComparisonUnset() {
        let entries = [item(40, 2026, 12, 1, .groceries, .debit)]
        let summary = Insights.summary(entries: entries, month: date(2026, 12, 1), calendar: calendar)
        XCTAssertNil(summary.changeFraction)
        XCTAssertEqual(summary.previousSpend, 0)
        XCTAssertEqual(summary.spend, 40)
    }

    func testComparisonUsesMagnitudeOfNegativePreviousSpend() {
        XCTAssertEqual(SpendMath.changeFraction(current: 100, previous: -100), 2)
        XCTAssertEqual(SpendMath.changeFraction(current: -200, previous: -100), -1)
    }

    func testCategoryMatchesDirectionAndTransfersDoNotCountAsIncome() {
        let entries = [
            item(100, 2026, 12, 1, .income, .debit),
            item(20, 2026, 12, 2, .income, .refund),
            item(500, 2026, 12, 3, .transfers, .credit),
            item(1000, 2026, 12, 4, .income, .credit)
        ]
        let summary = Insights.summary(entries: entries, month: date(2026, 12, 18), calendar: calendar)
        XCTAssertEqual(entries[0].category, .other)
        XCTAssertEqual(entries[1].category, .other)
        XCTAssertEqual(summary.spend, 80)
        XCTAssertEqual(summary.income, 1000)
    }

    func testCategoryDrillDownKeepsTheMonth() {
        let entries = [
            item(10, 2026, 12, 1, .transport, .debit),
            item(15, 2026, 12, 2, .foodDining, .debit),
            item(30, 2026, 11, 2, .transport, .debit)
        ]
        let filtered = Insights.entries(entries, in: date(2026, 12, 8), category: .transport, calendar: calendar)
        XCTAssertEqual(filtered.map(\.amount), [10])
    }

    func testMonthlyTotalsAreOldestFirstAndRespectRefundsAndTransfers() {
        let entries = [
            item(20, 2026, 10, 5, .foodDining, .debit),
            item(30, 2026, 11, 5, .groceries, .debit),
            item(40, 2026, 12, 5, .transport, .debit),
            item(10, 2026, 12, 6, .transport, .refund),
            item(500, 2026, 12, 7, .transfers, .debit),
            item(1000, 2026, 12, 8, .income, .credit),
            item(999, 2027, 1, 2, .other, .debit)
        ]
        let totals = Insights.monthlyTotals(
            entries: entries,
            endingAt: date(2026, 12, 18),
            months: 3,
            calendar: calendar
        )
        XCTAssertEqual(totals.map(\.spend), [20, 30, 30])
        XCTAssertEqual(totals.map { calendar.component(.month, from: $0.monthStart) }, [10, 11, 12])
    }

    func testTopCategoriesOnlyIncludesFiveAndSortedBySpend() {
        let entries = SpendCategory.budgetable.enumerated().map { index, category in
            item((index + 1) * 10, 2026, 12, 2, category, .debit)
        }
        let summary = Insights.summary(entries: entries, month: date(2026, 12, 18), calendar: calendar)
        XCTAssertEqual(summary.topCategories.count, 5)
        XCTAssertEqual(summary.topCategories.first?.spend, 110)
        XCTAssertEqual(summary.categoryTotals.map(\.spend), summary.categoryTotals.map(\.spend).sorted(by: >))
    }

    private func item(
        _ amount: Int,
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ category: SpendCategory,
        _ direction: TransactionDirection
    ) -> LedgerEntry {
        LedgerEntry(
            amount: Decimal(amount),
            occurredAt: date(year, month, day),
            merchant: "Test",
            category: category,
            direction: direction
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
}
