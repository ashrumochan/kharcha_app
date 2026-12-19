import XCTest
@testable import KharchaCore

final class BudgetEngineTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testBudgetStatesAndRemainingAmounts() {
        let entries = [
            item(500, 2026, 12, 2, .foodDining, .debit),
            item(850, 2026, 12, 3, .groceries, .debit),
            item(1_200, 2026, 12, 4, .shopping, .debit)
        ]
        let limits = [
            BudgetLimit(category: .foodDining, limit: 1_000),
            BudgetLimit(category: .groceries, limit: 1_000),
            BudgetLimit(category: .shopping, limit: 1_000)
        ]
        let rows = BudgetEngine.progress(
            limits: limits,
            entries: entries,
            month: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(rows.map(\.category), [.shopping, .groceries, .foodDining])
        XCTAssertEqual(rows.map(\.state), [.exceeded, .nearing, .onTrack])

        let food = rows[2]
        XCTAssertEqual(food.spent, 500)
        XCTAssertEqual(food.remaining, 500)
        XCTAssertEqual(food.percentUsed, 50)

        let groceries = rows[1]
        XCTAssertEqual(groceries.percentUsed, 85)
        XCTAssertEqual(groceries.remaining, 150)
        XCTAssertEqual(groceries.overBy, 0)

        let shopping = rows[0]
        XCTAssertEqual(shopping.percentUsed, 120)
        XCTAssertEqual(shopping.remaining, -200)
        XCTAssertEqual(shopping.overBy, 200)
    }

    func testBudgetsIgnoreOtherMonthsTransfersAndSubtractRefunds() {
        let entries = [
            item(800, 2026, 12, 2, .foodDining, .debit),
            item(200, 2026, 12, 3, .foodDining, .refund),
            item(5_000, 2026, 12, 4, .transfers, .debit),
            item(700, 2026, 11, 2, .foodDining, .debit)
        ]
        let rows = BudgetEngine.progress(
            limits: [BudgetLimit(category: .foodDining, limit: 1_000)],
            entries: entries,
            month: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].spent, 600)
        XCTAssertEqual(rows[0].state, .onTrack)
    }

    func testInvalidAndUnsupportedBudgetsAreDropped() {
        let rows = BudgetEngine.progress(
            limits: [
                BudgetLimit(category: .foodDining, limit: 0),
                BudgetLimit(category: .income, limit: 5_000),
                BudgetLimit(category: .transfers, limit: 5_000)
            ],
            entries: [],
            month: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertTrue(rows.isEmpty)
    }

    func testAlertsOnlyContainNearingOrExceeded() {
        let entries = [
            item(900, 2026, 12, 2, .foodDining, .debit),
            item(200, 2026, 12, 3, .transport, .debit)
        ]
        let alerts = BudgetEngine.alerts(
            limits: [
                BudgetLimit(category: .foodDining, limit: 1_000),
                BudgetLimit(category: .transport, limit: 1_000),
                BudgetLimit(category: .health, limit: 500)
            ],
            entries: entries,
            month: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(alerts.map(\.category), [.foodDining])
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
