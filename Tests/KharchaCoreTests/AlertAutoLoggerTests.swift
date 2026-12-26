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
                     "Get ₹20 cashback on successful purchase of ₹500.",
                     "Get 5% back when your card is used at Amazon for Rs 500.",
                     "Card can be used at Amazon for Rs 500."] {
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

    func testNegativeAndPromotionalWordingIsNotLogged() {
        for text in [
            "Rs 500 was not debited from your account.",
            "Rs 500 was not deducted from your account.",
            "Rs 500 was not\n\tdebited from your account.",
            "Your card is eligible for cashback when used at Amazon for Rs 500.",
            "Rs 500 transaction was not completed."
        ] {
            XCTAssertEqual(AlertAutoLogger.prepare(text: text).status, .ignored, text)
        }
    }

    func testEmptyAndMissingAmountTextsAreIgnored() {
        XCTAssertEqual(AlertAutoLogger.prepare(text: "   ", calendar: calendar).status, .ignored)
        XCTAssertEqual(AlertAutoLogger.prepare(text: "Your account has been debited", calendar: calendar).status, .ignored)
        let senderOnly = AlertAutoLogger.prepare(text: "YES BANK", calendar: calendar)
        XCTAssertEqual(senderOnly.status, .ignored)
        XCTAssertTrue(senderOnly.reason.contains("YES BANK"))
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

    func testCommonCardAndCompletedPaymentAlertsAreReady() {
        for text in [
            "Your HDFC Bank Credit Card XX4421 has been used for Rs. 1,499.00 at AMAZON on 17-Dec-2026. Available limit Rs. 48,501.",
            "Your payment of Rs. 500 to Swiggy was successful."
        ] {
            let result = AlertAutoLogger.prepare(text: text)
            XCTAssertEqual(result.status, .ready, text)
            XCTAssertEqual(result.entry?.direction, .debit, text)
        }
    }

    func testCompletedRefundIsReady() {
        let result = AlertAutoLogger.prepare(text: "Your refund of Rs. 500 has been processed.")
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.direction, .refund)
        XCTAssertEqual(result.entry?.amount, 500)
    }

    func testPaymentRequestsAreIgnored() {
        for text in [
            "Payment request of Rs 500 received from Swiggy. Pay now.",
            "Collect request of Rs 500 from Zomato is pending.",
            "Rs 500 payment request received. Approve in your UPI app."
        ] {
            XCTAssertEqual(AlertAutoLogger.prepare(text: text).status, .ignored, text)
        }
    }

    func testTransferredAndSuccessfullyProcessedAreReady() {
        let transfer = AlertAutoLogger.prepare(text: "Rs 500 transferred to Rahul Sharma on 18-12-26.")
        XCTAssertEqual(transfer.status, .ready)
        XCTAssertEqual(transfer.entry?.direction, .debit)
        XCTAssertEqual(transfer.entry?.amount, 500)

        let processed = AlertAutoLogger.prepare(
            text: "Your payment of Rs 500 to Swiggy has been successfully processed."
        )
        XCTAssertEqual(processed.status, .ready)
        XCTAssertEqual(processed.entry?.direction, .debit)
        XCTAssertEqual(processed.entry?.amount, 500)
    }

    func testFailedTransactionRefundIsReady() {
        let result = AlertAutoLogger.prepare(
            text: "Refund of Rs 500 for your failed transaction has been credited to your account."
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.direction, .refund)
        XCTAssertEqual(result.entry?.amount, 500)
    }

    func testWordBoundaryDoesNotRejectMerchantNames() {
        for text in ["Rs 500 paid to Hotpot.", "Rs 500 paid at Darwin Cafe."] {
            let result = AlertAutoLogger.prepare(text: text)
            XCTAssertEqual(result.status, .ready, text)
            XCTAssertEqual(result.entry?.amount, 500, text)
        }
    }

    func testPromoWhenCardUsedIsIgnored() {
        for text in [
            "Get Rs 100 off when your card is used at Amazon for Rs 500.",
            "Save Rs 50 when you shop at Swiggy for Rs 500."
        ] {
            XCTAssertEqual(AlertAutoLogger.prepare(text: text).status, .ignored, text)
        }
    }

    func testCompletedDebitWithOtpSafetyFooterIsReady() {
        let result = AlertAutoLogger.prepare(
            text: "Rs. 500 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank. Never share your OTP/PIN with anyone.",
            now: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.amount, 500)
    }

    func testCardChargedAlertIsReady() {
        let result = AlertAutoLogger.prepare(
            text: "Your HDFC Bank Credit Card XX4421 was charged Rs. 1,499.00 at AMAZON on 17-Dec-2026.",
            now: date(2026, 12, 18),
            calendar: calendar
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.amount, 1499)
        XCTAssertEqual(result.entry?.direction, .debit)
    }

    func testCardCanBeChargedPromoIsIgnored() {
        XCTAssertEqual(
            AlertAutoLogger.prepare(text: "Card can be charged at Amazon for Rs 500.").status,
            .ignored
        )
    }

    func testRefundBeingProcessedIsIgnoredButProcessedReversalIsReady() {
        XCTAssertEqual(
            AlertAutoLogger.prepare(text: "Refund of Rs 500 is being processed.").status,
            .ignored
        )
        let reversal = AlertAutoLogger.prepare(text: "Reversal of Rs 500 has been processed.")
        XCTAssertEqual(reversal.status, .ready)
        XCTAssertEqual(reversal.entry?.direction, .refund)
    }

    func testICICIDebitAlertWithBeneficiaryCreditedWordingIsReady() {
        let result = AlertAutoLogger.prepare(
            text: "ICICI Bank Acct XX469 debited for Rs 1.00 on 20-Dec-26; SUSMITA SETHI credited. UPI:849429321896. Call 18002662 for dispute. SMS BLOCK 469 to 9215676766",
            now: date(2026, 12, 20),
            calendar: calendar
        )
        XCTAssertEqual(result.status, .ready, result.reason)
        XCTAssertEqual(result.entry?.amount, 1)
        XCTAssertEqual(result.entry?.direction, .debit)
        XCTAssertEqual(result.entry?.merchant, "Susmita Sethi")
        XCTAssertEqual(result.entry?.paymentMethod, "UPI · A/c XX469")
    }

    func testYesBankCardSpendAlertIsReady() {
        let result = AlertAutoLogger.prepare(
            text: "INR 93.00 spent on YES BANK Card X1017 @UPI_RAJENDRA POOJARY 26-12-2026 10:19:08 am. Avl Lmt INR 394,509.31. SMS BLKCC 1017 to 9840909000 if not you",
            now: date(2026, 12, 26),
            calendar: calendar
        )
        XCTAssertEqual(result.status, .ready, result.reason)
        XCTAssertEqual(result.entry?.amount, 93)
        XCTAssertEqual(result.entry?.direction, .debit)
        XCTAssertEqual(result.entry?.merchant, "Rajendra Poojary")
        XCTAssertEqual(result.entry?.paymentMethod, "Card X1017")
    }

    func testOtpDeliveryVariantsAreIgnored() {
        for text in [
            "Your OTP for payment of Rs 500 to Swiggy is 123456. Do not share it with anyone.",
            "OTP for transaction of Rs 500 at Amazon: 654321",
            "One-time password 445566 for your purchase of Rs 500 at Zomato."
        ] {
            XCTAssertEqual(AlertAutoLogger.prepare(text: text).status, .ignored, text)
        }
    }

    func testOtpSafetyFooterVariantsDoNotRejectCompletedDebit() {
        for text in [
            "Rs 500 debited from A/c XX1234 at Swiggy. Do not share your OTP with anyone.",
            "Rs 500 debited from A/c XX1234 at Swiggy. Bank never asks for OTP.",
            "Rs 500 debited from A/c XX1234 at Swiggy. No OTP is required for this transaction."
        ] {
            let result = AlertAutoLogger.prepare(text: text)
            XCTAssertEqual(result.status, .ready, text)
            XCTAssertEqual(result.entry?.amount, 500, text)
        }
    }

    func testFailedRefundsAndCreditsAreIgnored() {
        for text in [
            "Refund of Rs 500 failed.",
            "Refund of Rs 500 could not be credited.",
            "Refund of Rs 500 was not processed.",
            "Rs 500 was not credited to your account.",
            "Refund of Rs 500 not yet credited.",
            "Your payment of Rs 500 to Swiggy was rejected."
        ] {
            XCTAssertEqual(AlertAutoLogger.prepare(text: text).status, .ignored, text)
        }
    }

    func testCompletedRefundPhrasingsAreReady() {
        for text in [
            "Refund of Rs 500 has been completed.",
            "Refund of Rs 500 processed successfully.",
            "Refund of Rs 500 has been successfully processed.",
            "Refund of Rs 500 was credited to your account.",
            "Refund of Rs 500 for your failed UPI transaction was credited."
        ] {
            let result = AlertAutoLogger.prepare(text: text)
            XCTAssertEqual(result.status, .ready, text)
            XCTAssertEqual(result.entry?.direction, .refund, text)
            XCTAssertEqual(result.entry?.amount, 500, text)
        }
    }

    func testSuccessfulAlertWithConditionalFailureFooterIsReady() {
        let result = AlertAutoLogger.prepare(
            text: "Rs 500 debited from A/c XX1234 at Swiggy. If the transaction failed, the amount will be credited back."
        )
        XCTAssertEqual(result.status, .ready)
        XCTAssertEqual(result.entry?.amount, 500)
        XCTAssertEqual(result.entry?.direction, .debit)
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
