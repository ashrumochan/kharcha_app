import Charts
import KharchaCore
import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Environment(ImportRouter.self) private var router
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [CategoryBudget]
    @State private var month = Date()
    @State private var calendar = Calendar.current
    @State private var showQuickAdd = false
    @State private var showSaved = false
    @State private var calculationCache = DashboardCalculationCache()

    private var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        let entries = transactions.map(\.ledgerEntry)
        let limits = budgets.map { BudgetLimit(category: $0.category, limit: $0.monthlyLimit) }
        let results = calculationCache.results(entries: entries, limits: limits, month: month, calendar: calendar)
        let summary = results.summary
        let alerts = results.alerts
        let recurring = results.recurring
        let days = summary.daily
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    monthSwitcher
                    spendCard(summary)
                    if !alerts.isEmpty {
                        budgetAlertCard(alerts)
                    }
                    trendCard(summary, days: days)
                    categoriesCard(summary)
                    recurringCard(recurring)
                    recentCard
                }
                .padding()
            }
            .background(KharchaColor.canvas)
            .navigationTitle("Dashboard")
            .sheet(isPresented: $showQuickAdd) {
                AddTransactionView(quickEntry: true) { showSaved = true }
                    .environment(router)
            }
            .overlay(alignment: .top) {
                if showSaved {
                    Label("Transaction saved", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.top, 8)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .task(id: showSaved) {
                guard showSaved else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { showSaved = false }
            }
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
            .disabled(!MonthTitle.canAdvance(from: month, through: transactions.first?.occurredAt, calendar: calendar))
            .accessibilityLabel("Next month")
        }
        .buttonStyle(.plain)
        .foregroundStyle(KharchaColor.accent)
    }

    private func budgetAlertCard(_ budgetAlerts: [BudgetProgress]) -> some View {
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

    private func spendCard(_ summary: MonthSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Text("₹")
                    .font(.headline.weight(.bold))
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("KHARCHA")
                    .font(.caption.weight(.bold))
                    .tracking(2)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(isCurrentMonth ? "Spent this month" : "Spent in \(month.formatted(.dateTime.month(.wide)))")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
            Text(MoneyFormat.string(summary.spend))
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .fontWeight(.bold)
                .minimumScaleFactor(0.55)
                .lineLimit(1)
                .monospacedDigit()
                .accessibilityLabel("Spent \(MoneyFormat.string(summary.spend))")
                Label(MonthTitle.comparison(for: summary, calendar: calendar),
                      systemImage: summary.changeFraction.map { $0 < 0 ? "arrow.down.right" : "arrow.up.right" } ?? "minus")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.14), in: Capsule())
                    .padding(.top, 4)
            }
            Rectangle()
                .fill(.white.opacity(0.2))
                .frame(height: 1)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    heroMetric("Previous month", amount: summary.previousSpend, symbol: "clock.arrow.circlepath")
                    heroMetric("Income", amount: summary.income, symbol: "arrow.down.circle")
                }
                VStack(alignment: .leading, spacing: 12) {
                    heroMetric("Previous month", amount: summary.previousSpend, symbol: "clock.arrow.circlepath")
                    heroMetric("Income", amount: summary.income, symbol: "arrow.down.circle")
                }
            }
            Button {
                showQuickAdd = true
            } label: {
                Label("Add expense", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.white, in: Capsule())
                    .foregroundStyle(KharchaColor.heroEnd)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 24)
                .fill(KharchaColor.heroGradient)
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .strokeBorder(.white.opacity(0.09), lineWidth: 18)
                        .frame(width: 180, height: 180)
                        .offset(x: 65, y: -70)
                        .accessibilityHidden(true)
                }
                .clipShape(RoundedRectangle(cornerRadius: 24))
        }
    }

    private func heroMetric(_ title: String, amount: Decimal, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
            Text(MoneyFormat.compact(amount))
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(MoneyFormat.string(amount))")
    }

    private func trendCard(_ summary: MonthSummary, days: [DailyTotal]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Daily spending")
                .font(.headline)
            if !days.contains(where: { $0.spend != 0 }) {
                Text("Debits you add for this month will show up here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Chart(days) { day in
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
                .chartYScale(domain: chartRange(days))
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

    private func categoriesCard(_ summary: MonthSummary) -> some View {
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

    private func recurringCard(_ recurring: [RecurringExpense]) -> some View {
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

    private func chartRange(_ days: [DailyTotal]) -> ClosedRange<Double> {
        let values = days.map { $0.spend.chartValue }
        let lower = min(0, values.min() ?? 0)
        let upper = max(1, values.max() ?? 1)
        return lower...(upper * 1.1)
    }

    private func shiftMonth(by value: Int) {
        guard let next = MonthTitle.shifted(month, by: value, calendar: calendar) else { return }
        if value > 0, !MonthTitle.canAdvance(from: month, through: transactions.first?.occurredAt, calendar: calendar) { return }
        month = next
    }
}

/// Reuse derived results when SwiftUI redraws without a ledger or budget change.
private final class DashboardCalculationCache {
    struct Key: Equatable {
        var entries: [LedgerEntry]
        var limits: [BudgetLimit]
        var month: Date
        var day: Date
        var calendar: Calendar
    }

    struct Results {
        var summary: MonthSummary
        var alerts: [BudgetProgress]
        var recurring: [RecurringExpense]
    }

    private var cached: (Key, Results)?

    func results(entries: [LedgerEntry], limits: [BudgetLimit], month: Date, calendar: Calendar) -> Results {
        let now = Date()
        let key = Key(entries: entries, limits: limits, month: month,
                      day: calendar.startOfDay(for: now), calendar: calendar)
        if let cached, cached.0 == key { return cached.1 }
        let result = Results(
            summary: Insights.summary(entries: entries, month: month, calendar: calendar),
            alerts: BudgetEngine.alerts(limits: limits, entries: entries, month: month, calendar: calendar),
            recurring: RecurringDetector.detect(entries: entries, reference: now, calendar: calendar)
        )
        cached = (key, result)
        return result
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
