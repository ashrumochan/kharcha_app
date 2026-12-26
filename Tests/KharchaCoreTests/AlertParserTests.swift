import XCTest
@testable import KharchaCore

final class AlertParserTests: XCTestCase {
    private var calendar: Calendar!
    private var now: Date!
    private var parser: AlertParser!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 15, minute: 4))
        parser = AlertParser(now: now, calendar: calendar)
    }

    func testDebitedByRupees() {
        let draft = parser.parse("Your account has been debited by Rs. 500")
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.amountConfidence, .detected)
        XCTAssertEqual(draft.directionConfidence, .detected)
        XCTAssertEqual(draft.merchantConfidence, .missing)
        XCTAssertEqual(draft.dateConfidence, .assumed)
        XCTAssertEqual(draft.occurredAt, now)
    }

    func testUPIPaymentToMerchant() {
        let draft = parser.parse("UPI payment of ₹250 to Swiggy is successful")
        XCTAssertEqual(draft.amount, 250)
        XCTAssertEqual(draft.merchant, "Swiggy")
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.paymentMethod, "UPI")
        XCTAssertEqual(draft.category, .foodDining)
    }

    func testHDFCStyleAlertIgnoresBalanceAndStripsVPA() {
        let text = "Rs.500.00 debited from A/c **1234 on 18-12-26 to VPA swiggy@okhdfcbank. Avl Bal: Rs.10,000.00"
        let draft = parser.parse(text)
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.merchant, "Swiggy")
        XCTAssertEqual(draft.paymentMethod, "UPI · A/c **1234")
        XCTAssertEqual(calendar.component(.day, from: draft.occurredAt), 18)
        XCTAssertEqual(calendar.component(.month, from: draft.occurredAt), 12)
        XCTAssertEqual(calendar.component(.year, from: draft.occurredAt), 2026)
        XCTAssertEqual(draft.timeConfidence, .assumed)
        XCTAssertEqual(draft.category, .foodDining)
    }

    func testSBICompactDate() {
        let text = "Dear Customer, Rs.250.00 debited from your A/c XX1234 on 18Dec26 at SWIGGY. Avl Bal Rs.5000.00"
        let draft = parser.parse(text)
        XCTAssertEqual(draft.amount, 250)
        XCTAssertEqual(draft.merchant, "Swiggy")
        XCTAssertEqual(draft.paymentMethod, "A/c XX1234")
        XCTAssertEqual(calendar.component(.year, from: draft.occurredAt), 2026)
        XCTAssertEqual(calendar.component(.month, from: draft.occurredAt), 12)
        XCTAssertEqual(calendar.component(.day, from: draft.occurredAt), 18)
    }

    func testCardSpendIgnoresLimit() {
        let text = "INR 1,499.00 spent on ICICI Bank Card XX4421 on 18-Dec-26 at AMAZON. Avl Lmt INR 50,000.00"
        let draft = parser.parse(text)
        XCTAssertEqual(draft.amount, Decimal(1499))
        XCTAssertEqual(draft.merchant, "Amazon")
        XCTAssertEqual(draft.paymentMethod, "Card XX4421")
        XCTAssertEqual(draft.category, .shopping)
        XCTAssertEqual(draft.direction, .debit)
    }

    func testIndianGroupingAndUPIHandle() {
        let draft = parser.parse("Sent Rs.1,23,456.78 to landlord@ybl")
        XCTAssertEqual(draft.amount, Decimal(sign: .plus, exponent: -2, significand: 12345678))
        XCTAssertEqual(draft.merchant, "Landlord")
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.paymentMethod, "UPI")
    }

    func testSalaryCreditIsIncome() {
        let text = "Rs.10,000.00 credited to your A/c XX1234 on 18-12-26. Info: SALARY"
        let draft = parser.parse(text)
        XCTAssertEqual(draft.amount, 10000)
        XCTAssertEqual(draft.direction, .credit)
        XCTAssertEqual(draft.merchant, "Salary")
        XCTAssertEqual(draft.category, .income)
        XCTAssertEqual(draft.paymentMethod, "A/c XX1234")
    }

    func testICICIBeneficiaryCreditedAlertIsDebitWithBeneficiaryMerchant() {
        let draft = parser.parse("ICICI Bank Acct XX469 debited for Rs 1.00 on 20-Dec-26; SUSMITA SETHI credited. UPI:849429321896. Call 18002662 for dispute. SMS BLOCK 469 to 9215676766")
        XCTAssertEqual(draft.amount, 1)
        XCTAssertEqual(draft.amountConfidence, .detected)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.directionConfidence, .detected)
        XCTAssertEqual(draft.merchant, "Susmita Sethi")
        XCTAssertEqual(draft.paymentMethod, "UPI · A/c XX469")
        let components = calendar.dateComponents([.year, .month, .day], from: draft.occurredAt)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 12)
        XCTAssertEqual(components.day, 20)
    }

    func testRefundIsNotForcedToDebit() {
        let draft = parser.parse("Refund of Rs.199 from AMAZON credited to your card")
        XCTAssertEqual(draft.direction, .refund)
        XCTAssertEqual(draft.amount, 199)
        XCTAssertEqual(draft.merchant, "Amazon")
        XCTAssertEqual(draft.category, .shopping)
    }

    func testExplicitTime() {
        let draft = parser.parse("UPI payment of ₹250 to Swiggy is successful on 18-12-26 at 14:35")
        XCTAssertEqual(calendar.component(.hour, from: draft.occurredAt), 14)
        XCTAssertEqual(calendar.component(.minute, from: draft.occurredAt), 35)
        XCTAssertEqual(draft.timeConfidence, .detected)
    }

    func testMerchantRuleOverridesKeyword() {
        let custom = AlertParser(now: now, calendar: calendar, rules: ["swiggy": .groceries])
        let draft = custom.parse("UPI payment of ₹250 to Swiggy is successful")
        XCTAssertEqual(draft.category, .groceries)
    }

    func testPhonePeStylePaymentToSupermarket() {
        let draft = parser.parse("You paid ₹ 450 to More Supermarket using bank account XX1234 on 18-12-26")
        XCTAssertEqual(draft.amount, 450)
        XCTAssertEqual(draft.merchant, "More Supermarket")
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.paymentMethod, "A/c XX1234")
        XCTAssertEqual(draft.category, .groceries)
        XCTAssertEqual(draft.paymentConfidence, .detected)
    }

    func testWalletPayment() {
        let draft = parser.parse("Rs. 300 paid to Zomato from your Paytm Wallet")
        XCTAssertEqual(draft.amount, 300)
        XCTAssertEqual(draft.merchant, "Zomato")
        XCTAssertEqual(draft.paymentMethod, "Paytm Wallet")
        XCTAssertEqual(draft.category, .foodDining)
    }

    func testSBIUPITransactionFromAccount() {
        let text = "UPI txn of INR 250.00 from SBI A/c XX1234 on 18/12/26 to VPA swiggy@okhdfcbank"
        let draft = parser.parse(text)
        XCTAssertEqual(draft.amount, 250)
        XCTAssertEqual(draft.merchant, "Swiggy")
        XCTAssertEqual(draft.paymentMethod, "UPI · A/c XX1234")
        XCTAssertEqual(draft.category, .foodDining)
        XCTAssertEqual(calendar.component(.day, from: draft.occurredAt), 18)
        XCTAssertEqual(calendar.component(.month, from: draft.occurredAt), 12)
    }

    func testTwelveHourClockIsConverted() {
        let draft = parser.parse("UPI payment of ₹250 to Swiggy is successful on 18-12-26 at 2:35 PM")
        XCTAssertEqual(calendar.component(.hour, from: draft.occurredAt), 14)
        XCTAssertEqual(calendar.component(.minute, from: draft.occurredAt), 35)
        XCTAssertEqual(draft.timeConfidence, .detected)
    }

    func testDebitPrefersTransactionAmountOverCashback() {
        let text = "Rs. 500 debited to VPA zomato@ybl on 18-12-26. Cashback of Rs. 50 credited separately."
        let draft = parser.parse(text)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.merchant, "Zomato")
    }

    func testCreditCardPaymentIsDebit() {
        let text = "Rs. 2,500 paid on HDFC Credit Card XX4421 at Amazon on 18-12-26"
        let draft = parser.parse(text)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.amount, 2500)
        XCTAssertEqual(draft.merchant, "Amazon")
        XCTAssertEqual(draft.paymentMethod, "Card XX4421")
        XCTAssertEqual(draft.category, .shopping)
    }

    func testInfoNarrationExtractsMerchant() {
        let text = "Rs 250 debited from A/c XX1234 on 18-12-26. Info: UPI/SWIGGY/123456/PAYMENT"
        let draft = parser.parse(text)
        XCTAssertEqual(draft.merchant, "Swiggy")
        XCTAssertEqual(draft.category, .foodDining)
    }

    func testNamedMonthAndMonthFirstDates() {
        let named = parser.parse("Rs 500 debited at DMart on 18 December 2026")
        XCTAssertEqual(calendar.component(.day, from: named.occurredAt), 18)
        XCTAssertEqual(calendar.component(.month, from: named.occurredAt), 12)
        XCTAssertEqual(calendar.component(.year, from: named.occurredAt), 2026)

        let monthFirst = parser.parse("Rs 500 debited at DMart on Dec 18, 2026")
        XCTAssertEqual(calendar.component(.day, from: monthFirst.occurredAt), 18)
        XCTAssertEqual(calendar.component(.month, from: monthFirst.occurredAt), 12)
        XCTAssertEqual(calendar.component(.year, from: monthFirst.occurredAt), 2026)
    }

    func testYesBankCardSpendExtractsAtPrefixedMerchant() {
        let draft = parser.parse(
            "INR 93.00 spent on YES BANK Card X1017 @UPI_RAJENDRA POOJARY 26-12-2026 10:19:08 am. Avl Lmt INR 394,509.31. SMS BLKCC 1017 to 9840909000 if not you"
        )
        XCTAssertEqual(draft.amount, 93)
        XCTAssertEqual(draft.amountConfidence, .detected)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.directionConfidence, .detected)
        XCTAssertEqual(draft.merchant, "Rajendra Poojary")
        XCTAssertEqual(draft.paymentMethod, "Card X1017")
        XCTAssertEqual(calendar.component(.day, from: draft.occurredAt), 26)
        XCTAssertEqual(calendar.component(.month, from: draft.occurredAt), 12)
        XCTAssertEqual(calendar.component(.year, from: draft.occurredAt), 2026)
        XCTAssertEqual(calendar.component(.hour, from: draft.occurredAt), 10)
        XCTAssertEqual(calendar.component(.minute, from: draft.occurredAt), 19)
        XCTAssertEqual(draft.timeConfidence, .detected)
    }

    func testMissingAmountIsReported() {
        let draft = parser.parse("Your account has been debited")
        XCTAssertEqual(draft.amount, 0)
        XCTAssertEqual(draft.amountConfidence, .missing)
        XCTAssertEqual(draft.merchantConfidence, .missing)
    }

    func testBalancePrefixVariantsAreIgnored() {
        for prefix in ["Avl. Bal.", "Bal.", "Available Balance is", "Avl Bal:", "Available credit limit is", "Credit limit:"] {
            let text = "\(prefix) Rs 10,000. Rs 500 debited to VPA swiggy@okhdfcbank"
            let draft = parser.parse(text)
            XCTAssertEqual(draft.amount, 500, prefix)
            XCTAssertEqual(draft.amountConfidence, .detected, prefix)
        }
    }

    func testPostfixCashbackAmountIsNotUsedAsSpend() {
        let draft = parser.parse("₹50 cashback on purchase of ₹500 from Swiggy")
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.amountConfidence, .detected)
    }

    func testNEFTDoesNotAssumeAnOwnedAccountTransfer() {
        let draft = parser.parse("Rs 5,000 debited from A/c XX1234 on 18-12-26 to NEFT Rahul Sharma")
        XCTAssertEqual(draft.amount, 5000)
        XCTAssertEqual(draft.paymentMethod, "NEFT · A/c XX1234")
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.category, .other)
    }

    func testNEFTStripsRailTokenAndIgnoresSupportEmail() {
        let draft = parser.parse(
            "Rs 5,000 debited from A/c XX1234 on 18-12-26 to NEFT Rahul Sharma. For queries write to care@hdfcbank.com"
        )
        XCTAssertEqual(draft.amount, 5000)
        XCTAssertEqual(draft.merchant, "Rahul Sharma")
        XCTAssertEqual(draft.paymentMethod, "NEFT · A/c XX1234")
        XCTAssertEqual(draft.direction, .debit)
    }

    func testSupportEmailIsNotTreatedAsUPI() {
        let draft = parser.parse("Rs 500 debited from A/c XX1234 on 18-12-26. Contact care@hdfcbank.com")
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.paymentMethod, "A/c XX1234")
        XCTAssertEqual(draft.direction, .debit)
    }

    func testPaymentReceivedIsCredit() {
        let draft = parser.parse("Payment of Rs. 500 received from Zomato on 18-12-26 at 2:35 PM")
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.direction, .credit)
        XCTAssertEqual(draft.category, .income)
        XCTAssertEqual(draft.merchant, "Zomato")
    }

    func testRailSeparatorsAndReferenceAreStrippedFromMerchant() {
        let draft = parser.parse("Rs 500 debited to UPI-SWIGGY-123456 on 18-12-26")
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.merchant, "Swiggy")
        XCTAssertEqual(draft.paymentMethod, "UPI")
        XCTAssertEqual(draft.direction, .debit)
    }

    func testChargedCardAlertIsDebit() {
        let draft = parser.parse("Your card was charged Rs 500 at Amazon on 18-12-26")
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.directionConfidence, .detected)
        XCTAssertEqual(draft.merchant, "Amazon")
    }

    func testRefundFooterAfterDebitDoesNotChangeDirection() {
        let draft = parser.parse(
            "Rs. 500 debited from A/c XX1234 on 18-12-26. Refund of failed transaction, if any, will be credited."
        )
        XCTAssertEqual(draft.amount, 500)
        XCTAssertEqual(draft.direction, .debit)
        XCTAssertEqual(draft.directionConfidence, .detected)
    }
}
