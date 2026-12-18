import KharchaCore
import SwiftData
import SwiftUI

@main
struct KharchaApp: App {
    private let container: ModelContainer

    init() {
        do {
            container = try KharchaStore.makeContainer()
        } catch {
            fatalError("Kharcha could not open its local store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}
