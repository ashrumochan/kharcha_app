import Charts
import KharchaCore
import SwiftData
import SwiftUI

struct ReportsView: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @State private var month = Date()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button {
                            shift(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .accessibilityLabel("Previous month")
                        Spacer()
                        Text(month.formatted(.dateTime.month(.wide).year()))
                            .font(.headline)
                        Spacer()
                        Button {
                            shift(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .disabled(isCurrentMonth)
                        .accessibilityLabel("Next month")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(MoneyFormat.string(summary.spend))
                            .font(.title2.bold())
                            .accessibilityLabel("Spent \(MoneyFormat.string(summary.spend))")
                        Text(MonthTitle.comparison(for: summary))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if summary.categoryTotals.isEmpty {
                    Section {
                        Text("No spending in this month.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("By category") {
                        Chart(summary.categoryTotals) { item in
                            BarMark(
                                x: .value("Spend", item.spend.chartValue),
                                y: .value("Category", item.category.rawValue)
                            )
                            .foregroundStyle(KharchaColor.accent)
                            .annotation(position: .trailing) {
                                Text(MoneyFormat.string(item.spend))
                                    .font(.caption2)
                            }
                            .accessibilityLabel("\(item.category.rawValue), \(MoneyFormat.string(item.spend))")
                        }
                        .frame(height: CGFloat(max(summary.categoryTotals.count, 1)) * 44)
                        .chartXAxis(.hidden)
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    }
                    Section("Drill down") {
                        ForEach(summary.categoryTotals) { item in
                            NavigationLink {
                                CategoryDetailView(month: month, category: item.category)
                            } label: {
                                HStack {
                                    Label(item.category.rawValue, systemImage: item.category.symbolName)
                                    Spacer()
                                    Text(MoneyFormat.string(item.spend))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Reports")
        }
    }

    private var summary: MonthSummary {
        Insights.summary(entries: transactions.map(\.ledgerEntry), month: month)
    }

    private var isCurrentMonth: Bool {
        Calendar.current.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    private func shift(by value: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: value, to: month) else { return }
        month = next
    }
}

struct CategoryDetailView: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    let month: Date
    let category: SpendCategory

    var body: some View {
        List(matching) { transaction in
            NavigationLink(value: transaction.id) {
                TransactionRow(transaction: transaction)
            }
        }
        .navigationTitle(category.rawValue)
        .navigationDestination(for: UUID.self) { id in
            if let transaction = transactions.first(where: { $0.id == id }) {
                TransactionDetailView(transaction: transaction)
            }
        }
        .overlay {
            if matching.isEmpty {
                ContentUnavailableView("No transactions", systemImage: "tray")
            }
        }
    }

    private var matching: [Transaction] {
        let allowed = Set(
            Insights.entries(
                transactions.map(\.ledgerEntry),
                in: month,
                category: category
            ).map(\.occurredAt)
        )
        return transactions.filter { transaction in
            transaction.category == category && allowed.contains(transaction.occurredAt)
        }
    }
}
