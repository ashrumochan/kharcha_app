import Foundation

/// Hands text from the Share Extension to the main app through the shared
/// App Group container. Nothing leaves the device.
public enum SharedImportStore {
    public static let appGroupID = "group.com.kharcha.app"
    private static let pendingKey = "pendingSharedImportText"
    private static let timestampKey = "pendingSharedImportTimestamp"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }

    public static func save(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        defaults.set(trimmed, forKey: pendingKey)
        defaults.set(Date().timeIntervalSince1970, forKey: timestampKey)
    }

    public static func peek() -> String? {
        guard let text = defaults.string(forKey: pendingKey),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    /// Returns the pending text (if any) and clears it so it is imported once.
    public static func consume() -> String? {
        let text = peek()
        clear()
        return text
    }

    public static func clear() {
        defaults.removeObject(forKey: pendingKey)
        defaults.removeObject(forKey: timestampKey)
    }
}
