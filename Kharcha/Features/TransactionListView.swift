import KharchaCore
import SwiftData
import SwiftUI

struct TransactionFilter: Equatable {
    var query = ""
    var category: SpendCategory?
    var direction: TransactionDirection?
    var merchant = ""
    var paymentMethod = ""
    var minimumText = ""
    var maximumText = ""
    var useStart = false
    var useEnd = false
    var start = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    var end = Date()

    var isActive: Bool {
        category != nil || direction != nil || !merchant.isEmpty || !paymentMethod.isEmpty
            || !minimumText.isEmpty || !maximumText.isEmpty || useStart || useEnd
    }

    func matches(_ transaction: Transaction, calendar: Calendar = .current) -> Bool {
        if let category, transaction.category != category { return false }
        if let direction, transaction.direction != direction { return false }
        if !merchant.isEmpty, !transaction.merchant.localizedCaseInsensitiveContains(merchant) { return false }
        if !paymentMethod.isEmpty, !transaction.paymentMethod.localizedCaseInsensitiveContains(paymentMethod) {
            return false
        }
        if let minimum = MoneyFormat.parse(minimumText), transaction.amount < minimum { return false }
        if let maximum = MoneyFormat.parse(maximumText), transaction.amount > maximum { return false }
        if useStart, transaction.occurredAt < calendar.startOfDay(for: start) { return false }
        if useEnd {
            let endOfDay = calendar.date(byAdding: DateComponents(day: 1, second: -1), to: calendar.startOfDay(for: end)) ?? end
            if transaction.occurredAt > endOfDay { return false }
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let haystack = [
                transaction.merchant,
                transaction.notes,
                transaction.paymentMethod,
                transaction.category.rawValue,
                transaction.rawAlertText ?? ""
            ].joined(separator: " ")
            if !haystack.localizedCaseInsensitiveContains(trimmed) { return false }
        }
        return true
    }
}

struct TransactionListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]
    @State private var filter = TransactionFilter()
    @State private var showFilters = false
    @State private var pendingDelete: Transaction?

    private let calendar = Calendar.current

    var body: some View {
        NavigationStack {
            Group {
                if filtered.isEmpty {
                    ContentUnavailableView {
                        Label("No transactions", systemImage: "tray")
                    } description: {
                        Text(transactions.isEmpty
                             ? "Add a debit from the Add tab or import a CSV in Settings."
                             : "Try another search or clear the filters.")
                    } actions: {
                        if filter.isActive {
                            Button("Clear filters") { filter = TransactionFilter() }
                        }
                    }
                } else {
                    List {
                        Section {
                            summaryRow
                        }
                        ForEach(days, id: \.self) { day in
                            Section {
                                ForEach(grouped[day] ?? []) { transaction in
                                    NavigationLink(value: transaction.id) {
                                        TransactionRow(transaction: transaction)
                                    }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            pendingDelete = transaction
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(day.formatted(date: .abbreviated, time: .omitted))
                                    Spacer()
                                    Text(dayHeaderSpend(day))
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Transactions")
            .navigationDestination(for: UUID.self) { id in
                if let transaction = transactions.first(where: { $0.id == id }) {
                    TransactionDetailView(transaction: transaction)
                }
            }
            .searchable(text: $filter.query, prompt: "Merchant, note, or category")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFilters = true
                    } label: {
                        Label("Filter", systemImage: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel(filter.isActive ? "Filters, active" : "Filters")
                }
            }
            .sheet(isPresented: $showFilters) {
                FilterSheet(filter: $filter)
            }
            .confirmationDialog(
                "Delete transaction?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { transaction in
                Button("Delete \(transaction.merchant)", role: .destructive) {
                    context.delete(transaction)
                    try? context.save()
                    pendingDelete = nil
                }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            } message: { _ in
                Text("This cannot be undone.")
            }
        }
    }

    private var summaryRow: some View {
        let spend = filtered.reduce(Decimal(0)) { $0 + SpendMath.contribution($1.ledgerEntry) }
        let count = filtered.count
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count) transaction\(count == 1 ? "" : "s")")
                    .font(.subheadline.weight(.semibold))
                Text(filter.isActive ? "Matching filters" : "All time")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(MoneyFormat.string(spend))
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                Text("Net spend")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var filtered: [Transaction] {
        transactions.filter { filter.matches($0, calendar: calendar) }
    }

    private var grouped: [Date: [Transaction]] {
        Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.occurredAt) }
    }

    private var days: [Date] {
        grouped.keys.sorted(by: >)
    }

    private func dayHeaderSpend(_ day: Date) -> String {
        let spend = (grouped[day] ?? []).reduce(Decimal(0)) { $0 + SpendMath.contribution($1.ledgerEntry) }
        if spend == 0 { return "" }
        return MoneyFormat.string(spend)
    }
}

struct FilterSheet: View {
    @Binding var filter: TransactionFilter
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TransactionFilter

    init(filter: Binding<TransactionFilter>) {
        _filter = filter
        _draft = State(initialValue: filter.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Category and type") {
                    Picker("Category", selection: $draft.category) {
                        Text("Any").tag(SpendCategory?.none)
                        ForEach(SpendCategory.allCases) { category in
                            Text(category.rawValue).tag(Optional(category))
                        }
                    }
                    Picker("Type", selection: $draft.direction) {
                        Text("Any").tag(TransactionDirection?.none)
                        ForEach(TransactionDirection.allCases) { direction in
                            Text(direction.title).tag(Optional(direction))
                        }
                    }
                }
                Section("Details") {
                    TextField("Merchant contains", text: $draft.merchant)
                    TextField("Payment method contains", text: $draft.paymentMethod)
                }
                Section("Amount") {
                    TextField("Minimum amount", text: $draft.minimumText)
                        .keyboardType(.decimalPad)
                    TextField("Maximum amount", text: $draft.maximumText)
                        .keyboardType(.decimalPad)
                }
                Section("Date range") {
                    Toggle("From date", isOn: $draft.useStart)
                    if draft.useStart {
                        DatePicker("Start", selection: $draft.start, displayedComponents: .date)
                    }
                    Toggle("To date", isOn: $draft.useEnd)
                    if draft.useEnd {
                        DatePicker("End", selection: $draft.end, displayedComponents: .date)
                    }
                }
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { draft = TransactionFilter() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        filter = draft
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}
