import XCTest
@testable import KharchaCore

final class AlertAutoLoggerTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testBankDebitAlertIsReadyToLogAutomatically() {
        let result = AlertAutoLogger.prepare(
            text: "Rs. 450 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank.",
            now: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.amount, 450)
        XCTAssertEqual(result.entry?.merchant, "Swiggy")
        XCTAssertEqual(result.entry?.category, .foodDining)
        XCTAssertEqual(result.entry?.source, .automation)
        XCTAssertEqual(result.entry?.direction, .debit)
    }

    func testCreditAlertIsReady() {
        let result = AlertAutoLogger.prepare(
            text: "Rs 85,000 credited to your account XX9012 from EMPLOYER on 18-12-26.",
            now: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.direction, .credit)
        XCTAssertEqual(result.entry?.category, .income)
    }

    func testCashbackMentionDoesNotTurnPurchaseIntoIncome() {
        let result = AlertAutoLogger.prepare(
            text: "Cashback ₹20 on purchase of ₹500 was successful.",
            now: date(2026, 12, 18), calendar: calendar
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.direction, .debit)
        XCTAssertEqual(result.entry?.amount, 500)
    }

    func testRewardAmountAloneIsNotUsedAsPurchaseAmount() {
        let result = AlertAutoLogger.prepare(text: "Cashback ₹20 on your successful purchase.")
        XCTAssertEqual(result.status, .ignored)
    }

    func testPromotionalPurchaseLanguageIsNotLogged() {
        for text in ["Cashback available on successful purchase of ₹500.",
                     "Get ₹20 cashback on successful purchase of ₹500."] {
            XCTAssertEqual(AlertAutoLogger.prepare(text: text).status, .ignored)
        }
    }

    func testRefundPolicyDoesNotChangeDebitDirection() {
        let result = AlertAutoLogger.prepare(text: "Your account was debited ₹500. For refund policy visit the website.")
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.direction, .debit)
    }

    func testDuplicateAlertIsSkipped() {
        let first = AlertAutoLogger.prepare(
            text: "Rs. 450 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank.",
            now: date(2026, 12, 18),
            calendar: calendar
        )
        let entry = first.entry!
        let second = AlertAutoLogger.prepare(
            text: "Rs 450 debited from A/c XX1234 on 18-12-26 to VPA SWIGGY@okhdfcbank",
            now: date(2026, 12, 18),
            calendar: calendar,
            existing: [entry]
        )
        XCTAssertEqual(second.status, .duplicate)
        XCTAssertNil(second.entry)
    }

    func testOtpPromoBalanceAndDeclinedAlertsAreIgnored() {
        let texts = [
            "123456 is your OTP for a transaction of Rs 450 at Swiggy. Do not share it.",
            "Get Rs 500 cashback on your next order at Zomato!",
            "Your available balance is Rs 25,000.00 as on 18-12-26.",
            "Your transaction of Rs 450 at Amazon was declined due to insufficient balance.",
            "Rs 450 debited from A/c XX1234 at Amazon failed. Please retry."
        ]
        for text in texts {
            let result = AlertAutoLogger.prepare(
                text: text,
                now: date(2026, 12, 18),
                calendar: calendar
            )
            XCTAssertNotEqual(result.status, .ready, "Should ignore: \(text)")
            XCTAssertNil(result.entry)
        }
    }

    func testEmptyAndMissingAmountTextsAreIgnored() {
        XCTAssertEqual(AlertAutoLogger.prepare(text: "   ", calendar: calendar).status, .ignored)
        XCTAssertEqual(AlertAutoLogger.prepare(text: "Your account has been debited", calendar: calendar).status, .ignored)
    }

    func testMissingMerchantFallsBackToUnknown() {
        let result = AlertAutoLogger.prepare(
            text: "Rs 500 debited from A/c XX1234 on 18-12-26.",
            now: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.merchant, "Unknown")
    }

    func testPendingAndOtpMessagesAreNeverLogged() {
        for text in [
            "OTP 123456 for payment of Rs 500 to Swiggy. Do not share.",
            "Payment of Rs 500 to Swiggy initiated successfully.",
            "Payment of Rs 500 to Swiggy"
        ] {
            XCTAssertEqual(AlertAutoLogger.prepare(text: text).status, .ignored)
        }
    }

    func testSimilarChargesWithoutIdenticalAlertsAreNotConfirmedDuplicates() {
        let first = AlertAutoLogger.prepare(text: "Rs 250 paid to Swiggy. Ref 123456789")
        let entry = try! XCTUnwrap(first.entry)
        let second = AlertAutoLogger.prepare(text: "Rs 250 paid to Swiggy. Ref 987654321", existing: [entry])
        XCTAssertEqual(second.status, .ready)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 15))!
    }
}
