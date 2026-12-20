import Foundation
import SwiftData

public enum TransactionDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case debit
    case credit
    case refund

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .debit: "Debit"
        case .credit: "Income"
        case .refund: "Refund"
        }
    }

    public var categories: [SpendCategory] {
        switch self {
        case .credit: [.income, .transfers]
        case .debit, .refund: SpendCategory.allCases.filter { $0 != .income }
        }
    }

    public func normalizedCategory(_ category: SpendCategory) -> SpendCategory {
        categories.contains(category) ? category : (self == .credit ? .income : .other)
    }
}

public enum TransactionSource: String, Codable, CaseIterable, Identifiable, Sendable {
    case manual
    case paste
    case share
    case automation
    case csv
    case sample

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .manual: "Manual"
        case .paste: "Pasted alert"
        case .share: "Share Sheet"
        case .automation: "Shortcut automation"
        case .csv: "CSV import"
        case .sample: "Sample"
        }
    }
}

public enum SpendCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case foodDining = "Food & Dining"
    case groceries = "Groceries"
    case transport = "Transport"
    case shopping = "Shopping"
    case bills = "Bills"
    case entertainment = "Entertainment"
    case health = "Health"
    case travel = "Travel"
    case education = "Education"
    case subscriptions = "Subscriptions"
    case transfers = "Transfers"
    case income = "Income"
    case other = "Other"

    public var id: String { rawValue }

    public var countsAsSpend: Bool {
        switch self {
        case .transfers, .income:
            false
        default:
            true
        }
    }

    /// Categories that can carry a monthly budget limit.
    public var supportsBudget: Bool { countsAsSpend }

    /// Recurring detection is limited to bills, subscriptions and uncategorised
    /// debits so everyday food or shopping orders are not flagged as bills.
    public var supportsRecurringDetection: Bool {
        switch self {
        case .subscriptions, .bills, .other:
            true
        default:
            false
        }
    }

    public static var budgetable: [SpendCategory] {
        allCases.filter { $0.supportsBudget }
    }

    public var symbolName: String {
        switch self {
        case .foodDining: "fork.knife"
        case .groceries: "basket"
        case .transport: "car"
        case .shopping: "bag"
        case .bills: "doc.text"
        case .entertainment: "ticket"
        case .health: "cross.case"
        case .travel: "airplane"
        case .education: "book"
        case .subscriptions: "repeat"
        case .transfers: "arrow.left.arrow.right"
        case .income: "arrow.down.circle"
        case .other: "circle.grid.2x2"
        }
    }
}

public enum DetectionConfidence: String, Codable, Sendable {
    case detected
    case assumed
    case missing

    public var title: String {
        switch self {
        case .detected: "Detected"
        case .assumed: "Assumed"
        case .missing: "Not found"
        }
    }
}

public struct LedgerEntry: Equatable, Sendable {
    public var amount: Decimal
    public var occurredAt: Date
    public var merchant: String
    public var paymentMethod: String
    public var notes: String
    public var category: SpendCategory
    public var direction: TransactionDirection
    public var source: TransactionSource
    public var rawAlertText: String?
    public var originalSource: TransactionSource?

    public init(
        amount: Decimal,
        occurredAt: Date,
        merchant: String,
        paymentMethod: String = "",
        notes: String = "",
        category: SpendCategory,
        direction: TransactionDirection,
        source: TransactionSource = .manual,
        rawAlertText: String? = nil,
        originalSource: TransactionSource? = nil
    ) {
        self.amount = amount
        self.occurredAt = occurredAt
        self.merchant = merchant
        self.paymentMethod = paymentMethod
        self.notes = notes
        self.category = direction.normalizedCategory(category)
        self.direction = direction
        self.source = source
        self.rawAlertText = rawAlertText
        self.originalSource = originalSource
    }
}

public struct TransactionDraft: Equatable, Sendable {
    public var amount: Decimal
    public var occurredAt: Date
    public var merchant: String
    public var paymentMethod: String
    public var notes: String
    public var category: SpendCategory
    public var direction: TransactionDirection
    public var rawText: String
    public var amountConfidence: DetectionConfidence
    public var dateConfidence: DetectionConfidence
    public var timeConfidence: DetectionConfidence
    public var merchantConfidence: DetectionConfidence
    public var paymentConfidence: DetectionConfidence
    public var directionConfidence: DetectionConfidence

