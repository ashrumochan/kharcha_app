import Foundation

/// Deterministic demo data anchored to the reference date. It always includes
/// current-month spending, a previous month for comparison, and several
/// months of subscriptions/bills so recurring detection has something to find.
public enum SampleData {
    public static func entries(reference: Date = Date(), calendar: Calendar = .current) -> [LedgerEntry] {
        let today = calendar.startOfDay(for: reference)
        guard let monthStart = calendar.dateInterval(of: .month, for: today)?.start else { return [] }
        let dayOfMonth = calendar.component(.day, from: today)

        func makeDate(monthStart: Date, day: Int, hour: Int, minute: Int) -> Date? {
            var components = calendar.dateComponents([.year, .month], from: monthStart)
            components.day = day
            components.hour = hour
            components.minute = minute
            components.second = 0
            guard let date = calendar.date(from: components) else { return nil }
            return date > reference ? nil : date
        }

        /// A day in the current month, clamped so it is never in the future.
        func thisMonth(daysAgo: Int, hour: Int, minute: Int = 0) -> Date {
            let day = max(1, dayOfMonth - max(0, daysAgo))
            return makeDate(monthStart: monthStart, day: day, hour: hour, minute: minute) ?? today
        }

        func month(_ monthsAgo: Int, day: Int, hour: Int, minute: Int = 0) -> Date? {
            guard let start = calendar.date(byAdding: .month, value: -monthsAgo, to: monthStart),
                  let range = calendar.range(of: .day, in: .month, for: start) else { return nil }
            let clamped = min(max(1, day), range.count)
            return makeDate(monthStart: start, day: clamped, hour: hour, minute: minute)
        }

        func sample(
            _ amount: Decimal,
            _ date: Date,
            _ merchant: String,
            _ payment: String,
            _ notes: String,
            _ category: SpendCategory,
            _ direction: TransactionDirection = .debit
        ) -> LedgerEntry {
            LedgerEntry(
                amount: amount,
                occurredAt: date,
                merchant: merchant,
                paymentMethod: payment,
                notes: notes,
                category: category,
                direction: direction,
                source: .sample
            )
        }

        /// Adds a monthly series for the current month (if its day has arrived)
        /// and the previous `monthsBack` months.
        func recurring(
            _ amount: Decimal,
            monthsBack: Int,
            day: Int,
            hour: Int,
            minute: Int = 0,
            merchant: String,
            payment: String,
            notes: String,
            category: SpendCategory
        ) -> [LedgerEntry] {
            (0...monthsBack).compactMap { monthsAgo in
                guard let date = month(monthsAgo, day: day, hour: hour, minute: minute) else { return nil }
                return sample(amount, date, merchant, payment, notes, category)
            }
        }

        /// Like `recurring`, but with a different amount for each month (newest first).
        func recurringVariants(
            _ amounts: [Decimal],
            day: Int,
            hour: Int,
            minute: Int = 0,
            merchant: String,
            payment: String,
            notes: String,
            category: SpendCategory
        ) -> [LedgerEntry] {
            amounts.enumerated().compactMap { monthsAgo, amount in
                guard let date = month(monthsAgo, day: day, hour: hour, minute: minute) else { return nil }
                return sample(amount, date, merchant, payment, notes, category)
            }
        }

        var items: [LedgerEntry] = []

        // MARK: Recurring subscriptions and bills
        items += recurring(649, monthsBack: 3, day: 16, hour: 8, merchant: "Netflix", payment: "Card XX4421", notes: "Monthly plan", category: .subscriptions)
        items += recurring(119, monthsBack: 2, day: 9, hour: 7, merchant: "Spotify", payment: "UPI", notes: "Family plan", category: .subscriptions)
        items += recurring(20_000, monthsBack: 2, day: 2, hour: 9, merchant: "House rent", payment: "A/c XX9012", notes: "Monthly rent", category: .bills)
        items += recurring(399, monthsBack: 2, day: 12, hour: 11, merchant: "Jio", payment: "UPI", notes: "Mobile recharge", category: .bills)
        items += recurringVariants([2_310, 2_180, 2_050], day: 5, hour: 16, merchant: "BESCOM", payment: "A/c XX9012", notes: "Electricity bill", category: .bills)

        // MARK: Current month — one-off spending
        items += [
            sample(486, thisMonth(daysAgo: 1, hour: 20, minute: 15), "Swiggy", "UPI", "Dinner", .foodDining),
            sample(220, thisMonth(daysAgo: 1, hour: 9, minute: 10), "Uber", "UPI", "Office ride", .transport),
            sample(1_840, thisMonth(daysAgo: 3, hour: 11), "BigBasket", "Card XX4421", "Weekly groceries", .groceries),
            sample(1_499, thisMonth(daysAgo: 5, hour: 19, minute: 40), "Amazon", "Card XX4421", "Household order", .shopping),
            sample(199, thisMonth(daysAgo: 2, hour: 12), "Amazon", "Card XX4421", "Partial refund", .shopping, .refund),
            sample(340, thisMonth(daysAgo: 6, hour: 18), "Apollo Pharmacy", "UPI", "Medicines", .health),
            sample(15_000, thisMonth(daysAgo: 7, hour: 10), "Self transfer", "A/c XX9012", "Moved to savings", .transfers),
            sample(620, thisMonth(daysAgo: 8, hour: 21), "Zomato", "UPI", "Dinner", .foodDining),
            sample(180, thisMonth(daysAgo: 9, hour: 8, minute: 45), "Ola", "UPI", "Airport ride", .transport),
            sample(780, thisMonth(daysAgo: 10, hour: 19), "PVR", "UPI", "Tickets", .entertainment),
            sample(2_199, thisMonth(daysAgo: 12, hour: 15), "Myntra", "Card XX4421", "Clothes", .shopping),
            sample(540, thisMonth(daysAgo: 14, hour: 13), "Blinkit", "UPI", "Groceries", .groceries),
            sample(85_000, thisMonth(daysAgo: 15, hour: 9), "Salary", "A/c XX9012", "Monthly salary", .income, .credit),
            sample(2_500, thisMonth(daysAgo: 16, hour: 8, minute: 30), "HPCL", "Card XX4421", "Fuel", .transport),
            sample(350, thisMonth(daysAgo: 17, hour: 16, minute: 5), "Starbucks", "UPI", "Coffee", .foodDining),
            sample(8_600, thisMonth(daysAgo: 17, hour: 22), "MakeMyTrip", "Card XX4421", "Train tickets", .travel),
            sample(799, thisMonth(daysAgo: 18, hour: 17), "Udemy", "Card XX4421", "Course", .education)
        ]

        // MARK: Previous month — gives the dashboard a meaningful comparison
        if let date = month(1, day: 24, hour: 12) {
            items.append(sample(2_200, date, "DMart", "Card XX4421", "Groceries", .groceries))
        }
        if let date = month(1, day: 21, hour: 6) {
            items.append(sample(4_500, date, "IndiGo", "Card XX4421", "Flight", .travel))
        }
        if let date = month(1, day: 20, hour: 20) {
            items.append(sample(510, date, "Swiggy", "UPI", "Dinner", .foodDining))
        }
        if let date = month(1, day: 18, hour: 14) {
            items.append(sample(999, date, "Flipkart", "UPI", "Cables", .shopping))
        }
        if let date = month(1, day: 14, hour: 21) {
            items.append(sample(420, date, "Zomato", "UPI", "Dinner", .foodDining))
        }
        if let date = month(1, day: 12, hour: 9) {
            items.append(sample(310, date, "Uber", "UPI", "Office ride", .transport))
        }
        if let date = month(1, day: 10, hour: 18) {
            items.append(sample(1_650, date, "BigBasket", "Card XX4421", "Groceries", .groceries))
        }
        if let date = month(1, day: 8, hour: 19) {
            items.append(sample(640, date, "PVR", "UPI", "Tickets", .entertainment))
        }
        if let date = month(1, day: 6, hour: 11) {
            items.append(sample(275, date, "Apollo Pharmacy", "UPI", "Medicines", .health))
        }

        // MARK: Two months ago — fills out the six-month trend chart
        if let date = month(2, day: 22, hour: 20) {
            items.append(sample(380, date, "Swiggy", "UPI", "Dinner", .foodDining))
        }
        if let date = month(2, day: 20, hour: 12) {
            items.append(sample(2_000, date, "DMart", "Card XX4421", "Groceries", .groceries))
        }
        if let date = month(2, day: 15, hour: 6) {
            items.append(sample(5_200, date, "IndiGo", "Card XX4421", "Flight", .travel))
        }
        if let date = month(2, day: 9, hour: 14) {
            items.append(sample(1_299, date, "Flipkart", "UPI", "Headphones", .shopping))
        }

        // MARK: Three months ago — a little history for the trend chart
        if let date = month(3, day: 23, hour: 21) {
            items.append(sample(450, date, "Zomato", "UPI", "Dinner", .foodDining))
        }
        if let date = month(3, day: 17, hour: 11) {
            items.append(sample(2_400, date, "Reliance Fresh", "Card XX4421", "Groceries", .groceries))
        }
        if let date = month(3, day: 11, hour: 18) {
            items.append(sample(1_899, date, "Myntra", "Card XX4421", "Jacket", .shopping))
        }

        return items
    }
}
