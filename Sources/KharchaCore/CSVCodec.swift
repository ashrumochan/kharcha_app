import Foundation

private extension ISO8601DateFormatter {
    static let kharchaTimestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

// MARK: - Export

public enum CSVExporter {
    public static let header = "Date,Time,Type,Amount,Currency,Merchant,Category,Payment Method,Notes,Source,Original Alert,Timestamp"

    public static func string(
        entries: [LedgerEntry],
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.calendar = calendar
        timeFormatter.timeZone = timeZone
        timeFormatter.dateFormat = "HH:mm"

        let sorted = entries.sorted { $0.occurredAt > $1.occurredAt }
        var lines = [header]
        for entry in sorted {
            let fields: [String] = [
                formatter.string(from: entry.occurredAt),
                timeFormatter.string(from: entry.occurredAt),
                entry.direction.title,
                plainAmount(entry.amount),
                "INR",
                entry.merchant,
                entry.category.rawValue,
                entry.paymentMethod,
                entry.notes,
                (entry.originalSource ?? entry.source).title,
                entry.rawAlertText ?? "",
                ISO8601DateFormatter.kharchaTimestamp.string(from: entry.occurredAt)
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n")
    }

    public static func data(
        entries: [LedgerEntry],
        calendar: Calendar = .current,
        timeZone: TimeZone = .current
    ) -> Data {
        Data(string(entries: entries, calendar: calendar, timeZone: timeZone).utf8)
    }

    private static func plainAmount(_ value: Decimal) -> String {
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, 2, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }

    private static func escape(_ field: String) -> String {
        let needsQuotes = field.contains(",") || field.contains("\"") || field.contains("\n")
            || field.contains("\r") || field.hasPrefix(" ") || field.hasSuffix(" ")
        guard needsQuotes else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

// MARK: - Import

public struct CSVImportResult: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var entries: [LedgerEntry]
    public var totalRows: Int
    public var skippedRows: Int
    public var warnings: [String]

    public init(
        id: UUID = UUID(),
        entries: [LedgerEntry],
        totalRows: Int,
        skippedRows: Int,
        warnings: [String] = []
    ) {
        self.id = id
        self.entries = entries
        self.totalRows = totalRows
        self.skippedRows = skippedRows
        self.warnings = warnings
    }

    public var isEmpty: Bool { entries.isEmpty }
}

/// Flexible CSV importer for Kharcha exports and common Indian bank statements.
/// It accepts either a single Amount column or separate Debit/Credit columns,
/// and falls back to the categorisation engine when no category column exists.
public enum CSVImporter {
    public static func parse(
        data: Data,
        now: Date = Date(),
        calendar: Calendar = .current,
        rules: [String: SpendCategory] = [:]
    ) -> CSVImportResult {
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .isoLatin1) else {
            return CSVImportResult(
                entries: [],
                totalRows: 0,
                skippedRows: 0,
                warnings: ["The file could not be read as text."]
            )
        }
        return parse(text: text, now: now, calendar: calendar, rules: rules)
    }

    public static func parse(
        text: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        rules: [String: SpendCategory] = [:]
    ) -> CSVImportResult {
        var content = text.replacingOccurrences(of: "\u{FEFF}", with: "")
        content = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return CSVImportResult(
                entries: [],
                totalRows: 0,
                skippedRows: 0,
                warnings: ["The file is empty."]
            )
        }

        var declaredDelimiter: Character?
        if content.lowercased().hasPrefix("sep="), let newline = content.firstIndex(of: "\n") {
            let declaration = content[..<newline].dropFirst(4)
            if declaration.count == 1 { declaredDelimiter = declaration.first }
            content = String(content[content.index(after: newline)...])
        }
        let delimiter = declaredDelimiter ?? detectDelimiter(in: content)

        guard let rows = parseRows(content, delimiter: delimiter) else {
            return CSVImportResult(entries: [], totalRows: 0, skippedRows: 0, warnings: ["The CSV contains an unclosed quoted field."])
        }
        guard !rows.isEmpty else {
            return CSVImportResult(entries: [], totalRows: 0, skippedRows: 0, warnings: ["No rows were found."])
        }

        var headerIndex: Int?
        var columns: ColumnMap?
        for index in 0..<min(rows.count, 15) {
            let candidate = resolveColumns(rows[index])
            if candidate.date != nil,
               candidate.amount != nil || candidate.debit != nil || candidate.credit != nil,
               rows[index].count >= 2 {
                headerIndex = index
                columns = candidate
                break
            }
        }

        guard let headerIndex, let columns else {
            return CSVImportResult(
                entries: [],
                totalRows: max(rows.count - 1, 0),
                skippedRows: max(rows.count - 1, 0),
                warnings: [
                    "Could not find Date and Amount columns. Use headers such as Date, Description or Merchant, and Amount (or Debit and Credit)."
                ]
            )
        }

        let dataRows = rows.dropFirst(headerIndex + 1)
        // A negative untyped amount signals the common signed convention:
        // outflows are negative and inflows are positive.
        let usesSignedAmounts = columns.amount != nil && dataRows.contains { row in
            isINR(cell(row, columns.currency)) && cell(row, columns.type).isEmpty && cell(row, columns.debit).isEmpty
                && cell(row, columns.credit).isEmpty
                && (ISO8601DateFormatter.kharchaTimestamp.date(from: cell(row, columns.timestamp))
                    ?? parseDate(cell(row, columns.date), time: cell(row, columns.time), calendar: calendar)) != nil
                && amountDirection(cell(row, columns.amount)) == nil
                && (parseAmount(cell(row, columns.amount)) ?? 0) < 0
        }
        var entries: [LedgerEntry] = []
        var rowWarnings: [String] = []
        var skipped = 0
        var foreignCurrencyRows = 0
        var assumedDebitRows = 0

        for (offset, row) in dataRows.enumerated() {
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { continue }
            let rowNumber = headerIndex + offset + 2
            let currency = cell(row, columns.currency).lowercased()
            if !isINR(currency) {
                skipped += 1
                foreignCurrencyRows += 1
                continue
            }
            let dateRaw = cell(row, columns.date)
            let amountRaw = cell(row, columns.amount)
            let debitRaw = cell(row, columns.debit)
            let creditRaw = cell(row, columns.credit)

            let timestamp = ISO8601DateFormatter.kharchaTimestamp.date(from: cell(row, columns.timestamp))
            guard let date = timestamp ?? parseDate(dateRaw, time: cell(row, columns.time), calendar: calendar) else {
                skipped += 1
                if rowWarnings.count < 3 {
                    rowWarnings.append("Row \(rowNumber): skipped because the date could not be read.")
                }
                continue
            }

            let debitValue = parseAmount(debitRaw)
            let creditValue = parseAmount(creditRaw)
            let amountValue = parseAmount(amountRaw)
            let gross: Decimal
            var columnDirection: TransactionDirection?

            if let debitValue, debitValue != 0 {
                gross = abs(debitValue)
                columnDirection = .debit
            } else if let creditValue, creditValue != 0 {
                gross = abs(creditValue)
                columnDirection = .credit
            } else if let amountValue, amountValue != 0 {
                gross = abs(amountValue)
                columnDirection = amountDirection(amountRaw)
            } else {
                skipped += 1
                continue
            }

            guard gross > 0 else {
                skipped += 1
                continue
            }

            let typeRaw = cell(row, columns.type)
            let typeDirection = directionFromType(typeRaw)
            let rawMerchant = cell(row, columns.merchant)
            let notesRaw = cell(row, columns.notes)
            let narration = [rawMerchant, notesRaw].joined(separator: " ")
            let narrationSaysRefund = narration.range(
                of: #"\brefund\b"#,
                options: [.regularExpression, .caseInsensitive]
            ) != nil

            let direction: TransactionDirection
            if typeDirection == .refund || (narrationSaysRefund && columnDirection != .debit) {
                direction = .refund
            } else if let columnDirection {
                direction = columnDirection
            } else if let typeDirection {
                direction = typeDirection
            } else if usesSignedAmounts, let amountValue {
                direction = amountValue < 0 ? .debit : .credit
            } else {
                // No type column or suffix: single-amount rows default to debit.
                direction = .debit
                assumedDebitRows += 1
            }

            let isKharchaExport = columns.source != nil && columns.originalAlert != nil
            let merchant = isKharchaExport && !rawMerchant.isEmpty ? rawMerchant : extractMerchant(raw: rawMerchant, fallback: notesRaw)
            var notes = notesRaw
            if notes.isEmpty, !rawMerchant.isEmpty,
               MerchantNormalizer.key(for: rawMerchant) != MerchantNormalizer.key(for: merchant) {
                notes = rawMerchant
            }

            let categoryRaw = cell(row, columns.category)
            let explicitCategory = SpendCategory.allCases.first {
                $0.rawValue.caseInsensitiveCompare(categoryRaw) == .orderedSame
            }
            let category = explicitCategory ?? CategoryEngine.suggest(
                merchant: merchant == "Unknown" ? "" : merchant,
                text: [notes, rawMerchant].joined(separator: " "),
                direction: direction,
                rules: rules
            )

            var payment = cell(row, columns.payment)
            if payment.isEmpty {
                payment = inferPayment(from: [rawMerchant, notes, typeRaw].joined(separator: " "))
            }

            entries.append(
                LedgerEntry(
                    amount: gross,
                    occurredAt: date,
                    merchant: merchant,
                    paymentMethod: payment,
                    notes: notes,
                    category: category,
                    direction: direction,
                    source: .csv,
                    rawAlertText: cell(row, columns.originalAlert).nilIfEmpty,
                    originalSource: TransactionSource.allCases.first {
                        $0.title.caseInsensitiveCompare(cell(row, columns.source)) == .orderedSame
                            || $0.rawValue.caseInsensitiveCompare(cell(row, columns.source)) == .orderedSame
                    }
                )
            )
        }

        var warnings = rowWarnings
        if foreignCurrencyRows > 0 {
            warnings.append("Skipped \(foreignCurrencyRows) row(s) with a currency other than INR. Convert them to INR before importing.")
        }
        if usesSignedAmounts {
            warnings.append("Untyped amounts were interpreted as signed values: negative for expenses and positive for income.")
        }
        if assumedDebitRows > 0 {
            warnings.append("\(assumedDebitRows) row(s) had no direction. They were treated as expenses. Check these rows before importing.")
        }
        if skipped > 0 {
            let unreadable = skipped - foreignCurrencyRows
            if unreadable > 0 {
                warnings.append("Skipped \(unreadable) row\(unreadable == 1 ? "" : "s") without a readable date or amount.")
            }
        }
        return CSVImportResult(
            entries: entries.sorted { $0.occurredAt > $1.occurredAt },
            totalRows: dataRows.count,
            skippedRows: skipped,
            warnings: warnings
        )
    }

    // MARK: Column mapping

    private struct ColumnMap {
        var date: Int?
        var time: Int?
        var merchant: Int?
        var amount: Int?
        var currency: Int?
        var debit: Int?
        var credit: Int?
        var type: Int?
        var category: Int?
        var payment: Int?
        var notes: Int?
        var source: Int?
        var originalAlert: Int?
        var timestamp: Int?
    }

    private static func resolveColumns(_ row: [String]) -> ColumnMap {
        let headers = row.map(normalizeHeader)
        func find(_ aliases: [String]) -> Int? {
            for alias in aliases {
                let key = normalizeHeader(alias)
                if let index = headers.firstIndex(of: key) { return index }
            }
            return nil
        }
        return ColumnMap(
            date: find(["date", "transaction date", "txn date", "tran date", "value date", "posting date", "date time", "transaction date time", "trans date", "booking date", "date of transaction"]),
            time: find(["time", "transaction time", "txn time", "value time"]),
            merchant: find(["merchant", "merchant name", "payee", "payee name", "beneficiary", "description", "narration", "transaction description", "transaction details", "transaction remarks", "particulars", "remarks", "details", "name"]),
            amount: find(["amount", "transaction amount", "transaction amount inr", "txn amount", "txn amount inr", "amount inr", "amount rs", "transaction amt", "amt", "value"]),
            currency: find(["currency", "currency code", "ccy"]),
            debit: find(["debit", "debit amount", "debit amt", "debit amount inr", "debit inr", "withdrawal", "withdrawal amt", "withdrawal amount", "withdrawal amt inr", "withdrawal amount inr", "dr", "withdrawn", "money out", "outflow"]),
            credit: find(["credit", "credit amount", "credit amount inr", "credit amt", "credit inr", "deposit", "deposit amt", "deposit amount", "deposit amt inr", "deposit amount inr", "cr", "deposited", "money in", "inflow"]),
            type: find(["type", "transaction type", "txn type", "dr cr", "drcr", "debit credit", "debit credit indicator", "direction", "transaction kind"]),
            category: find(["category", "bucket"]),
            payment: find(["payment method", "payment", "account", "account payment method", "mode", "payment mode", "method", "instrument"]),
            notes: find(["notes", "note", "memo", "additional info", "additional information", "comments", "comment", "remarks", "details"]),
            source: find(["source"]),
            originalAlert: find(["original alert"]),
            timestamp: find(["timestamp"])
        )
    }

    private static func normalizeHeader(_ value: String) -> String {
        value.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cell(_ row: [String], _ index: Int?) -> String {
        guard let index, row.indices.contains(index) else { return "" }
        return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isINR(_ currency: String) -> Bool {
        let normalized = currency.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty || ["inr", "₹", "rs", "rs.", "rupee", "rupees", "indian rupee", "indian rupees"].contains(normalized)
    }

    // MARK: Parsing helpers

    private static func detectDelimiter(in text: String) -> Character {
        let sample = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(15).joined(separator: "\n")
        for delimiter: Character in [",", ";", "\t", "|"] {
            if let rows = parseRows(sample, delimiter: delimiter), rows.contains(where: { row in
                let columns = resolveColumns(row)
                return columns.date != nil && (columns.amount != nil || columns.debit != nil || columns.credit != nil)
            }) { return delimiter }
        }
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        var best: Character = ","
        var bestCount = 0
        for candidate: Character in [",", ";", "\t", "|"] {
            let count = firstLine.filter { $0 == candidate }.count
            if count > bestCount {
                bestCount = count
                best = candidate
            }
        }
        return best
    }

    private static func parseRows(_ text: String, delimiter: Character) -> [[String]]? {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if inQuotes {
                if character == "\"" {
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = next
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"" && field.isEmpty {
                inQuotes = true
            } else if character == delimiter {
                row.append(field)
                field = ""
            } else if character == "\n" {
                row.append(field)
                field = ""
                rows.append(row)
                row = []
            } else {
                field.append(character)
            }
            index = text.index(after: index)
        }
        guard !inQuotes else { return nil }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.filter { row in
            row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    private static func directionFromType(_ raw: String) -> TransactionDirection? {
        let lower = raw.lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return nil }
        if lower.contains("refund") || lower.contains("reversal") { return .refund }
        // Some statements write markers as "Dr." / "Cr." or "D" / "C".
        let marker = lower.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        // "Credit card payment" is an expense; other credit wording is income.
        if lower.contains("credit card") || marker == "dr" || marker == "d"
            || lower.contains("debit") || lower.contains("withdraw")
            || lower.contains("expense") || lower.contains("spent")
            || lower.contains("purchase") {
            return .debit
        }
        if lower.contains("credit") || lower.contains("income") || lower.contains("deposit")
            || lower.contains("received") || lower.contains("inflow")
            || marker == "cr" || marker == "c" {
            return .credit
        }
        if lower.contains("payment") { return .debit }
        return nil
    }

    private static func amountDirection(_ raw: String) -> TransactionDirection? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.range(of: #"(?i)(?:^\s*cr\.?\s*|\s*cr\.?\s*$)"#, options: .regularExpression) != nil {
            return .credit
        }
        if value.range(of: #"(?i)(?:^\s*dr\.?\s*|\s*dr\.?\s*$)"#, options: .regularExpression) != nil {
            return .debit
        }
        return nil
    }

    private static func parseAmount(_ raw: String) -> Decimal? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        // Drop leading direction labels such as "Dr. 500" and trailing
        // direction/currency labels such as "500 Dr." or "750 INR".
        value = value
            .replacingOccurrences(
                of: #"(?i)^\s*(?:cr|dr)\.?\s*(?=[+-]?(?:₹|rs\.?|inr|\(|\d))"#,
                with: "",
                options: .regularExpression
            )
            .replacingOccurrences(of: #"(?i)\s*(?:cr|dr|inr)\.?\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var negative = false
        if value.hasPrefix("("), value.hasSuffix(")") {
            negative = true
            value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Peel a sign and currency label in either order: "-₹500", "₹-500",
        // "Rs. -500".
        let leadingCurrency = #"(?i)^\s*(?:₹|rs\.?|inr)\s*"#
        var changed = true
        while changed {
            changed = false
            if value.hasPrefix("-") {
                negative = true
                value.removeFirst()
                changed = true
            } else if value.hasPrefix("+") {
                value.removeFirst()
                changed = true
            }
            let stripped = value
                .replacingOccurrences(of: leadingCurrency, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if stripped != value {
                value = stripped
                changed = true
            }
        }
        if value.hasPrefix("("), value.hasSuffix(")") {
            negative = true
            value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if value.hasSuffix("/-") {
            value.removeLast(2)
        } else if value.hasSuffix("-") {
            negative = true
            value.removeLast()
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)

        let pattern = #"^(?:\d+|\d{1,3}(?:,\d{3})+|\d{1,2}(?:,\d{2})*,\d{3})(?:\.\d{1,2})?$"#
        guard value.range(of: pattern, options: .regularExpression) != nil else { return nil }
        let numeric = value.replacingOccurrences(of: ",", with: "")
        guard numeric.contains(where: \.isNumber),
              let number = Decimal(string: numeric, locale: Locale(identifier: "en_US_POSIX")) else {
            return nil
        }
        return negative ? -number : number
    }

    private static func parseDate(_ raw: String, time timeRaw: String, calendar: Calendar) -> Date? {
        let value = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        let timeFromDate = extractTime(from: value)
        let time = timeFromDate ?? extractTime(from: timeRaw) ?? (hour: 12, minute: 0, second: 0)

        var year: Int?
        var month: Int?
        var day: Int?

        if let groups = firstGroups(#"\b(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})\b"#, in: value) {
            year = Int(groups[0])
            month = Int(groups[1])
            day = Int(groups[2])
        } else if let groups = firstGroups(#"\b(\d{1,2})(?:st|nd|rd|th)?[\s.,/-]*(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*[\s,./-]*(\d{2,4})\b"#, in: value) {
            day = Int(groups[0])
            month = monthNumber(groups[1])
            year = expandYear(Int(groups[2]))
        } else if let groups = firstGroups(#"\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*[\s.-]+(\d{1,2})(?:st|nd|rd|th)?[\s,.-]+(\d{2,4})\b"#, in: value) {
            month = monthNumber(groups[0])
            day = Int(groups[1])
            year = expandYear(Int(groups[2]))
        } else if let groups = firstGroups(#"\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b"#, in: value) {
            let first = Int(groups[0])
            let second = Int(groups[1])
            let expanded = expandYear(Int(groups[2]))
            if let first, let second, let expanded,
               let candidate = makeDate(year: expanded, month: second, day: first, time: time, calendar: calendar) {
                return candidate
            }
            year = expanded
            month = first
            day = second
        } else if let groups = firstGroups(#"\b(20\d{2})(\d{2})(\d{2})\b"#, in: value) {
            year = Int(groups[0])
            month = Int(groups[1])
            day = Int(groups[2])
        }

        guard let year, let month, let day else { return nil }
        return makeDate(year: year, month: month, day: day, time: time, calendar: calendar)
    }

    private static func makeDate(
        year: Int,
        month: Int,
        day: Int,
        time: (hour: Int, minute: Int, second: Int),
        calendar: Calendar
    ) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = time.hour
        components.minute = time.minute
        components.second = time.second
        guard let date = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return date
    }

    private static func extractTime(from text: String) -> (hour: Int, minute: Int, second: Int)? {
        guard !text.isEmpty else { return nil }
        if let groups = firstGroups(#"\b(0?[1-9]|1[0-2]):([0-5]\d)(?::([0-5]\d))?\s*([ap])\.?m\.?\b"#, in: text) {
            guard var hour = Int(groups[0]), let minute = Int(groups[1]) else { return nil }
            let second = Int(groups[2]) ?? 0
            let marker = groups[3].lowercased()
            if marker == "p", hour < 12 { hour += 12 }
            if marker == "a", hour == 12 { hour = 0 }
            return (hour, minute, second)
        }
        if let groups = firstGroups(#"\b([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?\b"#, in: text) {
            guard let hour = Int(groups[0]), let minute = Int(groups[1]) else { return nil }
            return (hour, minute, Int(groups[2]) ?? 0)
        }
        return nil
    }

    private static func expandYear(_ year: Int?) -> Int? {
        guard let year else { return nil }
        return year < 100 ? 2000 + year : year
    }

    private static func monthNumber(_ name: String) -> Int? {
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let prefix = name.lowercased().prefix(3)
        return months.firstIndex(of: String(prefix)).map { $0 + 1 }
    }

    private static func firstGroups(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1 else { return nil }
        return (1..<match.numberOfRanges).map { index in
            let groupRange = match.range(at: index)
            guard groupRange.location != NSNotFound else { return "" }
            return ns.substring(with: groupRange)
        }
    }

    // MARK: Merchant cleanup

    private static let narrationStopwords: Set<String> = [
        "upi", "neft", "imps", "rtgs", "pos", "atm", "ach", "nach", "bbps", "ecs", "p2m", "p2a",
        "pmt", "txn", "payment", "payments", "paid", "sent", "received", "transfer", "transferred",
        "to", "from", "by", "ref", "refno", "reference", "txnid", "utrid", "id", "mobile", "mob",
        "netbanking", "net", "banking", "wallet", "charge", "charges", "fee", "fees", "dr", "cr",
        "debit", "credit", "card", "account", "ac", "unknown", "na", "null", "value", "date",
        "info", "txnid", "utr", "pay", "through", "via", "using", "refund", "cashback",
        "transfer to", "paid to", "sent to"
    ]

    private static func extractMerchant(raw: String, fallback: String) -> String {
        let rawTrimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTrimmed.isEmpty else {
            if let name = usableMerchant(fallback) { return name }
            if let strippedFallback = usableMerchant(stripNarrationAffixes(fallback)) { return strippedFallback }
            return "Unknown"
        }

        let lower = rawTrimmed.lowercased()
        let startsWithBankToken = lower.range(
            of: #"^(?:upi|neft|imps|rtgs|pos|atm|ach|nach|bbps|ecs|p2m|p2a|pmt|txn)[\s:/\-]"#,
            options: .regularExpression
        ) != nil

        let segments: [String]
        if rawTrimmed.contains("/") || rawTrimmed.contains("|") || rawTrimmed.contains("\\") || startsWithBankToken {
            let splitPattern = startsWithBankToken ? #"[/|\\\-:*]+"# : #"[/|\\*]+"#
            segments = rawTrimmed
                .replacingOccurrences(of: splitPattern, with: "\u{1F}", options: .regularExpression)
                .components(separatedBy: "\u{1F}")
        } else {
            segments = [rawTrimmed]
        }

        let candidates = segments.compactMap { usableMerchant($0) }
        if let best = candidates.max(by: { quality($0) < quality($1) }) {
            return best
        }

        // No useful segment (for example "POS 123456 AMAZON RETAIL").
        let stripped = stripNarrationAffixes(rawTrimmed)
        if let name = usableMerchant(stripped) {
            return name
        }
        if let fallbackName = usableMerchant(fallback) {
            return fallbackName
        }
        if let strippedFallback = usableMerchant(stripNarrationAffixes(fallback)) {
            return strippedFallback
        }
        return "Unknown"
    }

    private static func usableMerchant(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-\u{1F}"))
        guard !value.isEmpty else { return nil }
        let name = MerchantNormalizer.displayName(from: value)
        let lower = name.lowercased()
        guard lower.count >= 2, !narrationStopwords.contains(lower) else { return nil }
        guard lower.rangeOfCharacter(from: .letters) != nil else { return nil }
        // Reject reference numbers and heavily numeric narration fragments.
        let digits = lower.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.count
        let letters = lower.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letters >= 2, digits <= 2, digits <= letters else { return nil }
        if let first = lower.split(separator: " ").first, narrationStopwords.contains(String(first)) {
            return nil
        }
        return name
    }

    private static func quality(_ name: String) -> Int {
        let letters = name.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        return letters + (name.contains(" ") ? 2 : 0)
    }

    private static func stripNarrationAffixes(_ raw: String) -> String {
        var value = raw
        let phrases = [
            #"^(?:paid\s+to|sent\s+to|received\s+from|transferred\s+to|transfer\s+to|payment\s+to|money\s+sent\s+to|upi\s+payment|upi\s+txn|pos\s+payment|refund\s+(?:from|for|of)|cashback\s+(?:from|for|of))\b[\s:\-]*"#
        ]
        for _ in 0..<3 {
            let before = value
            for pattern in phrases {
                value = value.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
            }
            var tokens = value.split(separator: " ").map(String.init)
            while let first = tokens.first {
                let lower = first.lowercased()
                let isJunk = narrationStopwords.contains(lower) || usableMerchant(first) == nil
                if isJunk {
                    tokens.removeFirst()
                } else {
                    break
                }
            }
            while let last = tokens.last {
                let lower = last.lowercased()
                let isJunk = narrationStopwords.contains(lower) || usableMerchant(last) == nil
                if isJunk {
                    tokens.removeLast()
                } else {
                    break
                }
            }
            value = tokens.joined(separator: " ")
            if value == before { break }
        }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-"))
    }

    private static func inferPayment(from text: String) -> String {
        let lower = text.lowercased()
        if lower.range(of: #"\bupi\b"#, options: .regularExpression) != nil { return "UPI" }
        if lower.range(of: #"\bneft\b"#, options: .regularExpression) != nil { return "NEFT" }
        if lower.range(of: #"\bimps\b"#, options: .regularExpression) != nil { return "IMPS" }
        if lower.range(of: #"\brtgs\b"#, options: .regularExpression) != nil { return "RTGS" }
        if lower.range(of: #"\batm\b"#, options: .regularExpression) != nil { return "ATM" }
        if lower.range(of: #"\b(pos|card)\b"#, options: .regularExpression) != nil { return "Card" }
        return ""
    }
}
