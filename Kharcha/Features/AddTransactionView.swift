import KharchaCore
import SwiftData
import SwiftUI

struct AddTransactionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ImportRouter.self) private var router
    @Query private var rules: [MerchantRule]
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]

    @State private var mode: EntryMode = .manual
    @State private var amountText = ""
    @State private var occurredAt = Date()
    @State private var merchant = ""
    @State private var paymentMethod = ""
    @State private var notes = ""
    @State private var category: SpendCategory = .other
    @State private var direction: TransactionDirection = .debit
    @State private var categoryEdited = false
    @State private var alertText = ""
    @State private var draft: TransactionDraft?
    @State private var pendingSource: TransactionSource = .paste
    @State private var savedMessage: String?
    @State private var pendingManual: LedgerEntry?
    @State private var showDuplicateWarning = false
    @State private var showExtraDetails = false
    @State private var bulkImport: BulkRequest?
    private enum InputField: Hashable {
        case amount, merchant, payment, notes, alert
    }
    @FocusState private var focusedField: InputField?

    var quickEntry = false
    var onQuickSaved: (() -> Void)? = nil

    private struct BulkRequest: Identifiable {
        let id = UUID()
        var text: String
    }

    private var ruleMap: [String: SpendCategory] {
        KharchaStore.ruleMap(rules)
    }

    private var parser: AlertParser {
        AlertParser(rules: ruleMap)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !quickEntry {
                    Picker("How to add", selection: $mode) {
                        ForEach(EntryMode.allCases) { entry in
                            Text(entry.title).tag(entry)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }

                if mode == .manual {
                    manualFields
                    if !quickEntry {
                        Section {
                            Button {
                                saveManual()
                            } label: {
                                Label(saveTitle, systemImage: "checkmark.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(!canSaveManual)
                        }
                        .listRowBackground(Color.clear)
                    }
                } else if mode == .paste {
                    pasteFields
                } else {
                    bulkFields
                }
            }
            .navigationTitle(quickEntry ? "New transaction" : "Add")
            .navigationBarTitleDisplayMode(quickEntry ? .inline : .large)
            .toolbar {
                if quickEntry {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: saveManual).disabled(!canSaveManual)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    if focusedField == .amount {
                        Button("Next") {
                            focusedField = .merchant
                        }
                    } else if focusedField != nil {
                        Button("Done") { focusedField = nil }
                    }
                }
            }
            .storageErrorAlert()
            .navigationDestination(isPresented: draftPresented) {
                if let item = draft {
                    ReviewDraftView(draft: item, source: pendingSource) {
                        alertText = ""
                        savedMessage = "Saved to your transactions."
                    }
                }
            }
            .alert("Saved", isPresented: savedBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(savedMessage ?? "")
            }
            .sheet(item: $bulkImport) { request in
                BulkImportView(
                    texts: [request.text],
                    source: .paste,
                    existing: transactions.map(\.ledgerEntry),
                    rules: ruleMap
                ) { accepted in
                    if accepted.isEmpty {
                        bulkImport = nil
                        return
                    }
                    for entry in accepted {
                        context.insert(Transaction(entry: entry))
                    }
                    guard PersistenceController.shared.save(context) else { return }
                    bulkImport = nil
                    alertText = ""
                    savedMessage = "Saved \(accepted.count) \(accepted.count == 1 ? "transaction" : "transactions") to your transactions."
                }
                .storageErrorAlert()
            }
            .confirmationDialog(
                "Possible duplicate",
                isPresented: $showDuplicateWarning,
                titleVisibility: .visible
            ) {
                Button("Save anyway") {
                    if let entry = pendingManual {
                        persistManual(entry)
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingManual = nil
                }
            } message: {
                Text("A matching transaction is already recorded. If this is the same alert entered twice, cancel to avoid a duplicate.")
            }
            .onAppear(perform: consumePending)
            .task {
                if quickEntry { focusedField = .amount }
            }
            .onChange(of: router.revision) { _, _ in
                consumePending()
            }
            .onChange(of: draft != nil) { _, presented in
                if !presented { consumePending() }
            }
            .onChange(of: merchant) { _, _ in
                suggestCategoryIfNeeded()
            }
            .onChange(of: notes) { _, _ in
                suggestCategoryIfNeeded()
            }
            .onChange(of: direction) { _, _ in
                category = direction.normalizedCategory(category)
                suggestCategoryIfNeeded()
            }
        }
    }

    private var manualFields: some View {
        Group {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Amount in rupees")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("₹")
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .accessibilityHidden(true)
                        TextField("Amount in rupees", text: $amountText,
                                  prompt: Text("0").foregroundStyle(.white.opacity(0.55)))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                            .keyboardType(.decimalPad)
                            .foregroundStyle(.white)
                            .tint(.white)
                            .focused($focusedField, equals: .amount)
                            .accessibilityLabel("Amount in rupees")
                    }
                    .foregroundStyle(.white)
                }
                .padding(.vertical, 10)
                .listRowBackground(KharchaColor.heroGradient)
            }
            Section {
                TextField("Merchant or description", text: $merchant)
                    .focused($focusedField, equals: .merchant)
                    .submitLabel(.done)
                    .onSubmit { focusedField = nil }
            }
            Section {
                Picker("Type", selection: $direction) {
                    ForEach(TransactionDirection.allCases) { item in
                        Text(item == .debit ? "Expense" : item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                DatePicker("Date and time", selection: $occurredAt)
            }
            Section("Details") {
                Picker("Category", selection: manualCategoryBinding) {
                    ForEach(direction.categories) { item in
                        Label(item.rawValue, systemImage: item.symbolName).tag(item)
                    }
                }
            }
            Section {
                DisclosureGroup("Payment method and notes", isExpanded: $showExtraDetails) {
                    TextField("Account or payment method", text: $paymentMethod)
                        .focused($focusedField, equals: .payment)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .focused($focusedField, equals: .notes)
                }
            }
        }
    }

    private var saveTitle: String {
        switch direction {
        case .debit: "Save expense"
        case .credit: "Save income"
        case .refund: "Save refund"
        }
    }

    private var pasteFields: some View {
        Group {
            Section {
                TextEditor(text: $alertText)
                    .focused($focusedField, equals: .alert)
                    .frame(minHeight: 150)
                    .accessibilityLabel("Pasted transaction alert")
                    .overlay(alignment: .topLeading) {
                        if alertText.isEmpty {
                            Text("Paste a bank, UPI, card or wallet alert here…")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
            } header: {
                Text("Alert text")
            } footer: {
                Text("Kharcha shows the detected amount, merchant, date and payment method so you can review and correct them before saving. Text is parsed on this iPhone.")
            }
            Section("Try a sample alert") {
                ForEach(SampleAlerts.all, id: \.self) { sample in
                    Button {
                        alertText = sample
                    } label: {
                        Text(sample)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            Section {
                Button {
                    guard !alertText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    pendingSource = .paste
                    draft = parser.parse(alertText)
                } label: {
                    Label("Read alert", systemImage: "text.viewfinder")
                }
                .disabled(alertText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var bulkFields: some View {
        Group {
            Section {
                TextEditor(text: $alertText)
                    .focused($focusedField, equals: .alert)
                    .frame(minHeight: 180)
                    .accessibilityLabel("Pasted transaction alerts")
                    .overlay(alignment: .topLeading) {
                        if alertText.isEmpty {
                            Text("Paste several bank, UPI, card or wallet alerts here…")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
            } header: {
                Text("Multiple alerts")
            } footer: {
                Text("Paste missed alerts here, with each message on its own line or separated by a blank line. Kharcha splits them and checks which ones are completed transactions. Nothing is saved until you review the list. Text is parsed on this iPhone.")
            }
            Section {
                Button {
                    let trimmed = alertText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    bulkImport = BulkRequest(text: trimmed)
                } label: {
                    Label("Review bulk alerts", systemImage: "text.viewfinder")
                }
                .disabled(alertText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var manualCategoryBinding: Binding<SpendCategory> {
        Binding(
            get: { category },
            set: { newValue in
                category = newValue
                categoryEdited = true
            }
        )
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

    private var draftPresented: Binding<Bool> {
        Binding(
            get: { draft != nil },
            set: { if !$0 { draft = nil } }
        )
    }

    private func suggestCategoryIfNeeded() {
        guard !categoryEdited else { return }
        let suggested = direction.normalizedCategory(CategoryEngine.suggest(
            merchant: merchant,
            text: notes,
            direction: direction,
            rules: ruleMap
        ))
        if suggested != category {
            category = suggested
        }
    }

    private func saveManual() {
        guard let amount = MoneyFormat.parse(amountText), amount > 0 else { return }
        let entry = LedgerEntry(
            amount: amount,
            occurredAt: occurredAt,
            merchant: merchant.trimmingCharacters(in: .whitespacesAndNewlines),
            paymentMethod: paymentMethod.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            direction: direction,
            source: .manual
        )
        if DuplicateDetector.duplicate(of: entry, in: transactions.map(\.ledgerEntry)) != nil {
            pendingManual = entry
            showDuplicateWarning = true
            return
        }
        persistManual(entry)
    }

    private func persistManual(_ entry: LedgerEntry) {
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
        pendingManual = nil
        amountText = ""
        merchant = ""
        paymentMethod = ""
        notes = ""
        category = .other
        categoryEdited = false
        direction = .debit
        occurredAt = Date()
        if quickEntry {
            onQuickSaved?()
            dismiss()
        } else {
            savedMessage = "Saved to your transactions."
        }
    }

    private func consumePending() {
        guard !quickEntry, draft == nil, let text = router.pendingAlert, !text.isEmpty else { return }
        mode = .paste
        pendingSource = router.pendingSource
        alertText = text
        let parsed = parser.parse(text)
        router.pop()
        draft = parsed
    }
}

enum EntryMode: String, CaseIterable, Identifiable {
    case manual
    case paste
    case bulk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: "Manual"
        case .paste: "Paste alert"
        case .bulk: "Bulk"
        }
    }
}

enum SampleAlerts {
    static let all: [String] = [
        "Rs. 450 debited from A/c XX1234 on 18-12-26 to VPA swiggy@okhdfcbank. UPI Ref 123456789.",
        "Your HDFC Bank Credit Card XX4421 has been used for Rs. 1,499.00 at AMAZON on 17-Dec-2026. Available limit Rs. 48,501.",
        "UPI payment of ₹250 to Zomato is successful from your Paytm Wallet on 18/12/2026 at 2:35 PM.",
        "Refund of Rs. 199 credited to your account XX1234 from AMAZON on 18-12-26."
    ]
}
