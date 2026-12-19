import Foundation
import SwiftData

public enum KharchaStore {
    public static func makeContainer(
        inMemory: Bool = false,
        cloudKit: Bool = false
    ) throws -> ModelContainer {
        let schema = Schema([
            Transaction.self,
            MerchantRule.self,
            CategoryBudget.self,
            AppSettings.self
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: (cloudKit && !inMemory) ? .automatic : .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Prepares settings and, on a brand-new local store, inserts sample data once.
    /// Sample seeding is remembered so deleting everything never resurrects samples.
    @MainActor
    public static func prepare(
        context: ModelContext,
        now: Date = Date(),
        seedSamples: Bool = true
    ) throws {
        let settings: AppSettings
        if let existing = try context.fetch(FetchDescriptor<AppSettings>()).first {
            settings = existing
        } else {
            let created = AppSettings()
            context.insert(created)
            settings = created
        }

        if !settings.didSeedSampleData {
            let transactionCount = try context.fetchCount(FetchDescriptor<Transaction>())
            if seedSamples && transactionCount == 0 {
                for entry in SampleData.entries(reference: now) {
                    context.insert(Transaction(entry: entry, createdAt: now))
                }
            }
            settings.didSeedSampleData = true
        }
        try context.save()
    }

    public static func ruleMap(_ rules: [MerchantRule]) -> [String: SpendCategory] {
        var map: [String: SpendCategory] = [:]
        for rule in rules.sorted(by: { $0.updatedAt < $1.updatedAt }) {
            map[rule.merchantKey] = rule.category
        }
        return map
    }
}
