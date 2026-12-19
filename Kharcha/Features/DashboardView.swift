import Charts
import KharchaCore
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [CategoryBudget]
    @State private var month = Date()
    @State private var calendar = Calendar.current

    private var entries: [LedgerEntry] {
        transactions.map(\.ledgerEntry)
    }

    private var summary: MonthSummary {
        Insights.summary(entries: entries, month: month, calendar: calendar)
    }

    private var limits: [BudgetLimit] {
        budgets.map { BudgetLimit(category: $0.category, limit: $0.monthlyLimit) }
    }

    private var budgetAlerts: [BudgetProgress] {
        BudgetEngine.alerts(limits: limits, entries: entries, month: month, calendar: calendar)
    }

    private var recurring: [RecurringExpense] {
        RecurringDetector.detect(entries: entries, reference: Date(), calendar: calendar)
    }

    private var visibleDays: [DailyTotal] {
        let today = calendar.startOfDay(for: Date())
        return summary.daily.filter { $0.date <= today }
    }

    private var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    monthSwitcher
                    if !budgetAlerts.isEmpty {
                        budgetAlertCard
                    }
                    spendCard
                    trendCard
                    categoriesCard
                    recurringCard
                    recentCard
                }
                .padding()
            }
            .background(KharchaColor.canvas)
            .navigationTitle("Dashboard")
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

    private var budgetAlertCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Budget alerts", systemImage: "bell.badge")
                    .font(.headline)
                Spacer()
                NavigationLink("Manage") {
                    BudgetsView(month: month)
                }
                .font(.subheadline)
            }
            ForEach(budgetAlerts) { item in
                HStack(spacing: 10) {
                    Image(systemName: budgetIcon(item.state))
                        .foregroundStyle(KharchaColor.budget(item.state))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.category.rawValue) · \(item.state.title)")
                            .font(.subheadline.weight(.medium))
                        Text(budgetMessage(item))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding()
        .background(KharchaColor.budget(.exceeded).opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(KharchaColor.budget(.exceeded).opacity(0.25))
        )
    }

    private func budgetIcon(_ state: BudgetState) -> String {
        switch state {
        case .onTrack: "checkmark.circle.fill"
        case .nearing: "exclamationmark.triangle.fill"
        case .exceeded: "xmark.octagon.fill"
        }
    }

    private func budgetMessage(_ item: BudgetProgress) -> String {
        if item.state == .exceeded {
            return "Over by \(MoneyFormat.string(item.overBy)) of \(MoneyFormat.string(item.limit))"
        }
        return "\(MoneyFormat.string(item.spent)) of \(MoneyFormat.string(item.limit)) used"
    }

    private var spendCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(isCurrentMonth ? "Spent this month" : "Spent in \(month.formatted(.dateTime.month(.wide)))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(MoneyFormat.string(summary.spend))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                .accessibilityLabel("Spent \(MoneyFormat.string(summary.spend))")
            Text(MonthTitle.comparison(for: summary, calendar: calendar))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                if summary.previousSpend > 0 {
                    Label("Last month \(MoneyFormat.compact(summary.previousSpend))", systemImage: "clock.arrow.circlepath")
                }
                if summary.income > 0 {
                    Label("Income \(MoneyFormat.compact(summary.income))", systemImage: "arrow.down.circle")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily spending")
                .font(.headline)
            if summary.spend <= 0 {
                Text("Debits you add for this month will show up here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Chart(visibleDays) { day in
                    BarMark(
                        x: .value("Day", day.date, unit: .day),
                        y: .value("Spend", day.spend.chartValue)
                    )
                    .foregroundStyle(KharchaColor.accent)
                    .cornerRadius(2)
                    .accessibilityLabel(dayLabel(day))
                    .accessibilityValue(MoneyFormat.string(day.spend))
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
                    AxisMarks(values: .stride(by: .day, count: 5)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day(), centered: true)
                    }
                }
            }
        }
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var categoriesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Top categories")
                    .font(.headline)
                Spacer()
                if !summary.categoryTotals.isEmpty {
                    NavigationLink("Reports") {
                        CategoryReportList(month: month)
                    }
                    .font(.subheadline)
                }
            }
            if summary.topCategories.isEmpty {
                Text("No category totals yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                let maxSpend = summary.topCategories.map(\.spend).max() ?? 1
                ForEach(summary.topCategories) { item in
                    NavigationLink {
                        CategoryDetailView(month: month, category: item.category)
                    } label: {
                        categoryLine(item, maxSpend: maxSpend)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func categoryLine(_ item: CategoryTotal, maxSpend: Decimal) -> some View {
        let ratio = maxSpend > 0 ? min(max(CGFloat((item.spend / maxSpend).chartValue), 0), 1) : 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(item.category.rawValue, systemImage: item.category.symbolName)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Spacer()
                Text(MoneyFormat.string(item.spend))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            GeometryReader { proxy in
                Capsule()
                    .fill(KharchaColor.category(item.category).opacity(0.18))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(KharchaColor.category(item.category))
                            .frame(width: proxy.size.width * ratio)
                    }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.category.rawValue), \(MoneyFormat.string(item.spend))")
    }

    private var recurringCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recurring bills")
                    .font(.headline)
                Spacer()
                if !recurring.isEmpty {
                    NavigationLink("See all") {
                        RecurringView()
                    }
                    .font(.subheadline)
                }
            }
            if recurring.isEmpty {
                Text("Add a few months of subscriptions or bills and Kharcha will spot regular charges here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(recurring.prefix(3)) { item in
                    HStack {
                        Image(systemName: item.category.symbolName)
                            .foregroundStyle(KharchaColor.category(item.category))
                            .frame(width: 26)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.merchant)
                                .font(.subheadline)
                            Text("\(item.cadence.title) · next \(item.nextExpectedDate.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(MoneyFormat.string(item.averageAmount))
                            .font(.subheadline.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
                let monthly = recurring.reduce(Decimal(0)) { $0 + $1.monthlyEquivalent }
                Text("About \(MoneyFormat.string(monthly)) a month in recurring charges")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent transactions")
                .font(.headline)
            if transactions.isEmpty {
                Text("No transactions yet.")
                    .foregroundStyle(.secondary)
            } else {
                let recent = Array(transactions.prefix(5))
                ForEach(recent) { transaction in
                    NavigationLink {
                        TransactionDetailView(transaction: transaction)
                    } label: {
                        TransactionRow(transaction: transaction)
                    }
                    .buttonStyle(.plain)
                    if transaction.id != recent.last?.id {
                        Divider()
                    }
                }
            }
        }
        .padding()
        .background(KharchaColor.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func dayLabel(_ day: DailyTotal) -> String {
        let date = day.date.formatted(.dateTime.month(.abbreviated).day())
        return "\(date): \(MoneyFormat.string(day.spend))"
    }

    private func shiftMonth(by value: Int) {
        guard let next = calendar.date(byAdding: .month, value: value, to: month) else { return }
        if value > 0, next > Date(), !calendar.isDate(next, equalTo: Date(), toGranularity: .month) { return }
        month = next
    }
}

/// Compact list of all categories for a month, reached from the dashboard.
struct CategoryReportList: View {
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    let month: Date

    private var categoryTotals: [CategoryTotal] {
        let entries = transactions.map(\.ledgerEntry)
        return Insights.categoryTotals(entries: entries, month: month)
    }

    var body: some View {
        List(categoryTotals) { item in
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
        .navigationTitle(month.formatted(.dateTime.month(.wide).year()))
        .overlay {
            if categoryTotals.isEmpty {
                ContentUnavailableView("No spending", systemImage: "chart.pie", description: Text("No spending recorded for this month."))
            }
        }
    }
}
