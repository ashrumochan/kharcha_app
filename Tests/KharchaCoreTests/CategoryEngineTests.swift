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

    func testCreditDefaultsToIncomeUnlessARuleExists() {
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
            .other
        )
    }

    func testNormalizerMatchesHandleToPlainName() {
        XCTAssertEqual(MerchantNormalizer.key(for: "swiggy@okhdfcbank"), "swiggy")
        XCTAssertEqual(MerchantNormalizer.key(for: "Swiggy"), "swiggy")
        XCTAssertEqual(MerchantNormalizer.displayName(from: "landlord@ybl"), "Landlord")
    }

    private func suggest(_ merchant: String, _ text: String) -> SpendCategory {
        CategoryEngine.suggest(merchant: merchant, text: text, direction: .debit)
    }
}
