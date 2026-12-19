import KharchaCore
import SwiftUI

struct TransactionRow: View {
    let transaction: Transaction
    var showTime = true

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transaction.category.symbolName)
                .font(.body)
                .foregroundStyle(KharchaColor.category(transaction.category))
                .frame(width: 36, height: 36)
                .background(KharchaColor.category(transaction.category).opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(displayMerchant)
                    .font(.body)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(KharchaColor.direction(transaction.direction))
                if showTime {
                    Text(transaction.occurredAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    private var displayMerchant: String {
        let trimmed = transaction.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Unknown merchant" : trimmed
    }

    private var subtitle: String {
        var parts = [transaction.category.rawValue]
        if !transaction.paymentMethod.isEmpty {
            parts.append(transaction.paymentMethod)
        }
        return parts.joined(separator: " · ")
    }

    private var amountText: String {
        switch transaction.direction {
        case .debit:
            MoneyFormat.string(transaction.amount)
        case .credit, .refund:
            "+" + MoneyFormat.string(transaction.amount)
        }
    }

    private var accessibilityText: String {
        let sign: String
        switch transaction.direction {
        case .debit: sign = "Spent"
        case .credit: sign = "Income"
        case .refund: sign = "Refund"
        }
        return "\(sign) \(MoneyFormat.string(transaction.amount)) at \(displayMerchant), \(transaction.category.rawValue)"
    }
}
