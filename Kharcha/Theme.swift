import KharchaCore
import SwiftUI

enum KharchaColor {
    static let accent = Color("AccentColor")
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)

    static func category(_ category: SpendCategory) -> Color {
        switch category {
        case .foodDining: .orange
        case .groceries: .green
        case .transport: .blue
        case .shopping: .pink
        case .bills: .indigo
        case .entertainment: .purple
        case .health: .red
        case .travel: .teal
        case .education: .mint
        case .subscriptions: .brown
        case .transfers: .gray
        case .income: .green
        case .other: .secondary
        }
    }

    static func direction(_ direction: TransactionDirection) -> Color {
        switch direction {
        case .debit: .primary
        case .credit: .green
        case .refund: .blue
        }
    }

    static func budget(_ state: BudgetState) -> Color {
        switch state {
        case .onTrack: .green
        case .nearing: .orange
        case .exceeded: .red
        }
    }
}

enum MoneyFormat {
    private static let currencyFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "INR"
        formatter.locale = Locale(identifier: "en_IN")
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    private static let compactFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "INR"
        formatter.locale = Locale(identifier: "en_IN")
        formatter.maximumFractionDigits = 1
        formatter.minimumFractionDigits = 0
        return formatter
    }()

    static func string(_ value: Decimal) -> String {
        currencyFormatter.string(from: NSDecimalNumber(decimal: value)) ?? "₹\(value)"
    }

    static func signed(_ value: Decimal) -> String {
        let base = string(value)
        return value < 0 ? "-\(string(-value))" : base
    }

    /// Short form for chart labels, for example "₹12K".
    static func compact(_ value: Decimal) -> String {
        let amount = NSDecimalNumber(decimal: value).doubleValue
        let absolute = abs(amount)
        let symbol = "₹"
        let sign = amount < 0 ? "-" : ""
        switch absolute {
        case 1_00_00_000...:
            return "\(sign)\(symbol)\(trim(absolute / 1_00_00_000))Cr"
        case 1_00_000...:
            return "\(sign)\(symbol)\(trim(absolute / 1_00_000))L"
        case 1_000...:
            return "\(sign)\(symbol)\(trim(absolute / 1_000))K"
        default:
            return compactFormatter.string(from: NSNumber(value: amount)) ?? "\(sign)\(symbol)\(Int(absolute))"
        }
    }

    private static func trim(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() {
            return String(Int(rounded))
        }
        return String(format: "%.1f", rounded)
    }

    static func parse(_ text: String) -> Decimal? {
        let cleaned = text
            .replacingOccurrences(of: "₹", with: "")
            .replacingOccurrences(of: "Rs.", with: "")
            .replacingOccurrences(of: "Rs", with: "")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func editable(_ value: Decimal) -> String {
        guard value != 0 else { return "" }
        return NSDecimalNumber(decimal: value).stringValue
    }
}

enum MonthTitle {
    static func comparison(for summary: MonthSummary, calendar: Calendar = .current) -> String {
        let previous = calendar.date(byAdding: .month, value: -1, to: summary.monthStart) ?? summary.monthStart
        let name = previous.formatted(.dateTime.month(.wide))
        guard let fraction = summary.changeFraction else {
            if summary.spend == 0 {
                return "No spending recorded this month"
            }
            return "No spending in \(name)"
        }
        let percent = Int((abs(fraction) * 100).rounded())
        if percent == 0 {
            return "About the same as \(name)"
        }
        if fraction > 0 {
            return "\(percent)% more than \(name)"
        }
        return "\(percent)% less than \(name)"
    }
}

extension Decimal {
    var chartValue: Double {
        NSDecimalNumber(decimal: self).doubleValue
    }
}
