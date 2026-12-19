import XCTest
@testable import KharchaCore

final class DuplicateDetectorTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testSameSharedAlertTextIsDuplicateEvenOnAnotherDay() {
        let first = entry(amount: 450, date: date(2026, 12, 18, 14, 35), raw: "Rs. 450 debited to VPA swiggy@okhdfcbank")
        let second = entry(amount: 450, date: date(2026, 12, 20, 9, 0), raw: "Rs 450 debited to VPA SWIGGY@okhdfcbank")
        XCTAssertNotNil(DuplicateDetector.duplicate(of: second, in: [first]))
    }

    func testCloseChargeWithSameAmountAndMerchantIsDuplicate() {
        let first = entry(amount: 250, date: date(2026, 12, 18, 14, 30))
        let second = entry(amount: 250, date: date(2026, 12, 18, 14, 32))
        XCTAssertNotNil(DuplicateDetector.duplicate(of: second, in: [first]))
    }

    func testLegitimateRepeatChargeLaterIsNotDuplicate() {
        let first = entry(amount: 250, date: date(2026, 12, 18, 9, 0))
        let second = entry(amount: 250, date: date(2026, 12, 18, 18, 0))
        XCTAssertNil(DuplicateDetector.duplicate(of: second, in: [first]))
    }

    func testDifferentAmountMerchantOrDirectionIsNotDuplicate() {
        let first = entry(amount: 250, date: date(2026, 12, 18, 14, 30))
        XCTAssertNil(DuplicateDetector.duplicate(of: entry(amount: 251, date: date(2026, 12, 18, 14, 30)), in: [first]))
        XCTAssertNil(DuplicateDetector.duplicate(of: entry(amount: 250, date: date(2026, 12, 18, 14, 30), merchant: "Zomato"), in: [first]))
        XCTAssertNil(DuplicateDetector.duplicate(of: entry(amount: 250, date: date(2026, 12, 18, 14, 30), direction: .refund), in: [first]))
    }

    func testVpaAndPlainMerchantNamesMatch() {
        let first = entry(amount: 450, date: date(2026, 12, 18, 14, 30), merchant: "swiggy@okhdfcbank")
        let second = entry(amount: 450, date: date(2026, 12, 18, 14, 31), merchant: "Swiggy")
        XCTAssertNotNil(DuplicateDetector.duplicate(of: second, in: [first]))
    }

    func testEmptyListHasNoDuplicate() {
        XCTAssertNil(DuplicateDetector.duplicate(of: entry(amount: 10, date: date(2026, 12, 18, 12, 0)), in: []))
    }

    func testBatchDeduplicationKeepsFirstOccurrenceOnly() {
        let existing = [entry(amount: 100, date: date(2026, 12, 1, 10, 0), raw: "old alert")]
        let batch = [
            entry(amount: 100, date: date(2026, 12, 18, 10, 0), raw: "new alert"),
            entry(amount: 100, date: date(2026, 12, 18, 10, 0), raw: "new alert"),
            entry(amount: 100, date: date(2026, 12, 1, 10, 1), raw: "old alert")
        ]
        let result = DuplicateDetector.removingDuplicates(from: batch, existing: existing)
        XCTAssertEqual(result.accepted.count, 1)
        XCTAssertEqual(result.skipped, 2)
    }

    private func entry(
        amount: Decimal,
        date: Date,
        merchant: String = "Swiggy",
        direction: TransactionDirection = .debit,
        raw: String? = nil
    ) -> LedgerEntry {
        LedgerEntry(
            amount: amount,
            occurredAt: date,
            merchant: merchant,
            category: .foodDining,
            direction: direction,
            rawAlertText: raw
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}
