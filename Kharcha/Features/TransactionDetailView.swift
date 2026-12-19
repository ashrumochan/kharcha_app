import KharchaCore
import SwiftData
import SwiftUI

struct TransactionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var transaction: Transaction
    @State private var showDeleteConfirm = false
    @State private var savedNotice = false

    var body: some View {
        Form {
            Section("Amount") {
                LabeledContent("Value", value: MoneyFormat.string(transaction.amount))
                Picker("Type", selection: directionBinding) {
                    ForEach(TransactionDirection.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                DatePicker("Date and time", selection: $transaction.occurredAt)
            }
            Section("Details") {
                TextField("Merchant", text: $transaction.merchant, axis: .vertical)
                TextField("Account or payment method", text: $transaction.paymentMethod)
                Picker("Category", selection: categoryBinding) {
                    ForEach(SpendCategory.allCases) { category in
                        Label(category.rawValue, systemImage: category.symbolName).tag(category)
                    }
                }
                Text("Changing the category is remembered for this merchant next time.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextField("Notes", text: $transaction.notes, axis: .vertical)
                LabeledContent("Source", value: transaction.source.title)
            }
            if let raw = transaction.rawAlertText, !raw.isEmpty {
                Section("Original alert") {
                    Text(raw)
                        .font(.callout)
                        .textSelection(.enabled)
                }
            }
            Section {
                Button("Delete transaction", role: .destructive) {
                    showDeleteConfirm = true
                }
            }
        }
        .navigationTitle(transaction.merchant.isEmpty ? "Transaction" : transaction.merchant)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            try? context.save()
        }
        .confirmationDialog("Delete this transaction?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(transaction)
                try? context.save()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes it from this iPhone and cannot be undone.")
        }
    }

    private var categoryBinding: Binding<SpendCategory> {
        Binding(
            get: { transaction.category },
            set: { newValue in
                let changed = newValue != transaction.category
                transaction.category = newValue
                if changed {
                    MerchantMemory.remember(merchant: transaction.merchant, category: newValue, in: context)
                    savedNotice = true
                }
            }
        )
    }

    private var directionBinding: Binding<TransactionDirection> {
        Binding(
            get: { transaction.direction },
            set: { transaction.direction = $0 }
        )
    }
}

enum MerchantMemory {
    /// Saves a merchant → category mapping. If the category now matches the
    /// keyword engine's suggestion, any older rule is removed instead.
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

    static func clearRules(in context: ModelContext) {
        let rules = (try? context.fetch(FetchDescriptor<MerchantRule>())) ?? []
        for rule in rules {
            context.delete(rule)
        }
        try? context.save()
    }
}
