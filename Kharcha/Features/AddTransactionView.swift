import KharchaCore
import SwiftData
import SwiftUI

struct AddTransactionView: View {
    @Environment(\.modelContext) private var context
    @Environment(ImportRouter.self) private var router
    @Query private var rules: [MerchantRule]

    @State private var mode = EntryMode.manual
    @State private var amountText = ""
    @State private var occurredAt = Date()
    @State private var merchant = ""
    @State private var paymentMethod = ""
    @State private var notes = ""
    @State private var category: SpendCategory = .other
    @State private var direction: TransactionDirection = .debit
    @State private var categoryLocked = false
    @State private var alertText = ""
    @State private var draft: TransactionDraft?
    @State private var savedMessage: String?

    private var parser: AlertParser {
        AlertParser(rules: KharchaStore.ruleMap(rules))
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("How to add", selection: $mode) {
                    ForEach(EntryMode.allCases) { entry in
                        Text(entry.title).tag(entry)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if mode == .manual {
                    manualFields
                    Section {
                        Button("Save transaction", action: saveManual)
                            .disabled(!canSaveManual)
                    }
                } else {
                    Section("Alert text") {
                        TextEditor(text: $alertText)
                            .frame(minHeight: 160)
                            .accessibilityLabel("Pasted transaction alert")
                    }
                    Section {
                        Button("Read alert") {
                            draft = parser.parse(alertText)
                        }
                        .disabled(alertText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } footer: {
                        Text("Kharcha shows the detected amount, merchant, date, and payment method before anything is saved.")
                    }
                }
            }
            .navigationTitle("Add")
            .navigationDestination(item: $draft) { item in
                ReviewDraftView(draft: item, source: router.pendingAlert == nil ? .paste : .share) {
                    alertText = ""
                    savedMessage = "Saved"
                }
            }
            .alert("Saved", isPresented: savedBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The transaction is on this iPhone.")
            }
            .onAppear(perform: consumePending)
            .onChange(of: router.pendingAlert) { _, _ in
                consumePending()
            }
            .onChange(of: merchant) { _, newValue in
                guard !categoryLocked else { return }
                category = CategoryEngine.suggest(
                    merchant: newValue,
                    text: notes,
                    direction: direction,
                    rules: KharchaStore.ruleMap(rules)
                )
            }
        }
    }

    private var manualFields: some View {
        Group {
            Section("Amount") {
                TextField("Amount in rupees", text: $amountText)
                    .keyboardType(.decimalPad)
                Picker("Type", selection: $direction) {
                    ForEach(TransactionDirection.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                DatePicker("Date and time", selection: $occurredAt)
            }
            Section("Details") {
                TextField("Merchant", text: $merchant)
                TextField("Account or payment method", text: $paymentMethod)
                TextField("Notes", text: $notes, axis: .vertical)
                Picker("Category", selection: $category) {
                    ForEach(SpendCategory.allCases) { item in
                        Label(item.rawValue, systemImage: item.symbolName).tag(item)
                    }
                }
                .onChange(of: category) { _, _ in
                    categoryLocked = true
                }
            }
        }
    }

    private var canSaveManual: Bool {
        guard let amount = MoneyFormat.parse(amountText), amount > 0 else { return false }
        return !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var savedBinding: Binding<Bool> {
        Binding(
            get: { savedMessage != nil },
            set: { if !$0 { savedMessage = nil } }
        )
    }

    private func saveManual() {
        guard let amount = MoneyFormat.parse(amountText), amount > 0 else { return }
        let cleanedMerchant = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestion = CategoryEngine.keywordSuggestion(
            merchant: cleanedMerchant,
            text: notes,
            direction: direction
        )
        let transaction = Transaction(
            amount: amount,
            occurredAt: occurredAt,
            merchant: cleanedMerchant,
            paymentMethod: paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            direction: direction,
            source: .manual
        )
        context.insert(transaction)
        if category != suggestion {
            MerchantMemory.remember(merchant: cleanedMerchant, category: category, in: context)
        } else {
            try? context.save()
        }
        amountText = ""
        merchant = ""
        paymentMethod = ""
        notes = ""
        category = .other
        direction = .debit
        categoryLocked = false
        occurredAt = Date()
        savedMessage = "Saved"
    }

    private func consumePending() {
        guard let text = router.pendingAlert, !text.isEmpty else { return }
        mode = .paste
        alertText = text
        draft = parser.parse(text)
        router.pendingAlert = nil
    }
}

enum EntryMode: String, CaseIterable, Identifiable {
    case manual
    case paste

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: "Manual"
        case .paste: "Paste alert"
        }
    }
}

extension TransactionDraft: Identifiable {
    public var id: String { rawText + merchant + amount.description }
}
