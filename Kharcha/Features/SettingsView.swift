import KharchaCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppLockController.self) private var lock
    @Query private var settings: [AppSettings]
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @Query private var rules: [MerchantRule]
    @Query private var budgets: [CategoryBudget]

    @AppStorage(PreferenceKey.iCloudSync) private var iCloudSync = false
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var importResult: CSVImportResult?
    @State private var notice: SettingsNotice?
    @State private var lockEnabled = false
    @State private var didLoadLock = false
    @State private var exportDocument: CSVExportDocument?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Kharcha cannot read SMS, iMessage, email, or other apps’ notifications by itself. iOS does not allow it. Alerts are added when you type them, paste them, share them to Kharcha from the Share Sheet, open a Shortcut link, or let a Shortcuts Message automation pass matching message text to Kharcha. Parsing, categorising and storage happen on this iPhone.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Label("Privacy", systemImage: "lock.shield")
                }

                Section("Add transactions") {
                    NavigationLink {
                        AutomationGuideView()
                    } label: {
                        Label("Automatic logging with Shortcuts", systemImage: "bolt.badge.automatic")
                    }
                    LabeledContent("Manual entry & review", value: "Available")
                    LabeledContent("Share Sheet", value: "Available")
                    LabeledContent("Shortcuts link", value: "kharcha://import")
                    Text("Set up a Shortcuts Message automation once and matching bank alerts are recorded automatically. Email alerts can be shared to Kharcha from Mail.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Insights") {
                    NavigationLink {
                        BudgetsView(month: Date())
                    } label: {
                        LabeledContent("Budgets", value: budgets.isEmpty ? "None" : "\(budgets.count)")
                    }
                    NavigationLink {
                        RecurringView()
                    } label: {
                        Label("Recurring bills", systemImage: "repeat")
                    }
                    NavigationLink {
                        CategoryReportList(month: Date())
                    } label: {
                        Label("Category reports", systemImage: "chart.pie")
                    }
                }

                Section {
                    Button {
                        prepareExport()
                    } label: {
                        Label("Export transactions as CSV", systemImage: "square.and.arrow.up")
                    }
                    .disabled(transactions.isEmpty)
                    Button {
                        showImporter = true
                    } label: {
                        Label("Import a bank CSV", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Files")
                } footer: {
                    Text("Export creates a spreadsheet-compatible CSV of all transactions. Import accepts Kharcha exports and many Indian bank statement CSVs (Date, Description/Narration, Amount or Debit/Credit columns). You preview rows before anything is added.")
                }

                Section("Security") {
                    Toggle(isOn: lockBinding) {
                        Label("Lock with \(AppLockController.biometryTitle)", systemImage: "faceid")
                    }
                    .disabled(lock.isAuthenticating)
                    if !AppLockController.canUseDeviceAuthentication {
                        Text("Set a passcode or \(AppLockController.biometryTitle) in iOS Settings first.")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    Toggle(isOn: iCloudBinding) {
                        Label("Sync with iCloud", systemImage: "icloud")
                    }
                    Text(iCloudSync
                         ? "Sync is on. Changes take effect the next time Kharcha launches."
                         : "Off by default. When on, your transactions, budgets and merchant rules sync through your private iCloud database using CloudKit. Sample data is not added to a synced store.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Optional sync")
                }

                Section("Data on this iPhone") {
                    LabeledContent("Transactions", value: "\(transactions.count)")
                    LabeledContent("Currency", value: settings.first?.currencyCode ?? "INR")
                    LabeledContent("Storage", value: iCloudSync ? "iCloud (applies next launch)" : "On device")
                    Button(role: .destructive) {
                        removeSampleData()
                    } label: {
                        Label("Remove sample transactions", systemImage: "trash")
                    }
                    .disabled(!transactions.contains { $0.source == .sample })
                    Button {
                        MerchantMemory.clearRules(in: context)
                        notice = SettingsNotice(title: "Learned categories cleared", message: "Merchant category corrections were removed. The built-in rules still apply.")
                    } label: {
                        Label("Reset learned categories (\(rules.count))", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(rules.isEmpty)
                }

                Section("About") {
                    LabeledContent("Version", value: "1.0")
                    Button("Show the introduction again") {
                        settings.first?.hasCompletedOnboarding = false
                        try? context.save()
                    }
                    Text("Kharcha is a local-first expense tracker designed for India. It does not connect to your bank and never asks for banking credentials.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                if !didLoadLock {
                    didLoadLock = true
                    lockEnabled = lock.isEnabled
                }
            }
            .fileExporter(
                isPresented: $showExporter,
                document: exportDocument,
                contentType: .commaSeparatedText,
                defaultFilename: "kharcha-transactions"
            ) { result in
                switch result {
                case .success:
                    notice = SettingsNotice(title: "Exported", message: "Your CSV file was saved to the location you chose.")
                case .failure:
                    notice = SettingsNotice(title: "Export cancelled", message: "No file was saved.")
                }
                exportDocument = nil
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.commaSeparatedText, .plainText, .text, .tabSeparatedText],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
            .sheet(item: $importResult) { result in
                CSVImportPreviewView(result: result) { accepted in
                    importEntries(accepted)
                    importResult = nil
                }
            }
            .alert(item: $notice) { item in
                Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
            }
        }
    }

    private var lockBinding: Binding<Bool> {
        Binding(
            get: { lockEnabled },
            set: { newValue in
                guard newValue != lockEnabled else { return }
                Task {
                    let success = newValue ? await lock.enable() : await lock.disable()
                    lockEnabled = lock.isEnabled
                    if !success, let message = lock.message {
                        notice = SettingsNotice(title: "App lock unchanged", message: message)
                    }
                }
            }
        )
    }

    private var iCloudBinding: Binding<Bool> {
        Binding(
            get: { iCloudSync },
            set: { newValue in
                iCloudSync = newValue
                notice = SettingsNotice(
                    title: newValue ? "iCloud sync turned on" : "iCloud sync turned off",
                    message: "Quit and reopen Kharcha for this change to take effect."
                )
            }
        )
    }

    private func prepareExport() {
        let data = CSVExporter.data(entries: transactions.map(\.ledgerEntry))
        guard !data.isEmpty else { return }
        exportDocument = CSVExportDocument(data: data)
        showExporter = true
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            notice = SettingsNotice(title: "Import cancelled", message: "No file was opened.")
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let parsed = CSVImporter.parse(
                    data: data,
                    rules: KharchaStore.ruleMap(rules)
                )
                let deduped = DuplicateDetector.removingDuplicates(
                    from: parsed.entries,
                    existing: transactions.map(\.ledgerEntry)
                )
                var warnings = parsed.warnings
                if deduped.skipped > 0 {
                    warnings.append("\(deduped.skipped) duplicate row\(deduped.skipped == 1 ? " was" : "s were") skipped because the same transaction is already recorded.")
                }
                importResult = CSVImportResult(
                    entries: deduped.accepted,
                    totalRows: parsed.totalRows,
                    skippedRows: parsed.skippedRows + deduped.skipped,
                    warnings: warnings
                )
            } catch {
                notice = SettingsNotice(title: "Could not read file", message: "The selected file could not be opened.")
            }
        }
    }

    private func importEntries(_ entries: [LedgerEntry]) {
        guard !entries.isEmpty else { return }
        // The preview already removed duplicates; this is a final guard against
        // rows that match something saved in the meantime.
        let deduped = DuplicateDetector.removingDuplicates(
            from: entries,
            existing: transactions.map(\.ledgerEntry)
        )
        guard !deduped.accepted.isEmpty else {
            notice = SettingsNotice(
                title: "Nothing new to import",
                message: "Every row matches a transaction that is already recorded."
            )
            return
        }
        let now = Date()
        for entry in deduped.accepted {
            context.insert(Transaction(entry: entry, createdAt: now))
        }
        try? context.save()
        var message = "\(deduped.accepted.count) transaction\(deduped.accepted.count == 1 ? "" : "s") added from the CSV file."
        if deduped.skipped > 0 {
            message += " \(deduped.skipped) duplicate\(deduped.skipped == 1 ? " was" : "s were") skipped."
        }
        message += " You can edit them from Transactions."
        notice = SettingsNotice(title: "Imported", message: message)
    }

    private func removeSampleData() {
        let samples = transactions.filter { $0.source == .sample }
        for transaction in samples {
            context.delete(transaction)
        }
        try? context.save()
        notice = SettingsNotice(title: "Sample data removed", message: "\(samples.count) sample transaction\(samples.count == 1 ? "" : "s") deleted. Your own entries were kept.")
    }
}

struct SettingsNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct CSVExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct CSVImportPreviewView: View {
    let result: CSVImportResult
    var onDecision: ([LedgerEntry]) -> Void

    private var previewEntries: [LedgerEntry] { Array(result.entries.prefix(50)) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Rows found", value: "\(result.entries.count)")
                    if result.skippedRows > 0 {
                        LabeledContent("Rows skipped", value: "\(result.skippedRows)")
                    }
                    ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warning in
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text("Preview")
                } footer: {
                    Text(result.isEmpty
                         ? "Nothing can be imported from this file."
                         : "Review the first rows below. Categories were suggested automatically and can be changed later.")
                }
                if !result.entries.isEmpty {
                    Section("First \(previewEntries.count) rows") {
                        ForEach(Array(previewEntries.enumerated()), id: \.offset) { _, entry in
                            HStack(spacing: 12) {
                                Image(systemName: entry.category.symbolName)
                                    .foregroundStyle(KharchaColor.category(entry.category))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.merchant.isEmpty ? "Unknown" : entry.merchant)
                                        .font(.subheadline)
                                    Text("\(entry.occurredAt.formatted(date: .abbreviated, time: .omitted)) · \(entry.category.rawValue) · \(entry.direction.title)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(MoneyFormat.string(entry.amount))
                                    .font(.subheadline.monospacedDigit())
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .navigationTitle("Import CSV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onDecision([]) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import \(result.entries.count)") { onDecision(result.entries) }
                        .disabled(result.entries.isEmpty)
                }
            }
        }
    }
}
