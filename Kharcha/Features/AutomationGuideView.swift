import SwiftUI

/// Explains the only supported way to get automatic transaction logging on
/// iPhone: a user-controlled Shortcuts Message automation that hands matching
/// message text to Kharcha's "Log transaction alert" action.
struct AutomationGuideView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                Label("iPhone apps cannot open the Messages inbox or read SMS/iMessage directly. Apple provides no permission for that.", systemImage: "info.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Label("Shortcuts can watch for incoming messages matching words you choose and pass only those messages to Kharcha. This is the supported automatic route on iPhone.", systemImage: "checkmark.shield")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } header: {
                Text("How it works")
            }

            Section("One-time setup") {
                step(
                    1,
                    "Open the Shortcuts app and create a new shortcut (or a new automation on iOS 27).",
                    symbol: "square.stack.3d.up"
                )
                step(
                    2,
                    "Add the Kharcha action “Log transaction alert”.",
                    symbol: "plus.circle.fill"
                )
                step(
                    3,
                    "Set its “Alert text” field to the incoming message from the trigger (usually shown as Shortcut Input or Message).",
                    symbol: "text.cursor"
                )
                step(
                    4,
                    "Create a Message automation: choose “Message Contains” and enter a bank word such as “debited”. Add separate automations for other words your bank uses, for example “spent”, “credited”, “Rs”, “INR” or “₹”.",
                    symbol: "message"
                )
                step(
                    5,
                    "Turn on “Run Immediately” (on iOS 27 also enable “Allow Running When Locked”) so no confirmation tap is needed. Keep “Ask Before Running” off.",
                    symbol: "bolt"
                )
            }

            Section("Catching up on missed messages") {
                Label("In Messages, touch and hold a message, choose More, select several messages, then use Share or Forward to send them to Kharcha.", systemImage: "square.stack.3d.up")
                Label("If your iOS version only copies the selected messages, paste the combined text into Add → Bulk. Put each message on its own line or separate them with a blank line.", systemImage: "doc.on.clipboard")
                Label("Bulk import splits the messages, skips OTPs, promotions and duplicates, and lets you review and log all eligible transactions together.", systemImage: "checklist")
            }
            .font(.subheadline)

            Section("What gets recorded") {
                Label("Messages where Kharcha clearly detects an amount and a debit, credit or refund are saved automatically to Transactions with source “Shortcut automation”.", systemImage: "checkmark.circle")
                Label("OTPs, promotions, balance alerts, declined or failed payments and messages without an amount are ignored.", systemImage: "xmark.circle")
                Label("If the same alert arrives or is passed twice, the duplicate is skipped automatically.", systemImage: "doc.on.doc")
                Label("Only messages arriving after the automation is switched on are seen. Nothing already in your inbox is read.", systemImage: "clock")
            }
            .font(.subheadline)

            Section {
                Button {
                    if let url = URL(string: "shortcuts://") {
                        openURL(url)
                    }
                } label: {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                }
            } footer: {
                Text("You stay in control: the automation lives in Shortcuts and can be turned off or deleted at any time. Kharcha has no background access to Messages or Mail. For email alerts, use Share → Kharcha from the Mail app, or connect the same action to a Shortcuts Email trigger if your iOS version passes the email body as input.")
            }
        }
        .navigationTitle("Automatic logging")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ text: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(KharchaColor.accent, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.subheadline)
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(number): \(text)")
    }
}
