import KharchaCore
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var settings: [AppSettings]

    var body: some View {
        NavigationStack {
            List {
                Section("Privacy") {
                    Text("Kharcha cannot read SMS, iMessage, or other apps’ notifications. Alerts are added only when you type them, paste them, or open a kharcha://import link. Parsing and categories run on this iPhone.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Section("This iPhone") {
                    LabeledContent("Currency", value: settings.first?.currencyCode ?? "INR")
                    LabeledContent("Storage", value: "On device")
                    Button("Show the introduction again") {
                        settings.first?.hasCompletedOnboarding = false
                        try? context.save()
                    }
                }
                Section {
                    labeledLater("Export CSV")
                    labeledLater("Import a bank CSV")
                    labeledLater("Category budgets")
                    labeledLater("Recurring bills")
                    labeledLater("Face ID lock")
                    labeledLater("iCloud sync")
                    labeledLater("Share Sheet extension")
                } header: {
                    Text("Not in this version")
                } footer: {
                    Text("A Shortcut can still open Kharcha with kharcha://import?text= and the alert. The link only works for text you choose to send.")
                }
            }
            .navigationTitle("Settings")
        }
    }

    private func labeledLater(_ title: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("Not available")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
