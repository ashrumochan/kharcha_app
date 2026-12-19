import KharchaCore
import SwiftData
import SwiftUI

struct RecurringView: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    private let calendar = Calendar.current

    private var recurring: [RecurringExpense] {
        RecurringDetector.detect(
            entries: transactions.map(\.ledgerEntry),
            reference: Date(),
            calendar: calendar
        )
    }

    private var monthlyTotal: Decimal {
        recurring.reduce(Decimal(0)) { $0 + $1.monthlyEquivalent }
    }

    var body: some View {
        List {
            if recurring.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No recurring charges yet", systemImage: "repeat")
                    } description: {
                        Text("Kharcha looks for regular monthly, weekly or yearly debits in Bills, Subscriptions and Other. Add a few months of history and they will appear here.")
                    }
                }
            } else {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Monthly equivalent")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(MoneyFormat.string(monthlyTotal))
                                .font(.title2.bold())
                        }
                        Spacer()
                        Text("\(recurring.count) found")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                Section("Detected charges") {
                    ForEach(recurring) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(item.merchant, systemImage: item.category.symbolName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(KharchaColor.category(item.category))
                                Spacer()
                                Text(MoneyFormat.string(item.averageAmount))
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                            }
                            HStack {
                                Text(item.cadence.title)
                                Text("·")
                                Text("\(item.occurrences) charges")
                                Spacer()
                                Text("≈ \(MoneyFormat.string(item.monthlyEquivalent))/mo")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            HStack {
                                Text("Last \(item.lastDate.formatted(date: .abbreviated, time: .omitted))")
                                Spacer()
                                Text("Next \(item.nextExpectedDate.formatted(date: .abbreviated, time: .omitted))")
                            }
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                }
                Section {
                    Text("Recurring detection is conservative: it only looks at debits in Bills, Subscriptions and Other, needs at least two matching intervals for monthly and yearly charges (three for weekly), and ignores stale or wildly varying amounts. Estimates only — no payment is made from Kharcha.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Recurring bills")
        .navigationBarTitleDisplayMode(.inline)
    }
}
