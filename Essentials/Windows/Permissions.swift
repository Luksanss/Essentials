import AppKit
import ApplicationServices
import os

/// Tracks the Accessibility grant and reports it to `AppStatus`, from `start()` to `stop()`. It
/// polls only while the grant is missing; once granted, it waits for the system's trust-changed
/// notification instead.
final class AccessibilityPermission: NSObject {
    /// Spec constant: permission re-check while missing.
    static let recheckInterval: TimeInterval = 2

    private var isRunning = false
    private var timer: Timer?
    private var pendingCheck: Task<Void, Never>?
    private let logger = Logger(subsystem: "com.luksanss.Essentials", category: "permissions")

    /// Does nothing while already running.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        // Posted when any app's Accessibility trust changes, including ours. Deliver it even while
        // Essentials is inactive, which as a menu-bar app it almost always is.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(trustMayHaveChanged),
            name: Notification.Name("com.apple.accessibility.api"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        check()
        logger.info("Accessibility trusted at start: \(AppStatus.shared.isTrusted, privacy: .public)")
    }

    /// Stops watching: no timer, no observer and no check still to come. `AppStatus` keeps the
    /// last answer. Idempotent.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        DistributedNotificationCenter.default().removeObserver(
            self, name: Notification.Name("com.apple.accessibility.api"), object: nil)
        timer?.invalidate()
        timer = nil
        pendingCheck?.cancel()
        pendingCheck = nil
    }

    /// Opens Privacy & Security → Accessibility, without the system prompt: that only put a second
    /// dialog in front of the same switch.
    func requestAccess() {
        logger.info("Opening Accessibility settings")
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// macOS's own prompt. BetterTab showed it by itself on its first launch without the
    /// permission; in Essentials the model decides when.
    func showSystemPrompt() {
        logger.info("Showing the system's Accessibility prompt")
        // The string key avoids the global kAXTrustedCheckOptionPrompt, which Swift 6 rejects as
        // not concurrency-safe.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    private func check() {
        guard isRunning else { return }
        let trusted = AXIsProcessTrusted()
        if trusted {
            timer?.invalidate()
            timer = nil
        } else if timer == nil {
            let timer = Timer(
                timeInterval: Self.recheckInterval, target: self, selector: #selector(timerFired),
                userInfo: nil, repeats: true
            )
            timer.tolerance = 0.5
            // Common modes, so a grant is still noticed while a menu is open.
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        AppStatus.shared.setTrusted(trusted)
    }

    @objc private func timerFired() {
        check()
    }

    @objc private func trustMayHaveChanged() {
        // AXIsProcessTrusted() lags the notification, so look again shortly after, and once more
        // in case the first look was still too early.
        pendingCheck?.cancel()
        pendingCheck = Task {
            for delay in [0.5, 2.0] {
                try? await Task.sleep(for: .seconds(delay))
                if Task.isCancelled { return }
                check()
            }
        }
    }
}
