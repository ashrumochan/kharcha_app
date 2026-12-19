import KharchaCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var settings: [AppSettings]
    @State private var tab: AppTab = .dashboard
    @State private var router = ImportRouter()
    @State private var lock = AppLockController()
    @State private var didPrepare = false
    @State private var startupNotice: String?
    @State private var storage = PersistenceController.shared
    let startupMessage: String?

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
        while let text = SharedImportStore.consume() {
            router.route(text: text, source: .share)
        }
        if router.pendingAlert != nil {
            tab = .add
        }
    }

    private func consumeSharedImport() {
        guard settings.first?.hasCompletedOnboarding == true else { return }
        while let text = SharedImportStore.consume() {
            router.route(text: text, source: .share)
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
