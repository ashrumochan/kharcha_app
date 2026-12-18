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

    func testCategoryDrillDownKeepsTheMonth() {
        let entries = [
            item(10, 2026, 12, 1, .transport, .debit),
            item(15, 2026, 12, 2, .foodDining, .debit),
            item(30, 2026, 11, 2, .transport, .debit)
        ]
        let filtered = Insights.entries(entries, in: date(2026, 12, 8), category: .transport, calendar: calendar)
        XCTAssertEqual(filtered.map(\.amount), [10])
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
