import XCTest
@testable import KharchaCore

final class AlertBatchImporterTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))
    }

    func testSingleMultilineAlertStaysTogether() {
        let text = """
        INR 93.00 spent on YES BANK Card X1017 @UPI_RAJENDRA POOJARY 26-12-2026 10:19:08 am.
        Avl Lmt INR 394,509.31.
        SMS BLKCC 1017 to 9840909000 if not you
        """
        let messages = AlertBatchSplitter.split(text)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages.first?.contains("INR 93.00"), true)
        XCTAssertEqual(messages.first?.contains("Avl Lmt"), true)
    }

    func testNewlineSeparatedAlertsAreSplit() {
        let text = """
        Rs. 450 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank.
        INR 93.00 spent on YES BANK Card X1017 @UPI_RAJENDRA POOJARY 26-12-2026 10:19:08 am. Avl Lmt INR 394,509.31.
        """
        let messages = AlertBatchSplitter.split(text)
        XCTAssertEqual(messages.count, 2)
        XCTAssertTrue(messages[0].contains("Rs. 450"))
        XCTAssertTrue(messages[1].contains("INR 93.00"))
    }

    func testBlankLineSeparatedAlertsAreSplit() {
        let text = """
        Rs. 450 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank.

        Refund of Rs. 199 credited to your account XX1234 from AMAZON on 18-12-26.
        """
        let messages = AlertBatchSplitter.split(text)
        XCTAssertEqual(messages.count, 2)
    }

    func testBatchPreparationCollectsReadyAndSkipsNonTransactions() {
        let text = """
        Rs. 450 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank.

        OTP 123456 for payment of Rs 500 to Swiggy. Do not share.

        INR 93.00 spent on YES BANK Card X1017 @UPI_RAJENDRA POOJARY 26-12-2026 10:19:08 am. Avl Lmt INR 394,509.31.
        """
        let items = AlertBatchImporter.prepare(texts: [text], now: now, calendar: calendar)
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0].status, .ready)
        XCTAssertEqual(items[0].entry?.amount, 450)
        XCTAssertEqual(items[0].entry?.source, .share)
        XCTAssertEqual(items[1].status, .ignored)
        XCTAssertEqual(items[2].status, .ready)
        XCTAssertEqual(items[2].entry?.amount, 93)
        XCTAssertEqual(items[2].entry?.merchant, "Rajendra Poojary")
    }

    func testBatchSkipsDuplicatesWithinBatchAndExistingEntries() {
        let alert = "Rs. 450 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank."
        let existing = AlertAutoLogger.prepare(text: alert, now: now, calendar: calendar).entry
        let items = AlertBatchImporter.prepare(
            texts: [alert + "\n" + alert, alert],
            now: now,
            calendar: calendar,
            existing: [existing].compactMap { $0 }
        )
        XCTAssertEqual(items.count, 3)
        XCTAssertTrue(items.allSatisfy { $0.status == .duplicate })
    }

    func testBatchUsesRequestedSource() {
        let items = AlertBatchImporter.prepare(
            texts: ["Rs 500 debited from A/c XX1234 on 18-12-26."],
            now: now,
            calendar: calendar,
            source: .paste
        )
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.entry?.source, .paste)
    }
}
