import XCTest
@testable import KharchaCore

final class RecurringDetectorTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testDetectsMonthlySubscriptionAndNextDate() {
        let reference = date(2026, 12, 19)
        let entries = [
            item(649, 2026, 12, 16, "Netflix", .subscriptions),
            item(649, 2026, 11, 16, "Netflix", .subscriptions),
            item(649, 2026, 10, 16, "Netflix", .subscriptions)
        ]
        let recurring = RecurringDetector.detect(entries: entries, reference: reference, calendar: calendar)
        XCTAssertEqual(recurring.count, 1)
        let netflix = recurring[0]
        XCTAssertEqual(netflix.merchant, "Netflix")
        XCTAssertEqual(netflix.cadence, .monthly)
        XCTAssertEqual(netflix.averageAmount, 649)
        XCTAssertEqual(netflix.lastAmount, 649)
        XCTAssertEqual(netflix.occurrences, 3)
        XCTAssertEqual(calendar.component(.day, from: netflix.nextExpectedDate), 16)
        XCTAssertEqual(calendar.component(.month, from: netflix.nextExpectedDate), 1)
        XCTAssertEqual(calendar.component(.year, from: netflix.nextExpectedDate), 2027)
        XCTAssertEqual(netflix.monthlyEquivalent, 649)
    }

    func testDetectsVariableUtilityBill() {
        let entries = [
            item(2_310, 2026, 12, 5, "BESCOM", .bills),
            item(2_180, 2026, 11, 5, "BESCOM", .bills),
            item(2_050, 2026, 10, 5, "BESCOM", .bills)
        ]
        let recurring = RecurringDetector.detect(
            entries: entries,
            reference: date(2026, 12, 19),
            calendar: calendar
        )
        XCTAssertEqual(recurring.count, 1)
        XCTAssertEqual(recurring[0].category, .bills)
        XCTAssertEqual(recurring[0].averageAmount, 2_180)
        XCTAssertEqual(recurring[0].lastAmount, 2_310)
    }

    func testNextExpectedDateDoesNotRemainInPast() {
        let entries = [
            item(500, 2026, 11, 30, "Rent", .bills),
            item(500, 2026, 10, 30, "Rent", .bills),
            item(500, 2026, 9, 30, "Rent", .bills)
        ]
        let recurring = RecurringDetector.detect(entries: entries, reference: date(2027, 1, 10), calendar: calendar)
        XCTAssertEqual(recurring.first?.nextExpectedDate, date(2027, 1, 30))
    }

    func testDetectsWeeklyCadenceAndMonthlyEquivalent() {
        let entries = [
            item(100, 2026, 12, 15, "Weekly box", .subscriptions),
            item(100, 2026, 12, 8, "Weekly box", .subscriptions),
            item(100, 2026, 12, 1, "Weekly box", .subscriptions),
            item(100, 2026, 11, 24, "Weekly box", .subscriptions)
        ]
        let recurring = RecurringDetector.detect(
            entries: entries,
            reference: date(2026, 12, 19),
            calendar: calendar
        )
        XCTAssertEqual(recurring.first?.cadence, .weekly)
        XCTAssertEqual(recurring.first?.occurrences, 4)
        XCTAssertEqual(recurring.first?.monthlyEquivalent, Decimal(string: "433.33"))
    }

    func testIgnoresFoodShoppingTransfersCreditsAndIrregularSpends() {
        let entries = [
            // Looks monthly, but food delivery is not treated as a recurring bill.
            item(500, 2026, 12, 10, "Swiggy", .foodDining),
            item(520, 2026, 11, 10, "Swiggy", .foodDining),
            item(510, 2026, 10, 10, "Swiggy", .foodDining),
            // Transfers are excluded.
            item(5_000, 2026, 12, 2, "Self transfer", .transfers),
            item(5_000, 2026, 11, 2, "Self transfer", .transfers),
            // Income is excluded.
            item(85_000, 2026, 12, 1, "Salary", .income, .credit),
            item(85_000, 2026, 11, 1, "Salary", .income, .credit),
            // Irregular gaps are excluded.
            item(299, 2026, 12, 15, "Cloud storage", .subscriptions),
            item(299, 2026, 11, 20, "Cloud storage", .subscriptions),
            item(299, 2026, 9, 20, "Cloud storage", .subscriptions),
            // A single charge is not recurring.
            item(999, 2026, 12, 9, "Annual app", .subscriptions)
        ]
        let recurring = RecurringDetector.detect(
            entries: entries,
            reference: date(2026, 12, 19),
            calendar: calendar
        )
        XCTAssertTrue(recurring.isEmpty)
    }

    func testIgnoresStaleAndWildlyVaryingSubscriptions() {
        let entries = [
            // Last seen more than 50 days ago.
            item(199, 2026, 9, 1, "Old magazine", .subscriptions),
            item(199, 2026, 8, 1, "Old magazine", .subscriptions),
            // Amounts vary by more than 3x.
            item(5_000, 2026, 12, 4, "Variable plan", .subscriptions),
            item(200, 2026, 11, 4, "Variable plan", .subscriptions)
        ]
        let recurring = RecurringDetector.detect(
            entries: entries,
            reference: date(2026, 12, 19),
            calendar: calendar
        )
        XCTAssertTrue(recurring.isEmpty)
    }

    func testTwoOccurrencesAreInsufficientForMonthly() {
        let entries = [
            item(20_000, 2026, 12, 2, "House rent", .bills),
            item(20_000, 2026, 11, 2, "House rent", .bills)
        ]
        let recurring = RecurringDetector.detect(
            entries: entries,
            reference: date(2026, 12, 19),
            calendar: calendar
        )
        XCTAssertTrue(recurring.isEmpty)
    }

    func testSampleDataContainsDetectableRecurringCharges() {
        let reference = date(2026, 12, 18)
        let entries = SampleData.entries(reference: reference, calendar: calendar)
        let recurring = RecurringDetector.detect(entries: entries, reference: reference, calendar: calendar)
        let merchants = Set(recurring.map(\.merchant))
        XCTAssertTrue(merchants.contains("Netflix"))
        XCTAssertTrue(merchants.contains("Spotify"))
        XCTAssertTrue(merchants.contains("House rent"))
        XCTAssertTrue(merchants.contains("Jio"))
        XCTAssertTrue(merchants.contains("BESCOM"))
        XCTAssertFalse(merchants.contains("Swiggy"))
    }

    func testTiedCategoryIsDeterministic() {
        let entries = [
            item(500, 2026, 7, 16, "Regular bill", .bills),
            item(500, 2026, 8, 16, "Regular bill", .bills),
            item(500, 2026, 9, 16, "Regular bill", .subscriptions),
            item(500, 2026, 10, 16, "Regular bill", .subscriptions),
            item(500, 2026, 11, 16, "Regular bill", .other)
        ]
        let recurring = RecurringDetector.detect(
            entries: entries,
            reference: date(2026, 12, 19),
            calendar: calendar
        )
        XCTAssertEqual(recurring.first?.category, .bills)
    }

    private func item(
        _ amount: Int,
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ merchant: String,
        _ category: SpendCategory,
        _ direction: TransactionDirection = .debit
    ) -> LedgerEntry {
        LedgerEntry(
            amount: Decimal(amount),
            occurredAt: date(year, month, day),
            merchant: merchant,
            category: category,
            direction: direction
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
}
