import Foundation
import Observation
import ServiceManagement

/// Start at login, through the system's login items.
@MainActor @Observable
final class LoginItem {
    /// Login items need a bundled app; `swift run` has no bundle id.
    static var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    private(set) var error: String?

    func setEnabled(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "Couldn't change login item: \(error.localizedDescription)"
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
