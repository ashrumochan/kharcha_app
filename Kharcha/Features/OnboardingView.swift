import SwiftUI

struct OnboardingView: View {
    var onFinish: () -> Void
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                pageView(
                    symbol: "lock.shield",
                    title: "Your alerts stay yours",
                    message: "iOS does not let Kharcha read SMS, iMessage, or notifications from other apps. Nothing is scanned in the background, and transaction text is not sent to a server."
                )
                .tag(0)
                pageView(
                    symbol: "square.and.pencil",
                    title: "Three ways to add a debit",
                    message: "Enter a transaction yourself, paste a bank or UPI alert and confirm the detected fields, or open a kharcha://import link from a Shortcut with the alert text."
                )
                .tag(1)
                pageView(
                    symbol: "iphone",
                    title: "Stored on this iPhone",
                    message: "Spending stays in a local database. iCloud sync, Face ID lock, budgets, and file import are not part of this version."
                )
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))

            Button(page == 2 ? "Start tracking" : "Continue") {
                if page < 2 {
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
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(28)
    }
}
