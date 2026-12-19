import KharchaCore
import SwiftData
import SwiftUI

@main
struct KharchaApp: App {
    private let persistence = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            RootView(startupMessage: persistence.startupMessage)
        }
        .modelContainer(persistence.container)
    }
}
