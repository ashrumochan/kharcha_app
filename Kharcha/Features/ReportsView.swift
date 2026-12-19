import Charts
import KharchaCore
import SwiftData
import SwiftUI

struct ReportsView: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @State private var month = Date()
    private let calendar = Calendar.current

    private var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        let entries = transactions.map(\.ledgerEntry)
        let summary = Insights.summary(entries: entries, month: month, calendar: calendar)
        let trend = Insights.monthlyTotals(entries: entries, endingAt: month, months: 6, calendar: calendar)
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
                        if summary.categoryTotals.contains(where: { $0.spend < 0 }) {
                            Text("Negative values indicate net refunds.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Chart(summary.categoryTotals) { item in
                                BarMark(
                                    x: .value("Net spend", item.spend.chartValue),
                                    y: .value("Category", item.category.rawValue)
                                )
                                .foregroundStyle(KharchaColor.category(item.category))
                                .accessibilityLabel(item.category.rawValue)
                                .accessibilityValue(MoneyFormat.string(item.spend))
                            }
                            .frame(height: max(120, CGFloat(summary.categoryTotals.count) * 36))
                            .accessibilityLabel("Net spending by category")
                        } else {
                            Chart(summary.categoryTotals) { item in
                                SectorMark(
                                    angle: .value("Spend", item.spend.chartValue),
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
                        }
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
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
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
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(isCurrentMonth)
            .accessibilityLabel("Next month")
        }
        .buttonStyle(.plain)
        .foregroundStyle(KharchaColor.accent)
    }

    private func shiftMonth(by value: Int) {
        guard let next = MonthTitle.shifted(month, by: value, calendar: calendar) else { return }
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
                && SpendMath.contribution($0.ledgerEntry) != 0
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
