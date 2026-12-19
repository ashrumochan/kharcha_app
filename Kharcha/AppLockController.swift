import Foundation
import LocalAuthentication
import SwiftUI

/// Optional Face ID / Touch ID / passcode lock. The setting is stored in
/// UserDefaults; this device's passcode is the fallback when biometrics are
/// unavailable.
@MainActor
@Observable
final class AppLockController {
    var isLocked: Bool
    var isAuthenticating = false
    var message: String?
    private var backgroundedAt: Date?

    init() {
        let enabled = UserDefaults.standard.bool(forKey: PreferenceKey.appLock)
        isLocked = enabled
    }

    var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: PreferenceKey.appLock)
    }

    static var biometricType: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }

    static var biometryTitle: String {
        switch biometricType {
        case .faceID: "Face ID"
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        default: "Passcode"
        }
    }

    static var canUseDeviceAuthentication: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    func enable() async -> Bool {
        let success = await authenticate(reason: "Confirm it is you to turn on the app lock.")
        if success {
            UserDefaults.standard.set(true, forKey: PreferenceKey.appLock)
            isLocked = false
        }
        return success
    }

    func disable() async -> Bool {
        let success = await authenticate(reason: "Confirm it is you to turn off the app lock.")
        if success {
            UserDefaults.standard.set(false, forKey: PreferenceKey.appLock)
            isLocked = false
        }
        return success
    }

    func unlock() async {
        let success = await authenticate(reason: "Unlock Kharcha to see your transactions.")
        if success {
            isLocked = false
            message = nil
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        guard isEnabled else { return }
        switch phase {
        case .background:
            backgroundedAt = Date()
        case .active:
            if let backgroundedAt, Date().timeIntervalSince(backgroundedAt) >= 30 {
                isLocked = true
            }
            backgroundedAt = nil
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    private func authenticate(reason: String) async -> Bool {
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            message = "Set a passcode or \(Self.biometryTitle) on this iPhone first."
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            message = "Authentication was not completed."
            return false
        }
    }
}
