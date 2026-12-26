import KharchaCore
import SwiftUI

/// Review screen for several shared or pasted alerts at once. Only messages
/// that pass the strict auto-logging policy are selectable; ignored and
/// duplicate messages stay visible with the reason they were skipped.
struct BulkImportView: View {
    let items: [AlertBatchItem]
    var onDecision: ([LedgerEntry]) -> Void
    @State private var excluded: Set<UUID> = []

    init(
        texts: [String],
        source: TransactionSource,
        existing: [LedgerEntry],
        rules: [String: SpendCategory],
        now: Date = Date(),
        calendar: Calendar = .current,
        onDecision: @escaping ([LedgerEntry]) -> Void
    ) {
        self.items = AlertBatchImporter.prepare(
            texts: texts,
            now: now,
            calendar: calendar,
            rules: rules,
            existing: existing,
            source: source
        )
        self.onDecision = onDecision
    }

    private var readyItems: [AlertBatchItem] {
        items.filter { $0.status == .ready && $0.entry != nil }
    }

    private var skippedItems: [AlertBatchItem] {
        items.filter { $0.status != .ready || $0.entry == nil }
    }

    private var selectedEntries: [LedgerEntry] {
        readyItems
            .filter { !excluded.contains($0.id) }
            .compactMap(\.entry)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Messages", value: "\(items.count)")
                    LabeledContent("Ready to log", value: "\(readyItems.count)")
                    if !skippedItems.isEmpty {
                        LabeledContent("Skipped", value: "\(skippedItems.count)")
                    }
                } header: {
                    Text("Bulk import")
                } footer: {
                    Text(readyItems.isEmpty
                         ? "No eligible completed transactions were found in these messages."
                         : "Untick anything you do not want to log. Duplicates and messages that do not look like completed transactions are left out automatically.")
                }

                if !readyItems.isEmpty {
                    Section("Transactions to log") {
                        ForEach(readyItems) { item in
                            if let entry = item.entry {
                                Toggle(isOn: Binding(
                                    get: { !excluded.contains(item.id) },
                                    set: { isOn in
                                        if isOn {
                                            excluded.remove(item.id)
                                        } else {
                                            excluded.insert(item.id)
                                        }
                                    }
                                )) {
                                    HStack(spacing: 12) {
                                        Image(systemName: entry.category.symbolName)
                                            .foregroundStyle(KharchaColor.category(entry.category))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.merchant.isEmpty ? "Unknown" : entry.merchant)
                                                .font(.subheadline)
                                            Text("\(entry.occurredAt.formatted(date: .abbreviated, time: .shortened)) · \(entry.category.rawValue) · \(entry.direction.title)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if !entry.paymentMethod.isEmpty {
                                                Text(entry.paymentMethod)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Text(MoneyFormat.string(entry.amount))
                                            .font(.subheadline.monospacedDigit())
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                    }
                }

                if !skippedItems.isEmpty {
                    Section("Skipped messages") {
                        ForEach(skippedItems) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Label(item.reason.isEmpty ? "Not logged." : item.reason, systemImage: "info.circle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(item.text)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Bulk import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(readyItems.isEmpty ? "Close" : "Cancel") { onDecision([]) }
                }
                if !readyItems.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Log \(selectedEntries.count)") { onDecision(selectedEntries) }
                            .disabled(selectedEntries.isEmpty)
                    }
                }
            }
        }
    }
}
