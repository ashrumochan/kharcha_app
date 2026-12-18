import Foundation

public enum MerchantNormalizer {
    public static func key(for merchant: String) -> String {
        var value = stripHandle(merchant).lowercased()
        value = value.replacingOccurrences(of: "[._-]+", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: "[^a-z0-9 ]", with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func displayName(from raw: String) -> String {
        let stripped = stripHandle(raw)
            .replacingOccurrences(of: "[._-]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return "" }
        return stripped.split(separator: " ").map(titleWord).joined(separator: " ")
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
}
