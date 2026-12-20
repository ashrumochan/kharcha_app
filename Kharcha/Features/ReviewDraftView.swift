import KharchaCore
import SwiftData
import SwiftUI

struct ReviewDraftView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var rules: [MerchantRule]
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]

    @State private var draft: TransactionDraft
    @State private var amountText: String
    @State private var categoryEdited = false
    @State private var pendingDuplicate: LedgerEntry?
    @State private var showDuplicateWarning = false
    let source: TransactionSource
    let original: TransactionDraft
    var onSaved: () -> Void

    init(draft: TransactionDraft, source: TransactionSource, onSaved: @escaping () -> Void) {
        _draft = State(initialValue: draft)
        _amountText = State(initialValue: draft.amountConfidence == .missing ? "" : MoneyFormat.editable(draft.amount))
        self.source = source
        self.original = draft
        self.onSaved = onSaved
    }

    var body: some View {
        Form {
            Section {
                Text("Check these fields before saving. Detected values came from the alert; assumed values were filled in because the alert left them out.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Amount") {
                TextField("Amount", text: $amountText)
                    .keyboardType(.decimalPad)
                confidenceRow("Amount", draft.amountConfidence, edited: (MoneyFormat.parse(amountText) ?? 0) != original.amount)
                Picker("Type", selection: $draft.direction) {
                    ForEach(TransactionDirection.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                confidenceRow("Type", draft.directionConfidence, edited: draft.direction != original.direction)
            }
            Section("When") {
                DatePicker("Date and time", selection: $draft.occurredAt)
                confidenceRow("Date", draft.dateConfidence, edited: !Calendar.current.isDate(draft.occurredAt, inSameDayAs: original.occurredAt))
                confidenceRow("Time", draft.timeConfidence, edited: Calendar.current.dateComponents([.hour, .minute], from: draft.occurredAt)
                    != Calendar.current.dateComponents([.hour, .minute], from: original.occurredAt))
                if draft.timeConfidence == .assumed {
                    Text("No time was found in the alert, so the current time or noon was used.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Details") {
                TextField("Merchant", text: $draft.merchant)
                    .onChange(of: draft.merchant) { _, _ in
                        refreshCategory()
                    }
                confidenceRow("Merchant", draft.merchantConfidence, edited: draft.merchant != original.merchant)
                TextField("Account or payment method", text: $draft.paymentMethod)
                confidenceRow("Payment", draft.paymentConfidence, edited: draft.paymentMethod != original.paymentMethod)
                Picker("Category", selection: categoryBinding) {
                    ForEach(draft.direction.categories) { item in
                        Label(item.rawValue, systemImage: item.symbolName).tag(item)
                    }
                }
                TextField("Notes", text: $draft.notes, axis: .vertical)
            }
            if !draft.rawText.isEmpty {
                Section("Original alert") {
                    Text(draft.rawText)
                        .font(.callout)
                        .textSelection(.enabled)
                }
            }
            Section {
                Button {
                    save()
                } label: {
                    Label("Save transaction", systemImage: "checkmark.circle.fill")
                }
                .disabled(!canSave)
            } footer: {
                Text("Source: \(source.title). Saved only on this iPhone.")
            }
        }
        .navigationTitle("Review")
        .storageErrorAlert()
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: draft.direction) { _, _ in
            draft.category = draft.direction.normalizedCategory(draft.category)
            refreshCategory()
        }
        .alert("Possible duplicate", isPresented: $showDuplicateWarning) {
            Button("Save anyway") {
                if let entry = pendingDuplicate {
                    commit(entry)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingDuplicate = nil
            }
        } message: {
            Text("A matching transaction is already recorded. If this is the same message or email alert, cancel to avoid entering it twice.")
        }
    }

    private var categoryBinding: Binding<SpendCategory> {
        Binding(
            get: { draft.category },
            set: { newValue in
                draft.category = newValue
                categoryEdited = true
            }
        )
    }

    private var canSave: Bool {
        guard let amount = MoneyFormat.parse(amountText), amount > 0 else { return false }
        return !draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func refreshCategory() {
        guard !categoryEdited else { return }
        let suggested = draft.direction.normalizedCategory(CategoryEngine.suggest(
            merchant: draft.merchant,
            text: draft.rawText,
            direction: draft.direction,
            rules: KharchaStore.ruleMap(rules)
        ))
        if suggested != draft.category {
            draft.category = suggested
        }
    }

    private func confidenceRow(_ label: String, _ value: DetectionConfidence, edited: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Label(edited ? "Edited" : value.title, systemImage: edited ? "pencil.circle.fill" : symbol(for: value))
                .font(.caption.weight(.medium))
                .foregroundStyle(edited ? Color.accentColor : color(for: value))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((edited ? Color.accentColor : color(for: value)).opacity(0.12), in: Capsule())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(edited ? "Edited" : value.title)")
    }

    private func symbol(for value: DetectionConfidence) -> String {
        switch value {
        case .detected: "checkmark.circle.fill"
        case .assumed: "questionmark.circle.fill"
        case .missing: "exclamationmark.circle.fill"
        }
    }

    private func color(for value: DetectionConfidence) -> Color {
        switch value {
        case .detected: .green
        case .assumed: .orange
        case .missing: .red
        }
    }

    private func save() {
        guard let amount = MoneyFormat.parse(amountText), amount > 0 else { return }
        let entry = LedgerEntry(
            amount: amount,
            occurredAt: draft.occurredAt,
            merchant: draft.merchant.trimmingCharacters(in: .whitespacesAndNewlines),
            paymentMethod: draft.paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: draft.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            category: draft.category,
            direction: draft.direction,
            source: source,
            rawAlertText: draft.rawText
        )
        if DuplicateDetector.duplicate(of: entry, in: transactions.map(\.ledgerEntry)) != nil {
            pendingDuplicate = entry
            showDuplicateWarning = true
            return
        }
        commit(entry)
    }

    private func commit(_ entry: LedgerEntry) {
        context.insert(Transaction(entry: entry))
        guard PersistenceController.shared.perform(context, changes: {
            if categoryEdited {
                try MerchantMemory.remember(
                    merchant: entry.merchant,
                    category: entry.category,
                    direction: entry.direction,
                    in: context
                )
            }
        }) else { return }
        pendingDuplicate = nil
        onSaved()
        dismiss()
    }
}
