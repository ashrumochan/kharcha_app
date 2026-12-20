import Foundation

/// Each share has its own file so consecutive shares cannot overwrite one another.
public enum SharedImportStore {
    public static let appGroupID = "group.com.ashrumochan.kharcha"

    private static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent("PendingImports", isDirectory: true)
    }

    @discardableResult
    public static func save(text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let directory else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = String(format: "%020.0f", Date().timeIntervalSince1970 * 1_000_000)
            let file = directory.appendingPathComponent("\(name)-\(UUID().uuidString).txt")
            try Data(trimmed.utf8).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    public static func consume() -> String? {
        let previous = UserDefaults(suiteName: appGroupID)
        let legacy = previous?.string(forKey: "pendingSharedImportText")
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter({ $0.pathExtension == "txt" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) else {
            return consumeLegacy(legacy, defaults: previous)
        }
        for file in files {
            guard let text = try? String(contentsOf: file, encoding: .utf8), !text.isEmpty else {
                // Do not keep retrying an unreadable or empty hand-off file.
                try? FileManager.default.removeItem(at: file)
                continue
            }
            guard (try? FileManager.default.removeItem(at: file)) != nil else { continue }
            return text
        }
        return consumeLegacy(legacy, defaults: previous)
    }

    private static func consumeLegacy(_ text: String?, defaults: UserDefaults?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        defaults?.removeObject(forKey: "pendingSharedImportText")
        defaults?.removeObject(forKey: "pendingSharedImportTimestamp")
        return text
    }
}
