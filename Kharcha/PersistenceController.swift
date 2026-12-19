import Foundation
import KharchaCore
import SwiftData

enum PreferenceKey {
    static let iCloudSync = "icloudSyncEnabled"
    static let appLock = "appLockEnabled"
}

/// Owns the SwiftData container. iCloud sync is strictly opt-in; the preference
/// is read at launch and mirrored to CloudKit only if the user enabled it.
@MainActor
final class PersistenceController {
    let container: ModelContainer
    let usedCloudKit: Bool
    let startupMessage: String?

    static let shared = PersistenceController()

    private init() {
        let wantsCloud = UserDefaults.standard.bool(forKey: PreferenceKey.iCloudSync)
        if wantsCloud {
            do {
                container = try KharchaStore.makeContainer(cloudKit: true)
                usedCloudKit = true
                startupMessage = nil
                return
            } catch {
                // Fall back to the local store rather than failing to launch.
                let fallback = (try? KharchaStore.makeContainer()) ?? Self.makeEmergencyContainer()
                container = fallback
                usedCloudKit = false
                startupMessage = "iCloud sync could not start, so Kharcha opened your on-device data. Check that you are signed in to iCloud and try again."
                return
            }
        }
        do {
            container = try KharchaStore.makeContainer()
            usedCloudKit = false
            startupMessage = nil
        } catch {
            container = Self.makeEmergencyContainer()
            usedCloudKit = false
            startupMessage = "The saved database could not be opened. Kharcha started with temporary storage for this session."
        }
    }

    private static func makeEmergencyContainer() -> ModelContainer {
        do {
            return try KharchaStore.makeContainer(inMemory: true)
        } catch {
            fatalError("Kharcha could not create an in-memory store: \(error)")
        }
    }

    func prepare() {
        KharchaStore.prepare(context: container.mainContext, seedSamples: !usedCloudKit)
    }
}
