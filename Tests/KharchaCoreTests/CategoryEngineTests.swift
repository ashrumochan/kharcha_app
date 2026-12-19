import XCTest
@testable import KharchaCore

final class CategoryEngineTests: XCTestCase {
    func testKeywordBuckets() {
        XCTAssertEqual(suggest("Blinkit", "order"), .groceries)
        XCTAssertEqual(suggest("Uber", "ride"), .transport)
        XCTAssertEqual(suggest("BESCOM", "electricity"), .bills)
        XCTAssertEqual(suggest("Netflix", "plan"), .subscriptions)
        XCTAssertEqual(suggest("PVR", "tickets"), .entertainment)
        XCTAssertEqual(suggest("Apollo Pharmacy", "medicines"), .health)
        XCTAssertEqual(suggest("MakeMyTrip", "flight"), .travel)
        XCTAssertEqual(suggest("Udemy", "course fees"), .education)
        XCTAssertEqual(suggest("NEFT", "self transfer"), .transfers)
        XCTAssertEqual(suggest("Corner shop", "misc"), .other)
    }

    func testAmazonPrimeBeatsAmazon() {
        XCTAssertEqual(suggest("Amazon Prime", "membership"), .subscriptions)
        XCTAssertEqual(suggest("Amazon", "order"), .shopping)
    }

    func testShortKeywordDoesNotMatchInsideAnotherWord() {
        XCTAssertEqual(suggest("Solar Power", "panel"), .other)
    }

    func testSavedCorrectionWins() {
        let category = CategoryEngine.suggest(
            merchant: "Swiggy",
            text: "dinner",
            direction: .debit,
            rules: ["swiggy": .health]
        )
        XCTAssertEqual(category, .health)
    }

    func testCreditRemainsIncomeWithAnExpenseRule() {
        XCTAssertEqual(
            CategoryEngine.suggest(merchant: "Employer", text: "salary", direction: .credit),
            .income
        )
        XCTAssertEqual(
            CategoryEngine.suggest(
                merchant: "Employer",
                text: "salary",
                direction: .credit,
                rules: ["employer": .other]
            ),
            .income
        )
    }

    func testNormalizerMatchesHandleToPlainName() {
        XCTAssertEqual(MerchantNormalizer.key(for: "swiggy@okhdfcbank"), "swiggy")
        XCTAssertEqual(MerchantNormalizer.key(for: "Swiggy"), "swiggy")
        XCTAssertEqual(MerchantNormalizer.displayName(from: "landlord@ybl"), "Landlord")
    }

    func testExpandedIndianMerchantBuckets() {
        XCTAssertEqual(suggest("More Supermarket", "paid"), .groceries)
        XCTAssertEqual(suggest("Reliance Fresh", "groceries"), .groceries)
        XCTAssertEqual(suggest("IndiGo", "flight"), .travel)
        XCTAssertEqual(suggest("LIC", "premium"), .bills)
        XCTAssertEqual(suggest("Apollo Pharmacy", "medicines"), .health)
        XCTAssertEqual(suggest("JioCinema", "subscription"), .subscriptions)
        XCTAssertEqual(suggest("House rent", "monthly"), .bills)
        XCTAssertEqual(suggest("Lenskart", "glasses"), .health)
        XCTAssertEqual(suggest("PhysicsWallah", "course"), .education)
        XCTAssertEqual(suggest("Reliance Digital", "electronics"), .shopping)
    }

    func testKnownMerchantBeatsBoilerplateAlertWords() {
        XCTAssertEqual(suggest("Zomato", "Sent Rs. 500 to Zomato using UPI"), .foodDining)
        XCTAssertEqual(suggest("Rahul", "Sent Rs. 500 to Rahul using UPI"), .other)
        XCTAssertEqual(suggest("Landlord", "Rent paid via NEFT"), .bills)
    }

    func testFullAlertWithUpiDoesNotTurnFoodIntoTransfer() {
        let category = CategoryEngine.suggest(
            merchant: "Swiggy",
            text: "UPI payment of ₹250 to Swiggy is successful",
            direction: .debit
        )
        XCTAssertEqual(category, .foodDining)
    }

    func testDisplayNamePreservesBrandCasing() {
        XCTAssertEqual(MerchantNormalizer.displayName(from: "SWIGGY"), "Swiggy")
        XCTAssertEqual(MerchantNormalizer.displayName(from: "bescom"), "BESCOM")
        XCTAssertEqual(MerchantNormalizer.displayName(from: "bigbasket"), "BigBasket")
        XCTAssertEqual(MerchantNormalizer.displayName(from: "make my trip"), "MakeMyTrip")
        XCTAssertEqual(MerchantNormalizer.displayName(from: "d-mart"), "DMart")
    }

    func testRememberedRuleMatchesHandleAndPlainName() {
        let rules = ["swiggy": SpendCategory.subscriptions]
        XCTAssertEqual(
            CategoryEngine.suggest(merchant: "Swiggy", text: "dinner", direction: .debit, rules: rules),
            .subscriptions
        )
        XCTAssertEqual(
            MerchantNormalizer.key(for: "swiggy@okhdfcbank"),
            MerchantNormalizer.key(for: "SWIGGY")
        )
    }

    func testIndianLanguageMerchantKeysRemainDistinct() {
        XCTAssertFalse(MerchantNormalizer.key(for: "स्विगी").isEmpty)
        XCTAssertNotEqual(MerchantNormalizer.key(for: "स्विगी"), MerchantNormalizer.key(for: "किराना"))
    }

    private func suggest(_ merchant: String, _ text: String) -> SpendCategory {
        CategoryEngine.suggest(merchant: merchant, text: text, direction: .debit)
    }
}
