import KharchaCore
import SwiftData
import SwiftUI

struct TransactionFilter: Equatable {
    var query = ""
    var category: SpendCategory?
    var merchant = ""
    var paymentMethod = ""
    var minimumText = ""
    var maximumText = ""
    var useStart = false
    var useEnd = false
    var start = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    var end = Date()

    func matches(_ transaction: Transaction, calendar: Calendar = .current) -> Bool {
        if let category, transaction.category != category { return false }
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

    var body: some View {
        NavigationStack {
            Group {
                if filtered.isEmpty {
                    ContentUnavailableView(
                        "No transactions",
                        systemImage: "tray",
                        description: Text("Try another search, or add a debit from the Add tab.")
                    )
                } else {
                    List {
                        ForEach(days, id: \.self) { day in
                            Section {
                                ForEach(grouped[day] ?? []) { transaction in
                                    NavigationLink(value: transaction.id) {
                                        TransactionRow(transaction: transaction)
                                    }
                                    .swipeActions {
                                        Button(role: .destructive) {
                                            context.delete(transaction)
                                            try? context.save()
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(day.formatted(date: .abbreviated, time: .omitted))
                                    Spacer()
                                    Text(MoneyFormat.string(daySpend(day)))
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
                        Label("Filter", systemImage: filterIsActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
            }
            .sheet(isPresented: $showFilters) {
                FilterSheet(filter: $filter)
            }
        }
    }

    private var filtered: [Transaction] {
        transactions.filter { filter.matches($0) }
    }

    private var grouped: [Date: [Transaction]] {
        Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.occurredAt) }
    }

    private var days: [Date] {
        grouped.keys.sorted(by: >)
    }

    private var filterIsActive: Bool {
        filter.category != nil || !filter.merchant.isEmpty || !filter.paymentMethod.isEmpty
            || !filter.minimumText.isEmpty || !filter.maximumText.isEmpty || filter.useStart || filter.useEnd
    }

    private func daySpend(_ day: Date) -> Decimal {
        (grouped[day] ?? []).reduce(0) { partial, transaction in
            partial + SpendMath.contribution(transaction.ledgerEntry)
        }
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
                Picker("Category", selection: $draft.category) {
                    Text("Any").tag(SpendCategory?.none)
                    ForEach(SpendCategory.allCases) { category in
                        Text(category.rawValue).tag(Optional(category))
                    }
                }
                TextField("Merchant contains", text: $draft.merchant)
                TextField("Payment method contains", text: $draft.paymentMethod)
                TextField("Minimum amount", text: $draft.minimumText)
                    .keyboardType(.decimalPad)
                TextField("Maximum amount", text: $draft.maximumText)
                    .keyboardType(.decimalPad)
                Toggle("From date", isOn: $draft.useStart)
                if draft.useStart {
                    DatePicker("Start", selection: $draft.start, displayedComponents: .date)
                }
                Toggle("To date", isOn: $draft.useEnd)
                if draft.useEnd {
                    DatePicker("End", selection: $draft.end, displayedComponents: .date)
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
        .presentationDetents([.medium, .large])
    }
}
