import XCTest
@testable import KharchaCore

final class CSVCodecTests: XCTestCase {
    private var calendar: Calendar!

    override func setUp() {
        super.setUp()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    }

    func testExportHeaderEscapingAndRoundTrip() throws {
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 14, minute: 35))!
        let entry = LedgerEntry(
            amount: Decimal(string: "1499.50")!,
            occurredAt: date,
            merchant: "Amazon",
            paymentMethod: "Card XX4421",
            notes: "Cable, \"fast\" charger\nsecond line",
            category: .shopping,
            direction: .refund,
            source: .share,
            rawAlertText: "Refund of Rs.1,499.50 from AMAZON"
        )
        let csv = CSVExporter.string(entries: [entry], calendar: calendar, timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertTrue(csv.hasPrefix(CSVExporter.header))
        XCTAssertTrue(csv.contains("\"Cable, \"\"fast\"\" charger\nsecond line\""))
        XCTAssertTrue(csv.contains("2026-12-18,14:35,Refund,1499.5,INR,Amazon,Shopping,Card XX4421"))

        let result = CSVImporter.parse(
            text: csv,
            calendar: calendar,
            rules: [:]
        )
        XCTAssertEqual(result.entries.count, 1)
        XCTAssertEqual(result.skippedRows, 0)
        let imported = try XCTUnwrap(result.entries.first)
        XCTAssertEqual(imported.amount, entry.amount)
        XCTAssertEqual(imported.occurredAt, entry.occurredAt)
        XCTAssertEqual(imported.merchant, "Amazon")
        XCTAssertEqual(imported.paymentMethod, "Card XX4421")
        XCTAssertEqual(imported.notes, entry.notes)
        XCTAssertEqual(imported.category, .shopping)
        XCTAssertEqual(imported.direction, .refund)
        XCTAssertEqual(imported.source, .csv)
    }

    func testBankCSVWithDebitCreditColumnsAndPreamble() {
        let csv = """
        Statement of Account
        Date,Narration,Withdrawal Amt.,Deposit Amt.,Closing Balance
        18/12/2026,"UPI-SWIGGY-swiggy@okhdfcbank-123456",250.00,,10000.00
        17/12/2026,"NEFT-RAHUL SHARMA-REF9988",,5000.00,10250.00
        16/12/2026,"POS 123456 BIGBASKET",1840.00,,15250.00
        15/12/2026,"Refund from AMAZON",,199.00,17090.00
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 4)
        XCTAssertEqual(result.skippedRows, 0)

        let byMerchant = Dictionary(uniqueKeysWithValues: result.entries.map { ($0.merchant, $0) })

        let swiggy = byMerchant["Swiggy"]
        XCTAssertEqual(swiggy?.amount, 250)
        XCTAssertEqual(swiggy?.direction, .debit)
        XCTAssertEqual(swiggy?.category, .foodDining)
        XCTAssertEqual(swiggy?.paymentMethod, "UPI")
        XCTAssertEqual(calendar.component(.day, from: swiggy?.occurredAt ?? Date()), 18)

        let rahul = byMerchant["Rahul Sharma"]
        XCTAssertEqual(rahul?.amount, 5000)
        XCTAssertEqual(rahul?.direction, .credit)
        XCTAssertEqual(rahul?.category, .income)

        let bigBasket = byMerchant["BigBasket"]
        XCTAssertEqual(bigBasket?.amount, 1840)
        XCTAssertEqual(bigBasket?.category, .groceries)
        XCTAssertEqual(bigBasket?.paymentMethod, "Card")

        let amazon = byMerchant["Amazon"]
        XCTAssertEqual(amazon?.amount, 199)
        XCTAssertEqual(amazon?.direction, .refund)
        XCTAssertEqual(amazon?.category, .shopping)
    }

    func testSingleAmountColumnWithTypeAndIndianAmounts() {
        let csv = """
        Txn Date,Description,Amount (INR),Type,Category,Payment Method,Notes
        18-12-2026,Swiggy,"-₹250.50",Debit,,UPI,Lunch
        17-12-2026,Employer,"1,00,000.00",Income,,NEFT,Salary
        16-12-2026,Corner Shop,"Rs 99",Debit,Misc,,
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 3)
        let swiggy = result.entries.first { $0.merchant == "Swiggy" }
        XCTAssertEqual(swiggy?.amount, Decimal(string: "250.5"))
        XCTAssertEqual(swiggy?.direction, .debit)
        XCTAssertEqual(swiggy?.category, .foodDining)
        XCTAssertEqual(swiggy?.notes, "Lunch")
        let income = result.entries.first { $0.merchant == "Employer" }
        XCTAssertEqual(income?.amount, 100_000)
        XCTAssertEqual(income?.direction, .credit)
        XCTAssertEqual(income?.category, .income)
        let misc = result.entries.first { $0.merchant == "Corner Shop" }
        XCTAssertEqual(misc?.amount, 99)
        XCTAssertEqual(misc?.category, .other)
    }

    func testSignedAmountsAndForeignCurrencies() {
        let csv = """
        Date,Description,Amount,Currency
        18/12/2026,Salary,50000,INR
        19/12/2026,Groceries,-500,INR
        20/12/2026,Foreign purchase,25,USD
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 2)
        XCTAssertEqual(result.skippedRows, 1)
        XCTAssertEqual(result.entries.first { $0.merchant == "Salary" }?.direction, .credit)
        XCTAssertEqual(result.entries.first { $0.merchant == "Groceries" }?.direction, .debit)
        XCTAssertTrue(result.warnings.contains { $0.contains("currency other than INR") })
    }

    func testExplicitDirectionOverridesSignedConvention() {
        let csv = """
        Date,Description,Amount,Type
        18/12/2026,Shop,-100,Debit
        19/12/2026,Employer,50000,Income
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.first { $0.merchant == "Shop" }?.direction, .debit)
        XCTAssertEqual(result.entries.first { $0.merchant == "Employer" }?.direction, .credit)
    }

    func testInvalidRowsDoNotDetermineSignedConvention() {
        let csv = "Date,Description,Amount\n18/12/2026,Shop,500\ninvalid,Typo,-1"
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.first?.direction, .debit)
        XCTAssertEqual(result.skippedRows, 1)
    }

    func testIndianDayFirstAndUSFallbackDates() {
        let csv = """
        Date,Description,Amount
        18/12/2026,Swiggy,100
        12/18/2026,Zomato,200
        01/02/2026,DMart,300
        18-Dec-26,Uber,400
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 4)
        let swiggy = result.entries.first { $0.merchant == "Swiggy" }
        XCTAssertEqual(components(of: swiggy?.occurredAt), [2026, 12, 18])
        let zomato = result.entries.first { $0.merchant == "Zomato" }
        XCTAssertEqual(components(of: zomato?.occurredAt), [2026, 12, 18])
        let dmart = result.entries.first { $0.merchant == "DMart" }
        XCTAssertEqual(components(of: dmart?.occurredAt), [2026, 2, 1])
        let uber = result.entries.first { $0.merchant == "Uber" }
        XCTAssertEqual(components(of: uber?.occurredAt), [2026, 12, 18])
    }

    func testSemicolonAndQuotedFieldsAndSkippedRows() {
        let csv = """
        Date;Description;Amount;Type
        18/12/2026;"Swiggy, Ltd";250;Debit
        not-a-date;Broken;100;Debit
        17/12/2026;Zomato;;Debit
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 1)
        XCTAssertEqual(result.entries.first?.merchant, "Swiggy, Ltd")
        XCTAssertEqual(result.totalRows, 3)
        XCTAssertEqual(result.skippedRows, 2)
        XCTAssertFalse(result.warnings.isEmpty)
    }

    func testEmptyAndUnrecognisedFilesReturnWarnings() {
        let empty = CSVImporter.parse(text: "  \n ", calendar: calendar)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertFalse(empty.warnings.isEmpty)

        let unknown = CSVImporter.parse(text: "foo,bar\n1,2", calendar: calendar)
        XCTAssertTrue(unknown.isEmpty)
        XCTAssertFalse(unknown.warnings.isEmpty)
    }

    func testExportPreservesOriginalAlertSourceAndTimestamp() throws {
        let date = Date(timeIntervalSince1970: 1_766_123_456.125)
        let entry = LedgerEntry(amount: 250, occurredAt: date, merchant: "My.Shop",
                                category: .shopping, direction: .debit, source: .share,
                                rawAlertText: "Rs 250 paid at My.Shop")
        let csv = CSVExporter.string(entries: [entry], calendar: calendar, timeZone: calendar.timeZone)
        let imported = try XCTUnwrap(CSVImporter.parse(text: csv, calendar: calendar).entries.first)
        XCTAssertEqual(imported.occurredAt, date)
        XCTAssertEqual(imported.merchant, "My.Shop")
        XCTAssertEqual(imported.rawAlertText, entry.rawAlertText)
        XCTAssertEqual(imported.originalSource, .share)
        XCTAssertEqual(imported.source, .csv)
    }

    func testDeclaredSeparatorAndMalformedAmounts() {
        let csv = "sep=;\nDate;Merchant;Amount\n18/12/2026;Shop;250\n17/12/2026;Other;12abc34"
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 1)
        XCTAssertEqual(result.skippedRows, 1)
        XCTAssertEqual(result.entries.first?.amount, 250)
    }

    func testUnclosedQuotedFieldIsReported() {
        let result = CSVImporter.parse(text: "Date,Merchant,Amount\n18/12/2026,\"Shop,250", calendar: calendar)
        XCTAssertTrue(result.entries.isEmpty)
        XCTAssertFalse(result.warnings.isEmpty)
    }

    func testAmountsWithCurrencyPrefixesAndSuffixesAreParsedCorrectly() {
        let csv = """
        Date,Merchant,Amount
        11/12/2026,Alpha,"Rs. 1,000.00"
        12/12/2026,Beta,Rs.500.00
        13/12/2026,Gamma,INR 750
        14/12/2026,Delta,500 Dr.
        15/12/2026,Epsilon,"1,000/-"
        16/12/2026,Zeta,"1,23,456.78"
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 6)
        let amounts = result.entries
            .sorted { $0.occurredAt < $1.occurredAt }
            .map(\.amount)
        XCTAssertEqual(amounts, [1000, Decimal(string: "500.00"), 750, 500, 1000, Decimal(string: "123456.78")])
    }

    func testAmountSuffixCrDrWithoutSpaceSetsDirection() {
        let csv = """
        Date,Merchant,Amount
        18/12/2026,Shop,500DR
        19/12/2026,Employer,1000CR
        20/12/2026,Cafe,200 Dr.
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        let ordered = result.entries.sorted { $0.occurredAt < $1.occurredAt }
        XCTAssertEqual(ordered.map(\.amount), [500, 1000, 200])
        XCTAssertEqual(ordered.map(\.direction), [.debit, .credit, .debit])
    }

    func testParenthesizedAndTrailingMinusAmountsAreExpenses() {
        let csv = """
        Date,Merchant,Amount
        18/12/2026,Shop,"(500)"
        19/12/2026,Cafe,500-
        20/12/2026,Salary,50000
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        let ordered = result.entries.sorted { $0.occurredAt < $1.occurredAt }
        XCTAssertEqual(ordered.map(\.amount), [500, 500, 50000])
        XCTAssertEqual(ordered.map(\.direction), [.debit, .debit, .credit])
    }

    func testSignedAmountsWithCurrencyAndDirectionLabels() {
        let csv = """
        Date,Merchant,Amount
        18/12/2026,Shop,"Rs. -500.00"
        19/12/2026,Cafe,"₹ -250.50"
        20/12/2026,Store,"(1,500) Dr."
        21/12/2026,Employer,"1,000/- CR"
        22/12/2026,Other,"1,000/- Dr."
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.count, 5)
        let ordered = result.entries.sorted { $0.occurredAt < $1.occurredAt }
        XCTAssertEqual(ordered.map(\.amount), [500, Decimal(string: "250.5"), 1500, 1000, 1000])
        XCTAssertEqual(ordered.map(\.direction), [.debit, .debit, .debit, .credit, .debit])
    }

    func testPaymentReceivedTypeIsCredit() {
        let csv = """
        Date,Merchant,Amount,Type
        18/12/2026,Customer,1000,Payment Received
        19/12/2026,Vendor,500,Payment
        20/12/2026,Bank,200,Credit Card Payment
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        let ordered = result.entries.sorted { $0.occurredAt < $1.occurredAt }
        XCTAssertEqual(ordered.map(\.amount), [1000, 500, 200])
        XCTAssertEqual(ordered.map(\.direction), [.credit, .debit, .debit])
    }

    func testTypeWhitespaceAndHeaderCurrencySuffixAreHandled() {
        let csv = """
        Date,Description,Transaction Amount (INR),Type
        18/12/2026,Customer,1000,Payment Received
        19/12/2026,Vendor,500,Credit   Card   Payment
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        let ordered = result.entries.sorted { $0.occurredAt < $1.occurredAt }
        XCTAssertEqual(ordered.map(\.amount), [1000, 500])
        XCTAssertEqual(ordered.map(\.direction), [.credit, .debit])
    }

    func testMemoFallbackExtractsMerchantFromPhrase() {
        let csv = """
        Date,Memo,Amount
        18/12/2026,Paid to Swiggy,500
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        XCTAssertEqual(result.entries.first?.merchant, "Swiggy")
        XCTAssertEqual(result.entries.first?.category, .foodDining)
    }

    func testLeadingAmountDirectionLabelsAreParsed() {
        let csv = """
        Date,Merchant,Amount
        18/12/2026,Shop,Dr. 500
        19/12/2026,Employer,"Cr. 1,000.50"
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        let ordered = result.entries.sorted { $0.occurredAt < $1.occurredAt }
        XCTAssertEqual(ordered.map(\.amount), [500, Decimal(string: "1000.50")])
        XCTAssertEqual(ordered.map(\.direction), [.debit, .credit])
    }

    func testTypeMarkersWithDotsAndRemainingAmountLabelsAreParsed() {
        let csv = """
        Date,Merchant,Amount,Type
        18/12/2026,Shop,"Dr. (500)",Dr.
        19/12/2026,Employer,"Cr. (1,000)",Cr.
        20/12/2026,Cafe,200,D
        21/12/2026,Bank,300,C
        """
        let result = CSVImporter.parse(text: csv, calendar: calendar)
        let ordered = result.entries.sorted { $0.occurredAt < $1.occurredAt }
        XCTAssertEqual(ordered.map(\.amount), [500, 1000, 200, 300])
        XCTAssertEqual(ordered.map(\.direction), [.debit, .credit, .debit, .credit])
    }

    private func components(of date: Date?) -> [Int] {
        guard let date else { return [] }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return [parts.year ?? 0, parts.month ?? 0, parts.day ?? 0]
    }
}
