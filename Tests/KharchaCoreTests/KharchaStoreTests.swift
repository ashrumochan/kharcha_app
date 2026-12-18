import SwiftData
import XCTest
@testable import KharchaCore

@MainActor
final class KharchaStoreTests: XCTestCase {
    func testPrepareSeedsOnceAndKeepsSettings() throws {
        let container = try KharchaStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let now = Date(timeIntervalSince1970: 1_766_000_000)
        KharchaStore.prepare(context: context, now: now)
        let first = try context.fetchCount(FetchDescriptor<Transaction>())
        XCTAssertGreaterThan(first, 20)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<AppSettings>()), 1)
        KharchaStore.prepare(context: context, now: now)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Transaction>()), first)
    }
}
