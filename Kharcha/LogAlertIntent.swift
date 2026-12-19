import AppIntents
import Foundation
import KharchaCore
import SwiftData

/// Runs from a Shortcuts "When I receive a message" automation. Shortcuts hands
/// over the matching message text; Kharcha parses it, records it automatically
/// and skips duplicates. Kharcha itself still never opens the Messages inbox.
struct LogAlertIntent: AppIntent {
    static var title: LocalizedStringResource = "Log transaction alert"
    static var description = IntentDescription(
        "Parses a bank, UPI, card or wallet alert and records the transaction automatically. Non-transaction messages and duplicates are skipped."
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Alert text", requestValueDialog: "Which alert text should Kharcha log?")
    var text: String

    init() {}

    init(text: String) {
        self.text = text
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let storage = PersistenceController.shared
        guard !storage.isTemporary else {
            return .result(dialog: "Your database could not be opened. Open Kharcha to check storage.")
        }
        let context = storage.container.mainContext
        // Do not add demo sample data if the automation runs before first launch.
        try KharchaStore.prepare(context: context, seedSamples: false)

        let rules = try context.fetch(FetchDescriptor<MerchantRule>())
        let result = AlertAutoLogger.prepare(
            text: text,
            now: Date(),
            calendar: .current,
            rules: KharchaStore.ruleMap(rules)
        )

        switch result.status {
        case .ready:
            guard let entry = result.entry else {
                return .result(dialog: "Nothing was recorded.")
            }
            let amount = entry.amount
            let direction = entry.direction.rawValue
            let candidates = try context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate {
                $0.amount == amount && $0.directionRaw == direction
            }))
            if DuplicateDetector.confirmedDuplicate(of: entry, in: candidates.map(\.ledgerEntry)) != nil {
                return .result(dialog: "Already recorded — duplicate skipped.")
            }
            context.insert(Transaction(entry: entry))
            do {
                try context.save()
            } catch {
                context.rollback()
                throw error
            }
            return .result(
                dialog: IntentDialog("Recorded \(MoneyFormat.string(entry.amount)) at \(entry.merchant) as \(entry.category.rawValue).")
            )
        case .duplicate:
            return .result(dialog: "Already recorded — duplicate skipped.")
        case .ignored:
            return .result(dialog: IntentDialog("\(result.reason)"))
        }
    }
}

struct KharchaAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogAlertIntent(),
            phrases: [
                "Log a transaction in \(.applicationName)",
                "Log an expense alert in \(.applicationName)"
            ],
            shortTitle: "Log transaction alert",
            systemImageName: "plus.circle.fill"
        )
    }
}
