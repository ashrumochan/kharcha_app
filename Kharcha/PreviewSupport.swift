import KharchaCore
import SwiftData
import SwiftUI

@MainActor
enum PreviewSupport {
    static let container: ModelContainer = {
        let container = try! KharchaStore.makeContainer(inMemory: true)
        let context = container.mainContext
        KharchaStore.prepare(context: context)
        let settings = (try? context.fetch(FetchDescriptor<AppSettings>())) ?? []
        settings.first?.hasCompletedOnboarding = true
        try? context.save()
        return container
    }()

    static let router = ImportRouter()
}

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
