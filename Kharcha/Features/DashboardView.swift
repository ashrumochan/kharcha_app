import Charts
import KharchaCore
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @State private var calendar = Calendar.current

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    spendCard
                    trendCard
                    categoriesCard
                    recentCard
                }
                .padding()
            }
            .background(KharchaColor.canvas)
            .navigationTitle("Dashboard")
        }
    }

    private var summary: MonthSummary {
        Insights.summary(entries: transactions.map(\.ledgerEntry), month: Date(), calendar: calendar)
    }

    private var visibleDays: [DailyTotal] {
        let today = calendar.startOfDay(for: Date())
        return summary.daily.filter { $0.date <= today }
    }

    private var spendCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Date().formatted(.dateTime.month(.wide).year()))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(MoneyFormat.string(summary.spend))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .accessibilityLabel("Spent \(MoneyFormat.string(summary.spend)) this month")
            Text(MonthTitle.comparison(for: summary, calendar: calendar))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if summary.income > 0 {
                Text("Income \(MoneyFormat.string(summary.income))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily spending")
                .font(.headline)
            if summary.spend == 0 {
                Text("Debits you add this month will show up here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Chart(visibleDays) { day in
                    BarMark(
                        x: .value("Day", day.date, unit: .day),
                        y: .value("Spend", day.spend.chartValue)
                    )
                    .foregroundStyle(KharchaColor.accent)
                    .accessibilityLabel(dayLabel(day))
                }
                .frame(height: 180)
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
            }
        }
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var categoriesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top categories")
                .font(.headline)
            if summary.topCategories.isEmpty {
                Text("No category totals yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(summary.topCategories) { item in
                    categoryLine(item)
                }
            }
        }
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func categoryLine(_ item: CategoryTotal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(item.category.rawValue, systemImage: item.category.symbolName)
                    .font(.subheadline)
                Spacer()
                Text(MoneyFormat.string(item.spend))
                    .font(.subheadline.monospacedDigit())
            }
            GeometryReader { proxy in
                Capsule()
                    .fill(KharchaColor.accent.opacity(0.2))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(KharchaColor.accent)
                            .frame(width: proxy.size.width * share(of: item))
                    }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent")
                .font(.headline)
            if transactions.isEmpty {
                Text("No transactions yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(transactions.prefix(5))) { transaction in
                    TransactionRow(transaction: transaction)
                    if transaction.id != transactions.prefix(5).last?.id {
                        Divider()
                    }
                }
            }
        }
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func share(of item: CategoryTotal) -> CGFloat {
        let maxSpend = summary.topCategories.map(\.spend).max() ?? 1
        guard maxSpend > 0 else { return 0 }
        let ratio = NSDecimalNumber(decimal: item.spend / maxSpend).doubleValue
        return CGFloat(min(max(ratio, 0), 1))
    }

    private func dayLabel(_ day: DailyTotal) -> String {
        let date = day.date.formatted(.dateTime.month(.abbreviated).day())
        return "\(date), \(MoneyFormat.string(day.spend))"
    }
}

extension Decimal {
    var chartValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}
