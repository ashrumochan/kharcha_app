import Charts
import KharchaCore
import SwiftData
import SwiftUI

struct ReportsView: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @State private var month = Date()
    private let calendar = Calendar.current

    private var entries: [LedgerEntry] {
        transactions.map(\.ledgerEntry)
    }

    private var summary: MonthSummary {
        Insights.summary(entries: entries, month: month, calendar: calendar)
    }

    private var trend: [MonthlyTotal] {
        Insights.monthlyTotals(entries: entries, endingAt: month, months: 6, calendar: calendar)
    }

    private var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    monthSwitcher
                    VStack(alignment: .leading, spacing: 6) {
                        Text(MoneyFormat.string(summary.spend))
                            .font(.title2.bold())
                            .accessibilityLabel("Spent \(MoneyFormat.string(summary.spend))")
                        Text(MonthTitle.comparison(for: summary, calendar: calendar))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 16) {
                            Label("Income \(MoneyFormat.string(summary.income))", systemImage: "arrow.down.circle")
                            if summary.previousSpend > 0 {
                                Label("Last month \(MoneyFormat.string(summary.previousSpend))", systemImage: "clock.arrow.circlepath")
                            }
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }

                Section("Six-month trend") {
                    if trend.allSatisfy({ $0.spend == 0 }) {
                        Text("No spending in the last six months.")
                            .foregroundStyle(.secondary)
                    } else {
                        Chart(trend) { point in
                            BarMark(
                                x: .value("Month", point.monthStart, unit: .month),
                                y: .value("Spend", point.spend.chartValue)
                            )
                            .foregroundStyle(
                                calendar.isDate(point.monthStart, equalTo: month, toGranularity: .month)
                                    ? KharchaColor.accent
                                    : KharchaColor.accent.opacity(0.35)
                            )
                            .cornerRadius(4)
                            .accessibilityLabel(point.monthStart.formatted(.dateTime.month(.wide).year()))
                            .accessibilityValue(MoneyFormat.string(point.spend))
                        }
                        .frame(height: 170)
                        .chartYAxis {
                            AxisMarks(position: .leading) { value in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let amount = value.as(Double.self) {
                                        Text(MoneyFormat.compact(Decimal(amount)))
                                            .font(.caption2)
                                    }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .month)) { value in
                                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                            }
                        }
                    }
                }

                if summary.categoryTotals.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "No spending",
                            systemImage: "chart.pie",
                            description: Text("No spending was recorded in this month.")
                        )
                    }
                } else {
                    Section("By category") {
                        Chart(summary.categoryTotals) { item in
                            SectorMark(
                                angle: .value("Spend", max(item.spend.chartValue, 0)),
                                innerRadius: .ratio(0.55),
                                angularInset: 1.5
                            )
                            .cornerRadius(4)
                            .foregroundStyle(KharchaColor.category(item.category))
                            .accessibilityLabel(item.category.rawValue)
                            .accessibilityValue(MoneyFormat.string(item.spend))
                        }
                        .frame(height: 210)
                        .chartLegend(.hidden)
                        .accessibilityLabel("Spending by category")
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    }
                    Section("Categories") {
                        ForEach(summary.categoryTotals) { item in
                            NavigationLink {
                                CategoryDetailView(month: month, category: item.category)
                            } label: {
                                HStack {
                                    Label(item.category.rawValue, systemImage: item.category.symbolName)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(MoneyFormat.string(item.spend))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Reports")
        }
    }

    private var monthSwitcher: some View {
        HStack {
            Button {
                shiftMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Previous month")
            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
            Spacer()
            Button {
                shiftMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 36, height: 36)
            }
            .disabled(isCurrentMonth)
            .accessibilityLabel("Next month")
        }
        .buttonStyle(.plain)
        .foregroundStyle(KharchaColor.accent)
    }

    private func shiftMonth(by value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month) else { return }
        if value > 0, next > Date(), !calendar.isDate(next, equalTo: Date(), toGranularity: .month) { return }
        month = next
    }
}

struct CategoryDetailView: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    let month: Date
    let category: SpendCategory

    private let calendar = Calendar.current

    private var matching: [Transaction] {
        transactions.filter {
            $0.category == category
                && calendar.isDate($0.occurredAt, equalTo: month, toGranularity: .month)
        }
    }

    private var total: Decimal {
        matching.reduce(Decimal(0)) { $0 + SpendMath.contribution($1.ledgerEntry) }
    }

    var body: some View {
        List {
            if !matching.isEmpty {
                Section {
                    HStack {
                        Label(category.rawValue, systemImage: category.symbolName)
                            .foregroundStyle(KharchaColor.category(category))
                        Spacer()
                        Text(MoneyFormat.string(total))
                            .font(.headline.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                } header: {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                }
            }
            ForEach(matching) { transaction in
                NavigationLink {
                    TransactionDetailView(transaction: transaction)
                } label: {
                    TransactionRow(transaction: transaction)
                }
            }
        }
        .navigationTitle(category.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if matching.isEmpty {
                ContentUnavailableView(
                    "No transactions",
                    systemImage: "tray",
                    description: Text("Nothing in \(category.rawValue) for this month.")
                )
            }
        }
    }
}
