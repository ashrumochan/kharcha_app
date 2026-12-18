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
    var openAdd = false
}
