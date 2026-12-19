import Foundation

public enum MerchantNormalizer {
    /// A stable, lowercased key used to remember category corrections.
    public static func key(for merchant: String) -> String {
        var value = stripHandle(merchant).lowercased()
        value = value.replacingOccurrences(of: "[._-]+", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: #"[^\p{L}\p{M}\p{N} ]"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func displayName(from raw: String) -> String {
        let stripped = stripHandle(raw)
            .replacingOccurrences(of: "[._-]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return "" }
        var value = stripped
        if let canonical = canonicalNames[stripped.lowercased()] {
            value = canonical
        } else {
            value = stripped.split(separator: " ").map(titleWord).joined(separator: " ")
        }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " .,"))
    }

    private static func stripHandle(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: " .,"))
        if let at = value.firstIndex(of: "@") {
            value = String(value[..<at])
        }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " .,"))
    }

    private static func titleWord(_ part: Substring) -> String {
        let word = String(part)
        guard let first = word.first else { return word }
        return first.uppercased() + word.dropFirst().lowercased()
    }

    /// Preserves the familiar casing of well-known Indian merchants and acronyms.
    private static let canonicalNames: [String: String] = [
        "swiggy": "Swiggy",
        "zomato": "Zomato",
        "blinkit": "Blinkit",
        "zepto": "Zepto",
        "bigbasket": "BigBasket",
        "big basket": "BigBasket",
        "dmart": "DMart",
        "d mart": "DMart",
        "makemytrip": "MakeMyTrip",
        "make my trip": "MakeMyTrip",
        "bookmyshow": "BookMyShow",
        "book my show": "BookMyShow",
        "paytm": "Paytm",
        "phonepe": "PhonePe",
        "gpay": "GPay",
        "google pay": "Google Pay",
        "amazon": "Amazon",
        "amazon prime": "Amazon Prime",
        "flipkart": "Flipkart",
        "myntra": "Myntra",
        "nykaa": "Nykaa",
        "meesho": "Meesho",
        "netflix": "Netflix",
        "spotify": "Spotify",
        "hotstar": "Hotstar",
        "jiocinema": "JioCinema",
        "sonyliv": "SonyLIV",
        "zee5": "ZEE5",
        "youtube": "YouTube",
        "airtel": "Airtel",
        "jio": "Jio",
        "bsnl": "BSNL",
        "uber": "Uber",
        "ola": "Ola",
        "rapido": "Rapido",
        "irctc": "IRCTC",
        "indigo": "IndiGo",
        "air india": "Air India",
        "hpcl": "HPCL",
        "iocl": "IOCL",
        "bpcl": "BPCL",
        "bescom": "BESCOM",
        "mseb": "MSEB",
        "tata power": "Tata Power",
        "apollo": "Apollo",
        "apollo pharmacy": "Apollo Pharmacy",
        "pharmeasy": "PharmEasy",
        "netmeds": "Netmeds",
        "practo": "Practo",
        "lenskart": "Lenskart",
        "cultfit": "cult.fit",
        "cult.fit": "cult.fit",
        "udemy": "Udemy",
        "unacademy": "Unacademy",
        "coursera": "Coursera",
        "byjus": "BYJU'S",
        "byju's": "BYJU'S",
        "physicswallah": "PhysicsWallah",
        "starbucks": "Starbucks",
        "dominos": "Domino's",
        "domino's": "Domino's",
        "kfc": "KFC",
        "mcdonalds": "McDonald's",
        "mcdonald's": "McDonald's",
        "haldirams": "Haldiram's",
        "ikea": "IKEA",
        "decathlon": "Decathlon",
        "croma": "Croma",
        "oyo": "OYO",
        "airbnb": "Airbnb",
        "sbi": "SBI",
        "hdfc": "HDFC",
        "icici": "ICICI",
        "axis": "Axis",
        "kotak": "Kotak",
        "lic": "LIC"
    ]
}
