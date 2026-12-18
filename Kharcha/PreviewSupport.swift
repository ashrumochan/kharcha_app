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
}

#Preview("Dashboard") {
    DashboardView()
        .modelContainer(PreviewSupport.container)
}

#Preview("Onboarding") {
    OnboardingView(onFinish: {})
}
