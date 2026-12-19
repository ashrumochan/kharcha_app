import SwiftUI

struct OnboardingView: View {
    var onFinish: () -> Void
    @State private var page = 0

    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                pageView(
                    symbol: "lock.shield",
                    title: "Your alerts stay yours",
                    message: "Kharcha never reads your inbox. To log bank alerts automatically, set up a Shortcuts Message automation in Settings → Automatic logging."
                )
                .tag(0)
                pageView(
                    symbol: "square.and.pencil",
                    title: "Four ways to add a spend",
                    message: "Type it yourself, paste an alert to auto-fill the fields, share it from the Share Sheet, or connect a Shortcuts Message automation for automatic logging. Shared and pasted alerts open a review screen first; automation entries are saved directly."
                )
                .tag(1)
                pageView(
                    symbol: "chart.pie",
                    title: "See where money goes",
                    message: "Daily totals, monthly comparisons, category reports, search and filters, per-category budgets with alerts, recurring bill detection, and CSV export or import — all computed on device."
                )
                .tag(2)
                pageView(
                    symbol: "iphone",
                    title: "Local first, private by default",
                    message: "Everything is stored on this iPhone. You can optionally turn on Face ID or passcode lock and private iCloud sync in Settings. Demo sample data is added once so you can explore, and can be removed with one tap."
                )
                .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            Button(page == pageCount - 1 ? "Start tracking" : "Continue") {
                if page < pageCount - 1 {
                    withAnimation { page += 1 }
                } else {
                    onFinish()
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
        .background(KharchaColor.canvas)
    }

    private func pageView(symbol: String, title: String, message: String) -> some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: symbol)
                .font(.system(size: 44))
                .foregroundStyle(KharchaColor.accent)
                .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.bold())
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(28)
        }
    }
}
