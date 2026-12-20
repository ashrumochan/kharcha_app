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
    @State private var confirmRemoveSamples = false
    @State private var importing = false
    @State private var possibleDuplicates: Set<Int> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Kharcha cannot read your inbox. Paste or share alerts, or use a Shortcuts Message automation to log them.")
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
                    LabeledContent("Shortcuts link", value: "kharcha://import")
                    Text("You can also share email alerts from Mail or paste them in Add.")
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

                if AppCapabilities.iCloudSync {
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
                }

                Section("Data on this iPhone") {
                    LabeledContent("Transactions", value: "\(transactions.count)")
                    LabeledContent("Currency", value: settings.first?.currencyCode ?? "INR")
                    LabeledContent("Storage", value: AppCapabilities.iCloudSync && iCloudSync ? "iCloud (applies next launch)" : "On device")
                    Button(role: .destructive) {
                        confirmRemoveSamples = true
                    } label: {
                        Label("Remove sample transactions", systemImage: "trash")
                    }
                    .disabled(!transactions.contains { $0.source == .sample })
                    Button {
                        if PersistenceController.shared.perform(context, changes: { try MerchantMemory.clearRules(in: context) }) {
                            notice = SettingsNotice(title: "Learned categories cleared", message: "Merchant category corrections were removed.")
                        }
                    } label: {
                        Label("Reset learned categories (\(rules.count))", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(rules.isEmpty)
                }

                Section("About") {
                    LabeledContent("Version", value: "1.0")
                    Button("Show the introduction again") {
                        settings.first?.hasCompletedOnboarding = false
                        PersistenceController.shared.save(context)
                    }
                    Text("Kharcha is a local-first expense tracker designed for India. It does not connect to your bank and never asks for banking credentials.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .storageErrorAlert()
            .confirmationDialog("Remove sample transactions?", isPresented: $confirmRemoveSamples, titleVisibility: .visible) {
                Button("Remove samples", role: .destructive, action: removeSampleData)
                Button("Cancel", role: .cancel) {}
            }
            .overlay {
                if importing { ProgressView("Reading CSV…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) }
            }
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
                case .failure(let error):
                    if !Self.isCancelled(error) {
                        notice = SettingsNotice(title: "Export did not complete", message: error.localizedDescription)
                    }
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
                CSVImportPreviewView(result: result, possibleDuplicates: possibleDuplicates) { accepted in
                    if accepted.isEmpty || importEntries(accepted) {
                        importResult = nil
                    }
                }
                .id(result.id)
                .storageErrorAlert()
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
        case .failure(let error):
            if !Self.isCancelled(error) {
                notice = SettingsNotice(title: "Could not open file", message: error.localizedDescription)
            }
        case .success(let urls):
            guard let url = urls.first else { return }
            guard !importing else { return }
            importing = true
            let ruleSnapshot = KharchaStore.ruleMap(rules)
            let existing = transactions.map(\.ledgerEntry)
            Task {
                let result = await Task.detached(priority: .userInitiated) {
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        let parsed = CSVImporter.parse(data: data, rules: ruleSnapshot)
                        let deduped = DuplicateDetector.removingDuplicates(
                            from: parsed.entries, existing: existing, confirmedOnly: true
                        )
                        let possible = DuplicateDetector.possibleDuplicateIndices(in: deduped.accepted, existing: existing)
                        var warnings = parsed.warnings
                        if deduped.skipped > 0 {
                            warnings.append("\(deduped.skipped) identical alerts were skipped.")
                        }
                        if !possible.isEmpty {
                            warnings.append("Possible duplicates are unchecked below — tick any that are separate real charges.")
                        }
                        let result = CSVImportResult(entries: deduped.accepted, totalRows: parsed.totalRows,
                                                     skippedRows: parsed.skippedRows + deduped.skipped, warnings: warnings)
                        return Result<(CSVImportResult, Set<Int>), Error>.success((result, possible))
                    } catch {
                        return Result<(CSVImportResult, Set<Int>), Error>.failure(error)
                    }
                }.value
                importing = false
                switch result {
                case .success(let (parsed, possible)):
                    possibleDuplicates = possible
                    importResult = parsed
                case .failure(let error):
                    notice = SettingsNotice(title: "Could not read file", message: error.localizedDescription)
                }
            }
        }
    }

    private static func isCancelled(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError
            || error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
    }

    private func importEntries(_ entries: [LedgerEntry]) -> Bool {
        guard !entries.isEmpty else { return true }
        // The preview already removed duplicates; this is a final guard against
        // rows that match something saved in the meantime.
        let deduped = DuplicateDetector.removingDuplicates(
            from: entries,
            existing: transactions.map(\.ledgerEntry), confirmedOnly: true
        )
        guard !deduped.accepted.isEmpty else {
            notice = SettingsNotice(
                title: "Nothing new to import",
                message: "Every row matches a transaction that is already recorded."
            )
            return true
        }
        let now = Date()
        for entry in deduped.accepted {
            context.insert(Transaction(entry: entry, createdAt: now))
        }
        guard PersistenceController.shared.save(context) else { return false }
        var message = "\(deduped.accepted.count) transaction\(deduped.accepted.count == 1 ? "" : "s") added from the CSV file."
        if deduped.skipped > 0 {
            message += " \(deduped.skipped) duplicate\(deduped.skipped == 1 ? " was" : "s were") skipped."
        }
        message += " You can edit them from Transactions."
        notice = SettingsNotice(title: "Imported", message: message)
        return true
    }

    private func removeSampleData() {
        let samples = transactions.filter { $0.source == .sample }
        for transaction in samples {
            context.delete(transaction)
        }
        guard PersistenceController.shared.save(context) else { return }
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
    let possibleDuplicates: Set<Int>
    var onDecision: ([LedgerEntry]) -> Void
    @State private var excluded: Set<Int>

    init(result: CSVImportResult, possibleDuplicates: Set<Int>, onDecision: @escaping ([LedgerEntry]) -> Void) {
        self.result = result
        self.possibleDuplicates = possibleDuplicates
        self.onDecision = onDecision
        // Possible duplicates start unchecked so re-importing a statement does
        // not silently add them again. Tick any row that is a separate charge.
        _excluded = State(initialValue: possibleDuplicates)
    }

    private var selected: [LedgerEntry] {
        result.entries.enumerated().filter { !excluded.contains($0.offset) }.map(\.element)
    }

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
                         : "Rows marked “Possible duplicate” are unchecked — tick them if they are separate real charges.")
                }
                if !result.entries.isEmpty {
                    Section("Transactions") {
                        ForEach(result.entries.indices, id: \.self) { index in
                            let entry = result.entries[index]
                            Toggle(isOn: Binding(
                                get: { !excluded.contains(index) },
                                set: { if $0 { excluded.remove(index) } else { excluded.insert(index) } }
                            )) {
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
                            if possibleDuplicates.contains(index) {
                                Text("Possible duplicate").font(.caption).foregroundStyle(.orange)
                            }
                            }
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
                    Button("Import \(selected.count)") { onDecision(selected) }
                        .disabled(selected.isEmpty)
                }
            }
        }
    }
}
