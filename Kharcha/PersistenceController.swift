import Foundation
import KharchaCore
import SwiftData
import Observation
import SwiftUI

enum PreferenceKey {
    static let iCloudSync = "icloudSyncEnabled"
    static let appLock = "appLockEnabled"
}

enum AppCapabilities {
    /// CloudKit requires a paid Apple Developer Program membership and the
    /// iCloud/CloudKit entitlements. The default project is local-only so it
    /// can be signed with a free Personal Team. See README to enable sync.
    static let iCloudSync = false
}

/// Owns the SwiftData container. iCloud sync is strictly opt-in; the preference
/// is read at launch and mirrored to CloudKit only if the user enabled it.
@MainActor
@Observable
final class PersistenceController {
    let container: ModelContainer
    let usedCloudKit: Bool
    let startupMessage: String?
    private(set) var isTemporary = false
    var saveError: String?

    static let shared = PersistenceController()

    private init() {
        let wantsCloud = AppCapabilities.iCloudSync
            && UserDefaults.standard.bool(forKey: PreferenceKey.iCloudSync)
        if wantsCloud {
            do {
                container = try KharchaStore.makeContainer(cloudKit: true)
                usedCloudKit = true
                startupMessage = nil
                return
            } catch {
                // Fall back to the local store rather than failing to launch.
                if let fallback = try? KharchaStore.makeContainer() {
                    container = fallback
                    startupMessage = "iCloud sync could not start, so Kharcha opened your on-device data. Check that you are signed in to iCloud and try again."
                } else {
                    container = Self.makeEmergencyContainer()
                    isTemporary = true
                    startupMessage = "Your saved database could not be opened. Saving is unavailable until storage is restored."
                }
                usedCloudKit = false
                return
            }
        }
        do {
            container = try KharchaStore.makeContainer()
            usedCloudKit = false
            startupMessage = nil
        } catch {
            container = Self.makeEmergencyContainer()
            isTemporary = true
            usedCloudKit = false
            startupMessage = "Your saved database could not be opened. Saving is unavailable until storage is restored."
        }
    }

    private static func makeEmergencyContainer() -> ModelContainer {
        do {
            return try KharchaStore.makeContainer(inMemory: true)
        } catch {
            fatalError("Kharcha could not create an in-memory store: \(error)")
        }
    }

    @discardableResult
    func perform(_ context: ModelContext, changes: () throws -> Void) -> Bool {
        do {
            try changes()
            return save(context)
        } catch {
            context.rollback()
            saveError = "Changes could not be saved. \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    func save(_ context: ModelContext) -> Bool {
        guard !isTemporary else {
            context.rollback()
            saveError = "Your saved database could not be opened. Changes cannot be saved until storage is restored."
            return false
        }
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            saveError = "Changes could not be saved. \(error.localizedDescription)"
            return false
        }
    }
}

private struct StorageErrorAlert: ViewModifier {
    @State private var storage = PersistenceController.shared

    func body(content: Content) -> some View {
        content.alert("Could not save", isPresented: Binding(
            get: { storage.saveError != nil },
            set: { if !$0 { storage.saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(storage.saveError ?? "")
        }
    }
}

extension View {
    func storageErrorAlert() -> some View { modifier(StorageErrorAlert()) }
}
