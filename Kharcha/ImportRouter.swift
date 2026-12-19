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
    var pendingAlert: String?
    var pendingSource: TransactionSource = .paste
    var openAdd = false

    func route(text: String, source: TransactionSource) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pendingAlert = trimmed
        pendingSource = source
        openAdd = true
    }
}
