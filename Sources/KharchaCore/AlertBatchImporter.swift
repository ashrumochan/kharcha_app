import Foundation

/// Splits shared or pasted text that contains several bank/UPI alerts into
/// individual message candidates. Messages forwarded from Messages are often
/// separated by line breaks (or blank lines); a single alert can itself wrap
/// across lines, so only lines that start a transaction are treated as new
/// message boundaries.
public enum AlertBatchSplitter {
    private static let amountPattern = #"(?:₹|rs\.?\s*|inr\.?\s*)\d|\b\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?\b|\b\d+\.\d{2}\b"#
    private static let activityPattern = #"\b(?:debited|credited|spent|paid|sent|charged|withdrawn|deposited|refunded|reversed|deducted|received|purchased|purchase|transferred|used|transaction)\b"#

    public static func split(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }

        let compact = normalized.replacingOccurrences(
            of: #"\n[ \t]*\n+"#,
            with: "\n\n",
            options: .regularExpression
        )
        let paragraphs = compact.components(separatedBy: "\n\n")
        return paragraphs.flatMap(splitParagraph).filter { !$0.isEmpty }
    }

    private static func splitParagraph(_ paragraph: String) -> [String] {
        let lines = paragraph
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return [] }
        if lines.count == 1 { return lines }

        let starts = lines.map(isAlertStart)
        // A normal multi-line alert usually has only one line with both an
        // amount and a transaction verb; keep its continuation lines together.
        guard starts.filter({ $0 }).count > 1 else {
            return [lines.joined(separator: " ")]
        }

        var messages: [String] = []
        var current: [String] = []
        for (line, startsAlert) in zip(lines, starts) {
            if startsAlert && !current.isEmpty {
                messages.append(current.joined(separator: " "))
                current = []
            }
            current.append(line)
        }
        if !current.isEmpty {
            messages.append(current.joined(separator: " "))
        }
        return messages
    }

    private static func isAlertStart(_ line: String) -> Bool {
        let lower = line.lowercased()
        let hasAmount = lower.range(of: amountPattern, options: .regularExpression) != nil
        let hasActivity = lower.range(of: activityPattern, options: .regularExpression) != nil
        return hasAmount && hasActivity
    }
}

public enum AlertBatchStatus: String, Equatable, Sendable {
    case ready
    case duplicate
    case ignored
}

public struct AlertBatchItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public var status: AlertBatchStatus
    public var entry: LedgerEntry?
    public var reason: String

    public init(
        id: UUID = UUID(),
        text: String,
        status: AlertBatchStatus,
        entry: LedgerEntry? = nil,
        reason: String = ""
    ) {
        self.id = id
        self.text = text
        self.status = status
        self.entry = entry
        self.reason = reason
    }
}

/// Runs the strict auto-logging policy over a batch of shared or pasted alerts.
/// Ready entries are collected in order and de-duplicated against existing
/// transactions and earlier items in the same batch.
public enum AlertBatchImporter {
    public static func prepare(
        texts: [String],
        now: Date = Date(),
        calendar: Calendar = .current,
        rules: [String: SpendCategory] = [:],
        existing: [LedgerEntry] = [],
        source: TransactionSource = .share
    ) -> [AlertBatchItem] {
        var items: [AlertBatchItem] = []
        var seen = existing
        for raw in texts {
            for message in AlertBatchSplitter.split(raw) {
                let result = AlertAutoLogger.prepare(
                    text: message,
                    now: now,
                    calendar: calendar,
                    rules: rules,
                    existing: seen
                )
                switch result.status {
                case .ready:
                    guard var entry = result.entry else {
                        items.append(AlertBatchItem(text: message, status: .ignored, reason: "Nothing was recorded."))
                        continue
                    }
                    entry.source = source
                    seen.append(entry)
                    items.append(AlertBatchItem(text: message, status: .ready, entry: entry))
                case .duplicate:
                    items.append(AlertBatchItem(text: message, status: .duplicate, reason: result.reason))
                case .ignored:
                    items.append(AlertBatchItem(text: message, status: .ignored, reason: result.reason))
                }
            }
        }
        return items
    }
}
