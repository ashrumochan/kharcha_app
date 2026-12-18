import KharchaCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query private var settings: [AppSettings]
    @State private var tab: AppTab = .dashboard
    @State private var router = ImportRouter()

    var body: some View {
        Group {
            if settings.first?.hasCompletedOnboarding == true {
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
            } else {
                OnboardingView(onFinish: finishOnboarding)
            }
        }
        .tint(KharchaColor.accent)
        .environment(router)
        .onAppear {
            KharchaStore.prepare(context: context)
            if router.openAdd {
                tab = .add
            }
        }
        .onOpenURL(perform: openImport)
        .onChange(of: router.openAdd) { _, shouldOpen in
            if shouldOpen, settings.first?.hasCompletedOnboarding == true {
                tab = .add
            }
        }
    }

    private func finishOnboarding() {
        if let existing = settings.first {
            existing.hasCompletedOnboarding = true
        } else {
            context.insert(AppSettings(hasCompletedOnboarding: true))
        }
        try? context.save()
        if router.pendingAlert != nil {
            router.openAdd = true
            tab = .add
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
        router.pendingAlert = text
        router.openAdd = true
        if settings.first?.hasCompletedOnboarding == true {
            tab = .add
        }
    }
}
