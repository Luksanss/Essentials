import AppKit
import Sparkle
import os

/// Check for Updates… (`docs/architecture.md` § Updates): quickUschovna's and BetterTab's updater.
/// Sparkle starts the first time the row is chosen, and never checks by itself: Info.plist turns
/// its automatic checks off.
final class Updater: NSObject, SPUUpdaterDelegate {
    private let model: AppModel
    private var controller: SPUStandardUpdaterController?
    /// Install and Relaunch, held until nothing is running.
    private var pendingRelaunch: (() -> Void)?
    private let logger = Logger(subsystem: "com.luksanss.Essentials", category: "updater")

    init(model: AppModel) {
        self.model = model
    }

    /// Shows Sparkle's window: up to date, a newer version to install, or what went wrong.
    ///
    /// Until the maintainer has made Essentials' own key pair, `SUPublicEDKey` in Info.plist is
    /// empty and Sparkle would refuse to start with an alert of its own. So without a key the row
    /// only beeps, as it does in a Debug build, and the log says why.
    func checkForUpdates() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            logger.error("Check for Updates… isn't set up yet: SUPublicEDKey is empty")
            NSSound.beep()
            return
        }
        let controller = controller ?? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        controller.checkForUpdates(nil)
    }

    /// Install and Relaunch quits the app, which would cut off an upload or a compression. So it
    /// waits until no job is left, every one finished or cancelled (a failed one too), and then
    /// goes ahead.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard model.hasWork else { return false }
        pendingRelaunch = installHandler
        // The app's `observe` (Observe.swift), not NSObject's key-value one.
        Essentials.observe { [weak self] in
            guard let self, !self.model.hasWork, let relaunch = self.pendingRelaunch else { return }
            self.pendingRelaunch = nil
            relaunch()
        }
        return true
    }
}
