import KharchaCore
import SwiftData
import SwiftUI

struct ReviewDraftView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var rules: [MerchantRule]

    @State private var draft: TransactionDraft
    @State private var amountText: String
    @State private var categoryLocked = false
    let source: TransactionSource
    var onSaved: () -> Void

    init(draft: TransactionDraft, source: TransactionSource, onSaved: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        _amountText = State(initialValue: draft.amountConfidence == .missing ? "" : MoneyFormat.editable(draft.amount))
        self.source = source
        self.onSaved = onSaved
    }

    var body: some View {
        Form {
            Section {
                Text("Check these fields before saving. Detected values came from the alert. Assumed values were filled in because the alert left them out.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Amount") {
                TextField("Amount", text: $amountText)
                    .keyboardType(.decimalPad)
                confidence(draft.amountConfidence)
                Picker("Type", selection: $draft.direction) {
                    ForEach(TransactionDirection.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                confidence(draft.directionConfidence)
            }
            Section("When") {
                DatePicker("Date and time", selection: $draft.occurredAt)
                confidence(draft.dateConfidence)
                if draft.timeConfidence == .assumed {
                    Text("Time was not in the alert, so it is set to noon or to now.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Details") {
                TextField("Merchant", text: $draft.merchant)
                    .onChange(of: draft.merchant) { _, newValue in
                        guard !categoryLocked else { return }
                        draft.category = CategoryEngine.suggest(
                            merchant: newValue,
                            text: draft.rawText,
                            direction: draft.direction,
                            rules: KharchaStore.ruleMap(rules)
                        )
                    }
                confidence(draft.merchantConfidence)
                TextField("Account or payment method", text: $draft.paymentMethod)
                confidence(draft.paymentConfidence)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                Picker("Category", selection: $draft.category) {
                    ForEach(SpendCategory.allCases) { item in
                        Label(item.rawValue, systemImage: item.symbolName).tag(item)
                    }
                }
                .onChange(of: draft.category) { _, _ in
                    categoryLocked = true
                }
            }
            if !draft.rawText.isEmpty {
                Section("Original alert") {
                    Text(draft.rawText)
                        .font(.callout)
                        .textSelection(.enabled)
                }
            }
            Section {
                Button("Save transaction", action: save)
                    .disabled(!canSave)
            }
        }
        .navigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var canSave: Bool {
        guard let amount = MoneyFormat.parse(amountText), amount > 0 else { return false }
        return !draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func confidence(_ value: DetectionConfidence) -> some View {
        Text(value.title)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func save() {
        guard let amount = MoneyFormat.parse(amountText), amount > 0 else { return }
        let merchant = draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestion = CategoryEngine.keywordSuggestion(
            merchant: merchant,
            text: draft.rawText,
            direction: draft.direction
        )
        let transaction = Transaction(
            amount: amount,
            occurredAt: draft.occurredAt,
            merchant: merchant,
            paymentMethod: draft.paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: draft.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            category: draft.category,
            direction: draft.direction,
            source: source,
            rawAlertText: draft.rawText
        )
        context.insert(transaction)
        if draft.category != suggestion {
            MerchantMemory.remember(merchant: merchant, category: draft.category, in: context)
        } else {
            try? context.save()
        }
        onSaved()
        dismiss()
    }
}
