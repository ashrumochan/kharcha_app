import Foundation

public enum CategoryEngine {
    public static func suggest(
        merchant: String,
        text: String,
        direction: TransactionDirection,
        rules: [String: SpendCategory] = [:]
    ) -> SpendCategory {
        let key = MerchantNormalizer.key(for: merchant)
        if !key.isEmpty, let remembered = rules[key] {
            return remembered
        }
        if direction == .credit {
            return .income
        }
        let haystack = (merchant + " " + text).lowercased()
        for (phrase, category) in keywords where matches(phrase, in: haystack) {
            return category
        }
        return .other
    }

    public static func keywordSuggestion(
        merchant: String,
        text: String,
        direction: TransactionDirection
    ) -> SpendCategory {
        suggest(merchant: merchant, text: text, direction: direction, rules: [:])
    }

    private static func matches(_ phrase: String, in text: String) -> Bool {
        if phrase.count <= 4 {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: phrase))\\b"
            return text.range(of: pattern, options: .regularExpression) != nil
        }
        return text.contains(phrase)
    }

    private static let keywords: [(String, SpendCategory)] = {
        let raw: [(String, SpendCategory)] = [
            ("amazon prime", .subscriptions),
            ("prime video", .subscriptions),
            ("make my trip", .travel),
            ("makemytrip", .travel),
            ("bigbasket", .groceries),
            ("big basket", .groceries),
            ("blinkit", .groceries),
            ("zepto", .groceries),
            ("dmart", .groceries),
            ("d-mart", .groceries),
            ("swiggy", .foodDining),
            ("zomato", .foodDining),
            ("starbucks", .foodDining),
            ("restaurant", .foodDining),
            ("cafe", .foodDining),
            ("uber", .transport),
            ("ola", .transport),
            ("rapido", .transport),
            ("metro", .transport),
            ("irctc", .travel),
            ("petrol", .transport),
            ("hpcl", .transport),
            ("iocl", .transport),
            ("bpcl", .transport),
            ("amazon", .shopping),
            ("flipkart", .shopping),
            ("myntra", .shopping),
            ("ajio", .shopping),
            ("electricity", .bills),
            ("bescom", .bills),
            ("airtel", .bills),
            ("jio", .bills),
            ("recharge", .bills),
            ("netflix", .subscriptions),
            ("spotify", .subscriptions),
            ("hotstar", .subscriptions),
            ("youtube", .subscriptions),
            ("bookmyshow", .entertainment),
            ("pvr", .entertainment),
            ("pharmacy", .health),
            ("apollo", .health),
            ("practo", .health),
            ("1mg", .health),
            ("air india", .travel),
            ("indigo", .travel),
            ("hotel", .travel),
            ("udemy", .education),
            ("unacademy", .education),
            ("school", .education),
            ("college", .education),
            ("tuition", .education),
            ("fees", .education),
            ("self transfer", .transfers),
            ("neft", .transfers),
            ("imps", .transfers),
            ("rent", .bills)
        ]
        return raw.sorted { $0.0.count > $1.0.count }
    }()
}
