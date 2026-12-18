import Foundation

public enum SampleData {
    public static func entries(reference: Date = Date(), calendar: Calendar = .current) -> [LedgerEntry] {
        func at(dayOffset: Int, hour: Int, minute: Int = 0) -> Date {
            let day = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: reference)) ?? reference
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }

        return [
            entry(486, at(dayOffset: -1, hour: 20, minute: 15), "Swiggy", "UPI", "Dinner", .foodDining, .debit),
            entry(220, at(dayOffset: -1, hour: 9, minute: 10), "Uber", "UPI", "Office ride", .transport, .debit),
            entry(1840, at(dayOffset: -2, hour: 11), "BigBasket", "Card XX4421", "Weekly groceries", .groceries, .debit),
            entry(649, at(dayOffset: -3, hour: 8), "Netflix", "Card XX4421", "Monthly plan", .subscriptions, .debit),
            entry(2310, at(dayOffset: -4, hour: 16), "BESCOM", "A/c XX9012", "Electricity bill", .bills, .debit),
            entry(1499, at(dayOffset: -5, hour: 19, minute: 40), "Amazon", "Card XX4421", "Household order", .shopping, .debit),
            entry(199, at(dayOffset: -5, hour: 12), "Amazon", "Card XX4421", "Partial refund", .shopping, .refund),
            entry(340, at(dayOffset: -6, hour: 18), "Apollo Pharmacy", "UPI", "Medicines", .health, .debit),
            entry(15000, at(dayOffset: -7, hour: 10), "Self transfer", "A/c XX9012", "Moved to savings", .transfers, .debit),
            entry(620, at(dayOffset: -8, hour: 21), "Zomato", "UPI", "Dinner", .foodDining, .debit),
            entry(119, at(dayOffset: -9, hour: 7), "Spotify", "UPI", "Family plan", .subscriptions, .debit),
            entry(85000, at(dayOffset: -10, hour: 9), "Salary", "A/c XX9012", "Monthly salary", .income, .credit),
            entry(2500, at(dayOffset: -11, hour: 8, minute: 30), "HPCL", "Card XX4421", "Fuel", .transport, .debit),
            entry(780, at(dayOffset: -12, hour: 19), "PVR", "UPI", "Tickets", .entertainment, .debit),
            entry(2199, at(dayOffset: -14, hour: 15), "Myntra", "Card XX4421", "Clothes", .shopping, .debit),
            entry(540, at(dayOffset: -15, hour: 13), "Blinkit", "UPI", "Groceries", .groceries, .debit),
            entry(399, at(dayOffset: -16, hour: 11), "Jio", "UPI", "Mobile recharge", .bills, .debit),
            entry(8600, at(dayOffset: -17, hour: 22), "MakeMyTrip", "Card XX4421", "Train tickets", .travel, .debit),
            entry(799, at(dayOffset: -20, hour: 17), "Udemy", "Card XX4421", "Course", .education, .debit),
            entry(350, at(dayOffset: -22, hour: 16, minute: 5), "Starbucks", "UPI", "Coffee", .foodDining, .debit),
            entry(180, at(dayOffset: -25, hour: 8, minute: 45), "Ola", "UPI", "Airport ride", .transport, .debit),
            entry(510, at(dayOffset: -28, hour: 20), "Swiggy", "UPI", "Dinner", .foodDining, .debit),
            entry(20000, at(dayOffset: -30, hour: 9), "House rent", "A/c XX9012", "Monthly rent", .bills, .debit),
            entry(2200, at(dayOffset: -32, hour: 12), "DMart", "Card XX4421", "Groceries", .groceries, .debit),
            entry(4500, at(dayOffset: -35, hour: 6), "Indigo", "Card XX4421", "Flight", .travel, .debit),
            entry(999, at(dayOffset: -38, hour: 14), "Flipkart", "UPI", "Cables", .shopping, .debit)
        ]
    }

    private static func entry(
        _ amount: Int,
        _ date: Date,
        _ merchant: String,
        _ payment: String,
        _ notes: String,
        _ category: SpendCategory,
        _ direction: TransactionDirection
    ) -> LedgerEntry {
        LedgerEntry(
            amount: Decimal(amount),
            occurredAt: date,
            merchant: merchant,
            paymentMethod: payment,
            notes: notes,
            category: category,
            direction: direction,
            source: .sample
        )
    }
}
