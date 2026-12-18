import Foundation
import SwiftData

public enum KharchaStore {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([Transaction.self, MerchantRule.self, AppSettings.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @MainActor
    public static func prepare(context: ModelContext, now: Date = Date()) {
        let transactionCount = (try? context.fetchCount(FetchDescriptor<Transaction>())) ?? 0
        if transactionCount == 0 {
            for entry in SampleData.entries(reference: now) {
                context.insert(Transaction(entry: entry, createdAt: now))
            }
        }
        let settingsCount = (try? context.fetchCount(FetchDescriptor<AppSettings>())) ?? 0
        if settingsCount == 0 {
            context.insert(AppSettings())
        }
        try? context.save()
    }

    public static func ruleMap(_ rules: [MerchantRule]) -> [String: SpendCategory] {
        var map: [String: SpendCategory] = [:]
        for rule in rules {
            map[rule.merchantKey] = rule.category
        }
        return map
    }
}
