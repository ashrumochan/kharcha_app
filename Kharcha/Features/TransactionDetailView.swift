import KharchaCore
import SwiftData
import SwiftUI

struct TransactionDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let transaction: Transaction
    @State private var draft: LedgerEntry
    @State private var amountText: String
    @State private var showDeleteConfirm = false

    init(transaction: Transaction) {
        self.transaction = transaction
        _draft = State(initialValue: transaction.ledgerEntry)
        _amountText = State(initialValue: MoneyFormat.editable(transaction.amount))
    }

    private var valid: Bool {
        (MoneyFormat.parse(amountText) ?? 0) > 0
            && !draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section("Amount") {
                TextField("Amount in rupees", text: $amountText)
                    .keyboardType(.decimalPad)
                Picker("Type", selection: $draft.direction) {
                    ForEach(TransactionDirection.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                DatePicker("Date and time", selection: $draft.occurredAt)
            }
            Section("Details") {
                TextField("Merchant", text: $draft.merchant, axis: .vertical)
                TextField("Account or payment method", text: $draft.paymentMethod)
                Picker("Category", selection: $draft.category) {
                    ForEach(draft.direction.categories) { category in
                        Label(category.rawValue, systemImage: category.symbolName).tag(category)
                    }
                }
                TextField("Notes", text: $draft.notes, axis: .vertical)
                LabeledContent("Source", value: transaction.source.title)
            }
            if let raw = transaction.rawAlertText, !raw.isEmpty {
                Section("Original alert") {
                    Text(raw).font(.callout).textSelection(.enabled)
                }
            }
            Section {
                Button("Delete transaction", role: .destructive) { showDeleteConfirm = true }
            }
        }
        .navigationTitle(transaction.merchant.isEmpty ? "Transaction" : transaction.merchant)
        .onChange(of: draft.direction) { _, _ in
            draft.category = draft.direction.normalizedCategory(draft.category)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(!valid)
            }
        }
        .storageErrorAlert()
        .confirmationDialog("Delete this transaction?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(transaction)
                if PersistenceController.shared.save(context) { dismiss() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the transaction and cannot be undone.")
        }
    }

    private func save() {
        guard valid, let amount = MoneyFormat.parse(amountText) else { return }
        let categoryChanged = transaction.category != draft.category
        transaction.amount = amount
        transaction.direction = draft.direction
        transaction.occurredAt = draft.occurredAt
        transaction.merchant = draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        transaction.paymentMethod = draft.paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines)
        transaction.category = draft.category
        transaction.notes = draft.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = PersistenceController.shared.perform(context) {
            if categoryChanged {
                try MerchantMemory.remember(
                    merchant: transaction.merchant,
                    category: draft.category,
                    direction: transaction.direction,
                    in: context
                )
            }
        }
        if saved { dismiss() }
    }
}

enum MerchantMemory {
    /// Stages a merchant category correction in the current context. Credits
    /// always categorise as Income, so a credit's category must not become a
    /// rule that later forces this merchant's debits into a mismatched bucket.
    static func remember(
        merchant: String,
        category: SpendCategory,
        direction: TransactionDirection,
        in context: ModelContext
    ) throws {
        guard direction != .credit else { return }
        let key = MerchantNormalizer.key(for: merchant)
        guard !key.isEmpty else { return }
        let existing = try context.fetch(FetchDescriptor<MerchantRule>())
        if let rule = existing.first(where: { $0.merchantKey == key }) {
            rule.category = category
            rule.updatedAt = Date()
        } else {
            context.insert(MerchantRule(merchantKey: key, category: category))
        }
    }

    static func clearRules(in context: ModelContext) throws {
        let rules = try context.fetch(FetchDescriptor<MerchantRule>())
        for rule in rules {
            context.delete(rule)
        }
    }
}
