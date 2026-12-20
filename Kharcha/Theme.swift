import KharchaCore
import SwiftUI

enum KharchaColor {
    static let accent = Color("AccentColor")
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let heroStart = Color(red: 0.02, green: 0.39, blue: 0.35)
    static let heroEnd = Color(red: 0.01, green: 0.25, blue: 0.24)

    static var heroGradient: LinearGradient {
        LinearGradient(colors: [heroStart, heroEnd], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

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
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let leadingCurrency = #"(?i)^\s*(?:₹|rs\.?|inr)\s*"#
        let trailingCurrency = #"(?i)\s*(?:₹|rs\.?|inr)\s*$"#
        var negative = false
        var hasSign = false
        var changed = true
        while changed {
            changed = false
            let beforeCurrency = value
            value = value
                .replacingOccurrences(of: leadingCurrency, with: "", options: .regularExpression)
                .replacingOccurrences(of: trailingCurrency, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if value != beforeCurrency { changed = true }
            if let first = value.first, first == "-" || first == "+" {
                guard !hasSign else { return nil }
                hasSign = true
                if first == "-" { negative = true }
                value.removeFirst()
                value = value.trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
            }
        }
        guard value.range(of: #"^(?:(?:\d+|\d{1,3}(?:,\d{3})+|\d{1,2}(?:,\d{2})*,\d{3})(?:\.\d{0,2})?|\.\d{1,2})$"#,
                          options: .regularExpression) != nil else { return nil }
        let cleaned = value.replacingOccurrences(of: ",", with: "")
        guard cleaned.range(of: #"^(?:\d+(?:\.\d{0,2})?|\.\d{1,2})$"#, options: .regularExpression) != nil,
              let magnitude = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")),
              abs(magnitude) <= 1_000_000_000_000 else { return nil }
        return negative ? -magnitude : magnitude
    }

    static func editable(_ value: Decimal) -> String {
        guard value != 0 else { return "" }
        return NSDecimalNumber(decimal: value).stringValue
    }
}

enum MonthTitle {
    static func canAdvance(from date: Date, through latest: Date?, calendar: Calendar) -> Bool {
        guard let next = shifted(date, by: 1, calendar: calendar),
              let lastMonth = calendar.dateInterval(of: .month, for: max(Date(), latest ?? Date()))?.start else {
            return false
        }
        return next <= lastMonth
    }

    static func shifted(_ date: Date, by months: Int, calendar: Calendar) -> Date? {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start else { return nil }
        return calendar.date(byAdding: .month, value: months, to: start)
    }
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
