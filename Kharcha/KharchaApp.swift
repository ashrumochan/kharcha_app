import KharchaCore
import SwiftData
import SwiftUI

@main
struct KharchaApp: App {
    private let persistence = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-review") {
                ReviewScreen().modelContainer(PreviewSupport.container)
            } else {
                RootView(startupMessage: persistence.startupMessage)
                    .modelContainer(persistence.container)
            }
            #else
            RootView(startupMessage: persistence.startupMessage)
                .modelContainer(persistence.container)
            #endif
        }
    }
}
