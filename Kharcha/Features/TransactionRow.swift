import KharchaCore
import SwiftUI

struct TransactionRow: View {
    let transaction: Transaction

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: transaction.category.symbolName)
                .font(.body)
                .foregroundStyle(KharchaColor.accent)
                .frame(width: 36, height: 36)
                .background(KharchaColor.accent.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.merchant)
                    .font(.body)
                Text(transaction.category.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(amountText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(amountColor)
                Text(transaction.occurredAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var amountText: String {
        switch transaction.direction {
        case .debit:
            MoneyFormat.string(transaction.amount)
        case .credit, .refund:
            "+" + MoneyFormat.string(transaction.amount)
        }
    }

    private var amountColor: Color {
        switch transaction.direction {
        case .debit:
            .primary
        case .credit, .refund:
            KharchaColor.accent
        }
    }
}
