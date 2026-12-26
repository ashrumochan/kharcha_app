import KharchaCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var settings: [AppSettings]
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @Query private var rules: [MerchantRule]
    @State private var tab: AppTab = .dashboard
    @State private var router = ImportRouter()
    @State private var lock = AppLockController()
    @State private var didPrepare = false
    @State private var startupNotice: String?
    @State private var bulkImport: BulkImportRequest?
    @State private var bulkNotice: String?
    @State private var storage = PersistenceController.shared
    let startupMessage: String?

    private struct BulkImportRequest: Identifiable {
        let id = UUID()
        var texts: [String]
    }

    var body: some View {
        Group {
            if settings.first?.hasCompletedOnboarding == true {
                mainTabs
            } else {
                OnboardingView(onFinish: finishOnboarding)
            }
        }
        .tint(KharchaColor.accent)
        .environment(router)
        .environment(lock)
        .overlay {
            if lock.isLocked {
                LockScreenView()
                    .environment(lock)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: lock.isLocked)
        .task {
            guard !didPrepare else { return }
            didPrepare = true
            _ = PersistenceController.shared
            if settings.isEmpty {
                do {
                    try KharchaStore.prepare(context: context, seedSamples: !storage.usedCloudKit)
                } catch {
                    startupNotice = "Could not prepare your data. \(error.localizedDescription)"
                }
            }
            if let startupMessage {
                startupNotice = startupMessage
            }
            consumeSharedImport()
            if router.pendingAlert != nil, settings.first?.hasCompletedOnboarding == true {
                tab = .add
            }
        }
        .onChange(of: scenePhase) { _, phase in
            lock.handleScenePhase(phase)
            if phase == .active {
                consumeSharedImport()
            }
        }
        .onOpenURL(perform: openImport)
        .onChange(of: router.revision) { _, _ in
            if settings.first?.hasCompletedOnboarding == true {
                tab = .add
            }
        }
        .onChange(of: lock.isLocked) { _, locked in
            if !locked {
                consumeSharedImport()
            }
        }
        .alert("Storage notice", isPresented: Binding(
            get: { startupNotice != nil },
            set: { if !$0 { startupNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(startupNotice ?? "")
        }
        .alert("Could not save", isPresented: Binding(
            get: { storage.saveError != nil },
            set: { if !$0 { storage.saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(storage.saveError ?? "")
        }
        .alert("Bulk import complete", isPresented: Binding(
            get: { bulkNotice != nil },
            set: { if !$0 { bulkNotice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(bulkNotice ?? "")
        }
        .sheet(item: $bulkImport) { request in
            BulkImportView(
                texts: request.texts,
                source: .share,
                existing: transactions.map(\.ledgerEntry),
                rules: KharchaStore.ruleMap(rules)
            ) { accepted in
                if accepted.isEmpty {
                    bulkImport = nil
                    return
                }
                for entry in accepted {
                    context.insert(Transaction(entry: entry))
                }
                guard storage.save(context) else { return }
                bulkImport = nil
                bulkNotice = "Logged \(accepted.count) \(accepted.count == 1 ? "transaction" : "transactions") from shared messages."
            }
            .storageErrorAlert()
        }
    }

    private var mainTabs: some View {
        TabView(selection: $tab) {
            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "chart.pie") }
                .tag(AppTab.dashboard)
            TransactionListView()
                .tabItem { Label("Transactions", systemImage: "list.bullet") }
                .tag(AppTab.transactions)
            AddTransactionView()
                .tabItem { Label("Add", systemImage: "plus.circle.fill") }
                .tag(AppTab.add)
            ReportsView()
                .tabItem { Label("Reports", systemImage: "chart.bar") }
                .tag(AppTab.reports)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
    }

    private func finishOnboarding() {
        if let existing = settings.first {
            existing.hasCompletedOnboarding = true
        } else {
            context.insert(AppSettings(hasCompletedOnboarding: true))
        }
        guard storage.save(context) else { return }
        var texts: [String] = []
        while let text = SharedImportStore.consume() {
            texts.append(text)
        }
        handleSharedImportTexts(texts)
    }

    private func consumeSharedImport() {
        guard settings.first?.hasCompletedOnboarding == true, !lock.isLocked else { return }
        var texts: [String] = []
        while let text = SharedImportStore.consume() {
            texts.append(text)
        }
        handleSharedImportTexts(texts)
    }

    private func handleSharedImportTexts(_ texts: [String]) {
        guard !texts.isEmpty else { return }
        let messageCount = texts.reduce(0) { $0 + AlertBatchSplitter.split($1).count }
        if messageCount <= 1, let text = texts.first {
            router.route(text: text, source: .share)
            if settings.first?.hasCompletedOnboarding == true {
                tab = .add
            }
        } else {
            bulkImport = BulkImportRequest(texts: texts)
        }
    }

    private func openImport(_ url: URL) {
        guard url.scheme == "kharcha", url.host == "import" else { return }
        let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first { $0.name == "text" }?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return }
        router.route(text: text, source: .share)
        if settings.first?.hasCompletedOnboarding == true {
            tab = .add
        }
    }
}

private struct LockScreenView: View {
    @Environment(AppLockController.self) private var lock

    var body: some View {
        ZStack {
            KharchaColor.canvas.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(KharchaColor.accent)
                Text("Kharcha is locked")
                    .font(.title2.bold())
                Text("Unlock with \(AppLockController.biometryTitle) to see your transactions.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let message = lock.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Label("Unlock", systemImage: "faceid")
                        .frame(maxWidth: 220)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(lock.isAuthenticating)
            }
            .padding(32)
        }
        .accessibilityElement(children: .contain)
    }
}
