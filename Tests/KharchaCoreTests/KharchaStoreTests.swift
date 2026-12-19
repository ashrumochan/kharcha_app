import SwiftData
import XCTest
@testable import KharchaCore

@MainActor
final class KharchaStoreTests: XCTestCase {
    func testPrepareSeedsOnceAndKeepsSettings() throws {
        let container = try KharchaStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let now = Date(timeIntervalSince1970: 1_766_000_000)
        try KharchaStore.prepare(context: context, now: now)
        let first = try context.fetchCount(FetchDescriptor<Transaction>())
        XCTAssertGreaterThan(first, 20)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<AppSettings>()), 1)
        let settings = try XCTUnwrap(try context.fetch(FetchDescriptor<AppSettings>()).first)
        XCTAssertTrue(settings.didSeedSampleData)

        try KharchaStore.prepare(context: context, now: now)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), first)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<AppSettings>()), 1)
    }

    func testDeletingEverythingDoesNotResurrectSamples() throws {
        let container = try KharchaStore.makeContainer(inMemory: true)
        let context = container.mainContext
        try KharchaStore.prepare(context: context)
        let transactions = try context.fetch(FetchDescriptor<Transaction>())
        for transaction in transactions {
            context.delete(transaction)
        }
        try context.save()

        try KharchaStore.prepare(context: context)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), 0)
    }

    func testSeedingCanBeDisabledForCloudStores() throws {
        let container = try KharchaStore.makeContainer(inMemory: true)
        let context = container.mainContext
        try KharchaStore.prepare(context: context, seedSamples: false)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), 0)
        let settings = try XCTUnwrap(try context.fetch(FetchDescriptor<AppSettings>()).first)
        XCTAssertTrue(settings.didSeedSampleData)
    }

    func testRuleMapUsesLatestValuePerMerchantKey() {
        let rules = [
            MerchantRule(merchantKey: "swiggy", category: .groceries),
            MerchantRule(merchantKey: "uber", category: .travel)
        ]
        let map = KharchaStore.ruleMap(rules)
        XCTAssertEqual(map["swiggy"], .groceries)
        XCTAssertEqual(map["uber"], .travel)
    }
}
