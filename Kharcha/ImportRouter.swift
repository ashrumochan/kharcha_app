import KharchaCore
import SwiftUI

enum AppTab: Hashable {
    case dashboard
    case transactions
    case add
    case reports
    case settings
}

@Observable
final class ImportRouter {
    private var queue: [(text: String, source: TransactionSource)] = []
    private(set) var revision = UUID()
    var pendingAlert: String? { queue.first?.text }
    var pendingSource: TransactionSource { queue.first?.source ?? .paste }

    func pop() {
        if !queue.isEmpty { queue.removeFirst() }
    }

    func route(text: String, source: TransactionSource) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        queue.append((trimmed, source))
        revision = UUID()
    }
}
