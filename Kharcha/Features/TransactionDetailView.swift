import KharchaCore
import SwiftData
import SwiftUI

struct TransactionDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var transaction: Transaction

    var body: some View {
        Form {
            Section("Amount") {
                LabeledContent("Value", value: MoneyFormat.string(transaction.amount))
                LabeledContent("Type", value: transaction.direction.title)
                LabeledContent("When", value: transaction.occurredAt.formatted(date: .abbreviated, time: .shortened))
            }
            Section("Details") {
                LabeledContent("Merchant", value: transaction.merchant)
                LabeledContent("Payment", value: transaction.paymentMethod.isEmpty ? "Not set" : transaction.paymentMethod)
                LabeledContent("Source", value: transaction.source.title)
                TextField("Notes", text: $transaction.notes, axis: .vertical)
            }
            Section("Category") {
                Picker("Category", selection: $transaction.categoryRaw) {
                    ForEach(SpendCategory.allCases) { category in
                        Label(category.rawValue, systemImage: category.symbolName).tag(category.rawValue)
                    }
                }
                Text("Changing the category remembers it for this merchant.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let raw = transaction.rawAlertText, !raw.isEmpty {
                Section("Original alert") {
                    Text(raw)
                        .font(.callout)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(transaction.merchant)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: transaction.categoryRaw) { _, _ in
            MerchantMemory.remember(
                merchant: transaction.merchant,
                category: transaction.category,
                in: context
            )
        }
    }
}

enum MerchantMemory {
    static func remember(merchant: String, category: SpendCategory, in context: ModelContext) {
        let key = MerchantNormalizer.key(for: merchant)
        guard !key.isEmpty else { return }
        let existing = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
        if let rule = existing.first(where: { $0.merchantKey == key }) {
            rule.category = category
            rule.updatedAt = Date()
        } else {
            context.insert(MerchantRule(merchantKey: key, category: category))
        }
        try? context.save()
    }
}
