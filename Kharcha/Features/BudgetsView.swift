import KharchaCore
import SwiftData
import SwiftUI

/// Disambiguates `Transaction` from `SwiftUI.Transaction` for the whole app module.
typealias Transaction = KharchaCore.Transaction

struct BudgetsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \CategoryBudget.categoryRaw) private var budgets: [CategoryBudget]
    @Query(sort: \Transaction.occurredAt, order: .reverse) private var transactions: [Transaction]

    let month: Date
    @State private var editorTarget: BudgetEditorTarget?
    @State private var pendingDelete: CategoryBudget?
    private let calendar = Calendar.current

    private var entries: [LedgerEntry] {
        transactions.map(\.ledgerEntry)
    }

    private var limits: [BudgetLimit] {
        budgets.map { BudgetLimit(category: $0.category, limit: $0.monthlyLimit) }
    }

    private var progress: [BudgetProgress] {
        BudgetEngine.progress(limits: limits, entries: entries, month: month, calendar: calendar)
    }

    private var budgetableCategories: [SpendCategory] {
        let used = Set(budgets.map(\.category))
        return SpendCategory.budgetable.filter { !used.contains($0) }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Text("Month")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(.headline)
                }
            }
            if progress.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No budgets yet", systemImage: "gauge.with.dots.needle.50percent")
                    } description: {
                        Text("Set a monthly limit for a category. Kharcha alerts you at 80% and when you go over.")
                    } actions: {
                        Button("Add budget") { editorTarget = .new }
                            .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                Section("Budgets") {
                    ForEach(progress) { item in
                        budgetRow(item)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if let budget = budgets.first(where: { $0.category == item.category }) {
                                    editorTarget = .edit(budget)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                if let budget = budgets.first(where: { $0.category == item.category }) {
                                    Button(role: .destructive) {
                                        pendingDelete = budget
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                    }
                }
                Section {
                    Text("You are alerted at \(Int(BudgetEngine.warningThreshold * 100))% of a limit and when spending goes over it. Income, transfers and refunds are handled automatically.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Budgets")
        .storageErrorAlert()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorTarget = .new
                } label: {
                    Label("Add budget", systemImage: "plus")
                }
                .disabled(budgetableCategories.isEmpty)
            }
        }
        .sheet(item: $editorTarget) { target in
            BudgetEditorView(target: target, existing: budgets)
        }
        .confirmationDialog(
            "Delete budget?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { budget in
            Button("Delete \(budget.category.rawValue) budget", role: .destructive) {
                context.delete(budget)
                PersistenceController.shared.save(context)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("This removes the monthly limit for this category. Transactions will be kept.")
        }
    }

    private func budgetRow(_ item: BudgetProgress) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(item.category.rawValue, systemImage: item.category.symbolName)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(item.percentUsed)%")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(KharchaColor.budget(item.state))
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(KharchaColor.budget(item.state).opacity(0.16))
                    Capsule()
                        .fill(KharchaColor.budget(item.state))
                        .frame(width: proxy.size.width * CGFloat(min(max(item.fraction, 0), 1)))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            HStack {
                Text("\(MoneyFormat.string(item.spent)) of \(MoneyFormat.string(item.limit))")
                Spacer()
                if item.state == .exceeded {
                    Text("Over by \(MoneyFormat.string(item.overBy))")
                        .foregroundStyle(KharchaColor.budget(.exceeded))
                } else {
                    Text("\(MoneyFormat.string(item.remaining)) left")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.category.rawValue), \(item.percentUsed) percent used, \(item.state.title)")
    }
}

enum BudgetEditorTarget: Identifiable {
    case new
    case edit(CategoryBudget)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let budget): budget.id.uuidString
        }
    }
}

private struct BudgetEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let target: BudgetEditorTarget
    let existing: [CategoryBudget]

    @State private var category: SpendCategory = .foodDining
    @State private var amountText = ""
    @State private var didLoad = false

    private var isEditing: Bool {
        if case .edit = target { return true }
        return false
    }

    private var categories: [SpendCategory] {
        let used = Set(existing.map(\.category))
        if case .edit(let budget) = target {
            return [budget.category]
        }
        return SpendCategory.budgetable.filter { !used.contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if isEditing {
                    LabeledContent("Category", value: category.rawValue)
                } else {
                    Picker("Category", selection: $category) {
                        ForEach(categories) { item in
                            Label(item.rawValue, systemImage: item.symbolName).tag(item)
                        }
                    }
                }
                TextField("Monthly limit in rupees", text: $amountText)
                    .keyboardType(.decimalPad)
                Text("Kharcha warns you at 80% of this limit and again when it is crossed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle(isEditing ? "Edit budget" : "New budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(limit == nil || categories.isEmpty)
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium])
        .storageErrorAlert()
    }

    private var limit: Decimal? {
        guard let value = MoneyFormat.parse(amountText), value > 0 else { return nil }
        return value
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if case .edit(let budget) = target {
            category = budget.category
            amountText = MoneyFormat.editable(budget.monthlyLimit)
        } else if let first = categories.first {
            category = first
        }
    }

    private func save() {
        guard let limit, categories.contains(category) else { return }
        switch target {
        case .new:
            context.insert(CategoryBudget(category: category, monthlyLimit: limit))
        case .edit(let budget):
            budget.monthlyLimit = limit
            budget.updatedAt = Date()
        }
        if PersistenceController.shared.save(context) { dismiss() }
    }
}
