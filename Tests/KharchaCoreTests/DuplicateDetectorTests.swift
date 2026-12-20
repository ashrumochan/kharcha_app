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

    func testIndexedConfirmedDeduplicationMatchesIndividualChecks() {
        let base = date(2026, 12, 18, 12, 0)
        let batch = (0..<100).map { i in
            entry(amount: 250, date: base.addingTimeInterval(Double(i * 173)),
                  raw: i % 3 == 0 ? "Paid Rs 250 ref 123456789" : "Paid Rs 250")
        }
        var expected: [LedgerEntry] = []
        for item in batch where DuplicateDetector.confirmedDuplicate(of: item, in: expected) == nil {
            expected.append(item)
        }
        let result = DuplicateDetector.removingDuplicates(from: batch, existing: [], confirmedOnly: true)
        XCTAssertEqual(result.accepted, expected)
        XCTAssertEqual(result.skipped, batch.count - expected.count)
    }

    func testPossibleDuplicateIndexMatchesIndividualChecks() {
        let base = date(2026, 12, 18, 12, 0)
        let existing = [entry(amount: 250, date: base, raw: "Paid Rs 250 at Swiggy")]
        let candidates = [
            entry(amount: 250, date: base.addingTimeInterval(299)),
            entry(amount: 250, date: base.addingTimeInterval(601)),
            entry(amount: 250, date: base.addingTimeInterval(86_400), raw: "Paid Rs 250 at SWIGGY"),
            entry(amount: 250, date: base, merchant: "Zomato")
        ]
        var known = existing
        var expected: Set<Int> = []
        for (index, item) in candidates.enumerated() {
            if DuplicateDetector.duplicate(of: item, in: known) != nil { expected.insert(index) }
            known.append(item)
        }
        XCTAssertEqual(DuplicateDetector.possibleDuplicateIndices(in: candidates, existing: existing), expected)
    }

    func testConfirmedDuplicateMatchesIdenticalAlertAfterMerchantEdit() {
        let first = entry(amount: 250, date: date(2026, 12, 18, 12, 0), merchant: "Swiggy", raw: "Rs 250 paid to VPA swiggy@okhdfcbank")
        let edited = entry(amount: 250, date: date(2026, 12, 18, 12, 0), merchant: "Office Lunch", raw: "Rs 250 paid to VPA swiggy@okhdfcbank")
        XCTAssertNotNil(DuplicateDetector.confirmedDuplicate(of: edited, in: [first]))
        let result = DuplicateDetector.removingDuplicates(from: [edited], existing: [first], confirmedOnly: true)
        XCTAssertTrue(result.accepted.isEmpty)
        XCTAssertEqual(result.skipped, 1)
    }

    func testManualDuplicateWarningMatchesIdenticalAlertAfterMerchantEdit() {
        let first = entry(amount: 250, date: date(2026, 12, 18, 9, 0), merchant: "Swiggy", raw: "Rs 250 paid to VPA swiggy@okhdfcbank")
        let edited = entry(amount: 250, date: date(2026, 12, 18, 18, 0), merchant: "Office Lunch", raw: "Rs 250 paid to VPA swiggy@okhdfcbank")
        XCTAssertNotNil(DuplicateDetector.duplicate(of: edited, in: [first]))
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
