import Foundation

public enum CategoryEngine {
    /// Picks a category using remembered merchant corrections first, then a
    /// weighted keyword match. Merchant matches get a small bonus so a known
    /// merchant beats boilerplate words such as "sent to" in an alert.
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

        let merchantHaystack = normalized(merchant)
        let haystack = normalized([merchant, text].joined(separator: " "))
        guard !haystack.isEmpty else { return .other }

        var best: (category: SpendCategory, score: Int)?
        for (phrase, category) in keywords where matches(phrase, in: haystack) {
            let merchantBonus = !merchantHaystack.isEmpty && matches(phrase, in: merchantHaystack) ? 5 : 0
            let score = phrase.count + merchantBonus
            if best == nil || score > best!.score {
                best = (category, score)
            }
        }
        return best?.category ?? .other
    }

    public static func keywordSuggestion(
        merchant: String,
        text: String,
        direction: TransactionDirection
    ) -> SpendCategory {
        suggest(merchant: merchant, text: text, direction: direction, rules: [:])
    }

    private static func normalized(_ value: String) -> String {
        value.lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ phrase: String, in text: String) -> Bool {
        if phrase.count <= 4 {
            let escaped = NSRegularExpression.escapedPattern(for: phrase)
            let pattern = "(?<![a-z0-9])\(escaped)(?![a-z0-9])"
            return text.range(of: pattern, options: .regularExpression) != nil
        }
        return text.contains(phrase)
    }

    /// Ordered roughly by priority. Longer phrases win, and ties keep this order.
    private static let keywords: [(String, SpendCategory)] = [
        // Subscriptions (placed before shopping/food so "Amazon Prime" wins over "Amazon")
        ("amazon prime", .subscriptions),
        ("prime video", .subscriptions),
        ("prime membership", .subscriptions),
        ("netflix", .subscriptions),
        ("spotify", .subscriptions),
        ("hotstar", .subscriptions),
        ("disney+", .subscriptions),
        ("disney plus", .subscriptions),
        ("jiocinema", .subscriptions),
        ("jio cinema", .subscriptions),
        ("sonyliv", .subscriptions),
        ("sony liv", .subscriptions),
        ("zee5", .subscriptions),
        ("youtube premium", .subscriptions),
        ("youtube music", .subscriptions),
        ("google one", .subscriptions),
        ("icloud", .subscriptions),
        ("apple music", .subscriptions),
        ("apple tv", .subscriptions),
        ("app store", .subscriptions),
        ("apple.com/bill", .subscriptions),
        ("chatgpt", .subscriptions),
        ("openai", .subscriptions),
        ("claude", .subscriptions),
        ("anthropic", .subscriptions),
        ("gemini advanced", .subscriptions),
        ("adobe", .subscriptions),
        ("microsoft 365", .subscriptions),
        ("canva", .subscriptions),
        ("notion", .subscriptions),
        ("linkedin premium", .subscriptions),
        ("github", .subscriptions),
        ("dropbox", .subscriptions),
        ("audible", .subscriptions),
        ("kindle unlimited", .subscriptions),
        ("membership", .subscriptions),
        ("subscription", .subscriptions),
        ("monthly plan", .subscriptions),
        ("annual plan", .subscriptions),
        ("auto renew", .subscriptions),
        ("renewal", .subscriptions),

        // Bills & utilities
        ("electricity", .bills),
        ("power bill", .bills),
        ("bescom", .bills),
        ("mseb", .bills),
        ("tata power", .bills),
        ("adani electricity", .bills),
        ("bses", .bills),
        ("broadband", .bills),
        ("internet bill", .bills),
        ("wifi bill", .bills),
        ("gas bill", .bills),
        ("piped gas", .bills),
        ("indane", .bills),
        ("hp gas", .bills),
        ("bharat gas", .bills),
        ("water bill", .bills),
        ("house rent", .bills),
        ("rent", .bills),
        ("landlord", .bills),
        ("maintenance", .bills),
        ("society", .bills),
        ("property tax", .bills),
        ("lic premium", .bills),
        ("insurance premium", .bills),
        ("policy premium", .bills),
        ("insurance", .bills),
        ("postpaid", .bills),
        ("recharge", .bills),
        ("dth", .bills),
        ("tata play", .bills),
        ("dish tv", .bills),
        ("sun direct", .bills),
        ("airtel", .bills),
        ("jio", .bills),
        ("vodafone", .bills),
        ("bsnl", .bills),
        ("emi", .bills),
        ("loan", .bills),
        ("bill payment", .bills),
        ("utility", .bills),
        ("municipal", .bills),
        ("bill", .bills),
        ("lic", .bills),

        // Food & Dining
        ("swiggy", .foodDining),
        ("zomato", .foodDining),
        ("dominos", .foodDining),
        ("domino's", .foodDining),
        ("pizza", .foodDining),
        ("burger", .foodDining),
        ("kfc", .foodDining),
        ("mcdonald", .foodDining),
        ("starbucks", .foodDining),
        ("cafe", .foodDining),
        ("coffee", .foodDining),
        ("restaurant", .foodDining),
        ("bakery", .foodDining),
        ("biryani", .foodDining),
        ("dhaba", .foodDining),
        ("eatery", .foodDining),
        ("food court", .foodDining),
        ("haldiram", .foodDining),
        ("chaayos", .foodDining),
        ("chai point", .foodDining),
        ("barbeque", .foodDining),
        ("wow momo", .foodDining),
        ("faasos", .foodDining),
        ("eatfit", .foodDining),
        ("box8", .foodDining),
        ("freshmenu", .foodDining),
        ("canteen", .foodDining),
        ("dining", .foodDining),

        // Groceries
        ("bigbasket", .groceries),
        ("big basket", .groceries),
        ("blinkit", .groceries),
        ("zepto", .groceries),
        ("instamart", .groceries),
        ("dmart", .groceries),
        ("d-mart", .groceries),
        ("d mart", .groceries),
        ("jiomart", .groceries),
        ("grofers", .groceries),
        ("more supermarket", .groceries),
        ("more retail", .groceries),
        ("reliance fresh", .groceries),
        ("reliance smart", .groceries),
        ("spencer", .groceries),
        ("nature's basket", .groceries),
        ("country delight", .groceries),
        ("milk basket", .groceries),
        ("licious", .groceries),
        ("groceries", .groceries),
        ("grocery", .groceries),
        ("kirana", .groceries),
        ("supermarket", .groceries),
        ("super market", .groceries),
        ("vegetables", .groceries),
        ("fruits", .groceries),

        // Transport
        ("uber", .transport),
        ("ola", .transport),
        ("rapido", .transport),
        ("namma yatri", .transport),
        ("metro", .transport),
        ("petrol", .transport),
        ("diesel", .transport),
        ("fuel", .transport),
        ("hpcl", .transport),
        ("iocl", .transport),
        ("bpcl", .transport),
        ("indian oil", .transport),
        ("bharat petroleum", .transport),
        ("hindustan petroleum", .transport),
        ("shell", .transport),
        ("fastag", .transport),
        ("toll", .transport),
        ("parking", .transport),
        ("redbus", .transport),
        ("abhibus", .transport),
        ("ksrtc", .transport),
        ("bmtc", .transport),
        ("cab", .transport),
        ("auto ride", .transport),
        ("car wash", .transport),
        ("ev charging", .transport),

        // Shopping
        ("amazon", .shopping),
        ("flipkart", .shopping),
        ("myntra", .shopping),
        ("ajio", .shopping),
        ("meesho", .shopping),
        ("nykaa", .shopping),
        ("tatacliq", .shopping),
        ("tata cliq", .shopping),
        ("croma", .shopping),
        ("reliance digital", .shopping),
        ("reliance trends", .shopping),
        ("decathlon", .shopping),
        ("ikea", .shopping),
        ("lifestyle", .shopping),
        ("shoppers stop", .shopping),
        ("westside", .shopping),
        ("pantaloons", .shopping),
        ("zara", .shopping),
        ("h&m", .shopping),
        ("snapdeal", .shopping),
        ("firstcry", .shopping),
        ("pepperfry", .shopping),
        ("tanishq", .shopping),
        ("caratlane", .shopping),
        ("electronics", .shopping),
        ("furniture", .shopping),
        ("clothing", .shopping),
        ("apparel", .shopping),
        ("footwear", .shopping),

        // Entertainment
        ("bookmyshow", .entertainment),
        ("book my show", .entertainment),
        ("pvr", .entertainment),
        ("inox", .entertainment),
        ("cinepolis", .entertainment),
        ("carnival cinemas", .entertainment),
        ("movie", .entertainment),
        ("cinema", .entertainment),
        ("theatre", .entertainment),
        ("concert", .entertainment),
        ("gaming", .entertainment),
        ("playstation", .entertainment),
        ("xbox", .entertainment),
        ("nintendo", .entertainment),
        ("steam games", .entertainment),
        ("amusement", .entertainment),
        ("water park", .entertainment),
        ("event ticket", .entertainment),

        // Health
        ("pharmacy", .health),
        ("apollo pharmacy", .health),
        ("apollo", .health),
        ("practo", .health),
        ("tata 1mg", .health),
        ("1mg", .health),
        ("netmeds", .health),
        ("pharmeasy", .health),
        ("medplus", .health),
        ("hospital", .health),
        ("clinic", .health),
        ("doctor", .health),
        ("diagnostic", .health),
        ("pathology", .health),
        ("path lab", .health),
        ("lab test", .health),
        ("cult.fit", .health),
        ("cultfit", .health),
        ("gym", .health),
        ("fitness", .health),
        ("dental", .health),
        ("optical", .health),
        ("lenskart", .health),
        ("medicines", .health),
        ("medicine", .health),
        ("medical", .health),
        ("health", .health),
        ("chemist", .health),

        // Travel
        ("makemytrip", .travel),
        ("make my trip", .travel),
        ("yatra", .travel),
        ("cleartrip", .travel),
        ("easemytrip", .travel),
        ("ixigo", .travel),
        ("goibibo", .travel),
        ("irctc", .travel),
        ("air india", .travel),
        ("indigo", .travel),
        ("spicejet", .travel),
        ("akasa", .travel),
        ("vistara", .travel),
        ("emirates", .travel),
        ("qatar airways", .travel),
        ("flight", .travel),
        ("airline", .travel),
        ("airways", .travel),
        ("hotel", .travel),
        ("resort", .travel),
        ("oyo", .travel),
        ("airbnb", .travel),
        ("booking.com", .travel),
        ("agoda", .travel),
        ("trivago", .travel),
        ("holiday", .travel),
        ("tour package", .travel),
        ("visa fee", .travel),
        ("passport", .travel),
        ("train ticket", .travel),
        ("travel", .travel),

        // Education
        ("udemy", .education),
        ("coursera", .education),
        ("unacademy", .education),
        ("byju", .education),
        ("byju's", .education),
        ("vedantu", .education),
        ("physicswallah", .education),
        ("school", .education),
        ("college", .education),
        ("university", .education),
        ("tuition", .education),
        ("fees", .education),
        ("course", .education),
        ("exam", .education),
        ("coaching", .education),
        ("library", .education),
        ("stationery", .education),
        ("books", .education),
        ("admission", .education),
        ("semester", .education),

        // Transfers
        ("self transfer", .transfers),
        ("own account", .transfers),
        ("wallet load", .transfers),
        ("add money", .transfers),
        ("credit card payment", .transfers),
        ("cc payment", .transfers),
        ("money transfer", .transfers),
        ("fund transfer", .transfers),
        ("transfer to", .transfers),
        ("sent to", .transfers),
        ("sent", .transfers),
        ("neft", .transfers),
        ("imps", .transfers),
        ("rtgs", .transfers)
    ]
}