    public init(
        amount: Decimal,
        occurredAt: Date,
        merchant: String,
        paymentMethod: String,
        notes: String = "",
        category: SpendCategory,
        direction: TransactionDirection,
        rawText: String,
        amountConfidence: DetectionConfidence,
        dateConfidence: DetectionConfidence,
        timeConfidence: DetectionConfidence,
        merchantConfidence: DetectionConfidence,
        paymentConfidence: DetectionConfidence,
        directionConfidence: DetectionConfidence
    ) {
        self.amount = amount
        self.occurredAt = occurredAt
        self.merchant = merchant
        self.paymentMethod = paymentMethod
        self.notes = notes
        self.category = category
        self.direction = direction
        self.rawText = rawText
        self.amountConfidence = amountConfidence
        self.dateConfidence = dateConfidence
        self.timeConfidence = timeConfidence
        self.merchantConfidence = merchantConfidence
        self.paymentConfidence = paymentConfidence
        self.directionConfidence = directionConfidence
    }
}

/// Every stored property has a default value so the model can also be mirrored
/// to CloudKit when the user opts in to iCloud sync.
@Model
public final class Transaction {
    public var id: UUID = UUID()
    public var amount: Decimal = 0
    public var occurredAt: Date = Date()
    public var merchant: String = ""
    public var paymentMethod: String = ""
    public var notes: String = ""
    public var categoryRaw: String = SpendCategory.other.rawValue
    public var directionRaw: String = TransactionDirection.debit.rawValue
    public var sourceRaw: String = TransactionSource.manual.rawValue
    public var rawAlertText: String?
    public var originalSourceRaw: String?
    public var createdAt: Date = Date()

    public init(
        id: UUID = UUID(),
        amount: Decimal,
        occurredAt: Date,
        merchant: String,
        paymentMethod: String = "",
        notes: String = "",
        category: SpendCategory,
        direction: TransactionDirection,
        source: TransactionSource,
        rawAlertText: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.amount = amount
        self.occurredAt = occurredAt
        self.merchant = merchant
        self.paymentMethod = paymentMethod
        self.notes = notes
        self.categoryRaw = category.rawValue
        self.directionRaw = direction.rawValue
        self.sourceRaw = source.rawValue
        self.rawAlertText = rawAlertText
        self.createdAt = createdAt
    }

    public convenience init(entry: LedgerEntry, createdAt: Date = Date()) {
        self.init(
            amount: entry.amount,
            occurredAt: entry.occurredAt,
            merchant: entry.merchant,
            paymentMethod: entry.paymentMethod,
            notes: entry.notes,
            category: entry.category,
            direction: entry.direction,
            source: entry.source,
            rawAlertText: entry.rawAlertText,
            createdAt: createdAt
        )
        self.originalSourceRaw = entry.originalSource?.rawValue
    }

    public var category: SpendCategory {
        get { direction.normalizedCategory(SpendCategory(rawValue: categoryRaw) ?? .other) }
        set { categoryRaw = direction.normalizedCategory(newValue).rawValue }
    }

    public var direction: TransactionDirection {
        get { TransactionDirection(rawValue: directionRaw) ?? .debit }
        set { directionRaw = newValue.rawValue }
    }

    public var source: TransactionSource {
        get { TransactionSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    public var ledgerEntry: LedgerEntry {
        LedgerEntry(
            amount: amount,
            occurredAt: occurredAt,
            merchant: merchant,
            paymentMethod: paymentMethod,
            notes: notes,
            category: direction.normalizedCategory(category),
            direction: direction,
            source: source,
            rawAlertText: rawAlertText,
            originalSource: originalSourceRaw.flatMap(TransactionSource.init(rawValue:))
        )
    }
}

@Model
public final class MerchantRule {
    public var merchantKey: String = ""
    public var categoryRaw: String = SpendCategory.other.rawValue
    public var updatedAt: Date = Date()

    public init(merchantKey: String, category: SpendCategory, updatedAt: Date = Date()) {
        self.merchantKey = merchantKey
        self.categoryRaw = category.rawValue
        self.updatedAt = updatedAt
    }

    public var category: SpendCategory {
        get { SpendCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
}

@Model
public final class CategoryBudget {
    public var id: UUID = UUID()
    public var categoryRaw: String = SpendCategory.other.rawValue
    public var monthlyLimit: Decimal = 0
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    public init(
        id: UUID = UUID(),
        category: SpendCategory,
        monthlyLimit: Decimal,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.categoryRaw = category.rawValue
        self.monthlyLimit = monthlyLimit
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var category: SpendCategory {
        get { SpendCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
}

@Model
public final class AppSettings {
    public var hasCompletedOnboarding: Bool = false
    public var currencyCode: String = "INR"
    public var didSeedSampleData: Bool = false

    public init(
        hasCompletedOnboarding: Bool = false,
        currencyCode: String = "INR",
        didSeedSampleData: Bool = false
    ) {
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.currencyCode = currencyCode
        self.didSeedSampleData = didSeedSampleData
    }
}
