import KharchaCore
import SwiftData
import SwiftUI

@MainActor
enum PreviewSupport {
    static let container: ModelContainer = {
        let container = try! KharchaStore.makeContainer(inMemory: true)
        let context = container.mainContext
        try? KharchaStore.prepare(context: context)
        let settings = (try? context.fetch(FetchDescriptor<AppSettings>())) ?? []
        settings.first?.hasCompletedOnboarding = true
        try? context.save()
        return container
    }()

    static let router = ImportRouter()
}

#if DEBUG
struct ReviewScreen: View {
    @State private var lock = AppLockController()
    @State private var router = ImportRouter()
    @State private var showQuickAdd = ProcessInfo.processInfo.arguments.last == "quick"
    @State private var tab: AppTab = {
        switch ProcessInfo.processInfo.arguments.last {
        case "transactions": return .transactions
        case "add": return .add
        case "reports": return .reports
        case "settings": return .settings
        default: return .dashboard
        }
    }()

    var body: some View {
        TabView(selection: $tab) {
            DashboardView().tabItem { Label("Dashboard", systemImage: "chart.pie") }.tag(AppTab.dashboard)
            TransactionListView().tabItem { Label("Transactions", systemImage: "list.bullet") }.tag(AppTab.transactions)
            AddTransactionView().tabItem { Label("Add", systemImage: "plus.circle.fill") }.tag(AppTab.add)
            ReportsView().tabItem { Label("Reports", systemImage: "chart.bar") }.tag(AppTab.reports)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(AppTab.settings)
        }
        .environment(router)
        .environment(lock)
        .tint(KharchaColor.accent)
        .sheet(isPresented: $showQuickAdd) {
            AddTransactionView(quickEntry: true)
                .environment(router)
                .modelContainer(PreviewSupport.container)
        }
    }
}
#endif

#Preview("Dashboard") {
    NavigationStack { DashboardView() }
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.router)
}

#Preview("Transactions") {
    TransactionListView()
        .modelContainer(PreviewSupport.container)
        .environment(PreviewSupport.router)
}

#Preview("Onboarding") {
    OnboardingView(onFinish: {})
}
