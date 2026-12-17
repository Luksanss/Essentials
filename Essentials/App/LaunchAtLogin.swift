import Foundation
import ServiceManagement
import os

/// Launch at Login through `SMAppService`. The system owns the state; nothing is stored here.
/// quickUschovna's, plus the first launch's own registration.
enum LaunchAtLogin {
    private static let logger = Logger(subsystem: "com.luksanss.Essentials", category: "launchAtLogin")

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// The panel's switch: registers the app as a login item, or takes it off again.
    static func toggle() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            // Expected in dev: a build in DerivedData may not be allowed to register.
            let error = error as NSError
            logger.error("Launch at Login failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
        let status = service.status
        logger.info("Launch at Login status: \(status.rawValue, privacy: .public)")
        // Registered, but the user has to approve it before it counts; show them where.
        if status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    /// The first launch switches it on, once: "Launch at Login is on" (spec sheet § First launch).
    /// Quietly, unlike `toggle()`: the first launch opens no window, so if macOS wants the user's
    /// approval the panel's switch simply reads off until they turn it on themselves.
    static func registerAtFirstLaunch() {
        let service = SMAppService.mainApp
        guard service.status != .enabled else { return }
        do {
            try service.register()
        } catch {
            let error = error as NSError
            logger.error("Launch at Login couldn't be switched on: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
        logger.info("Launch at Login status after the first launch: \(service.status.rawValue, privacy: .public)")
    }
}
