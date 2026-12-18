import KharchaCore
import SwiftUI

enum KharchaColor {
    static let accent = Color("AccentColor")
    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

enum MoneyFormat {
    static func string(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "INR"
        formatter.locale = Locale(identifier: "en_IN")
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "₹\(value)"
    }

    static func parse(_ text: String) -> Decimal? {
        let cleaned = text
            .replacingOccurrences(of: "₹", with: "")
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
                return "No spending yet this month"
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
