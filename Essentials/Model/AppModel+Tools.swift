import Foundation
import os

// The three tools' switches, the old apps that pause them, and BetterTab's Accessibility grant:
// the prototype's `toggleTool`, `quitOld`, `keepOld`, `quitOne` and `maybeAskAx`.

extension AppModel {
    // MARK: On, paused, busy

    /// The tool's switch is on. It may still be paused.
    func isOn(_ tool: Tool) -> Bool {
        toolsOn.contains(tool)
    }

    /// The tool's old standalone app is running, so the tool leaves its work to that app.
    func isPaused(_ tool: Tool) -> Bool {
        pausedTools.contains(tool)
    }

    /// quickUschovna is on and not paused: the zone offers sending and ⌥-drops collect. The
    /// prototype's `sendOn`.
    var sendOn: Bool { isOn(.send) && !isPaused(.send) }

    var compressOn: Bool { isOn(.compress) }

    /// BetterTab is on and the old BetterTab app isn't running: its engine runs.
    var windowsActive: Bool { isOn(.windows) && !isPaused(.windows) }

    /// A tool that's working can't be switched off: its switch dims until its jobs finish or are
    /// cancelled. The prototype's `busy`.
    ///
    /// *Differs from the prototype,* where a chain counts for quickUschovna only once it uploads,
    /// so quickUschovna could be switched off while the chain still compressed and its upload
    /// would then run for a tool that's off. Here a chain is quickUschovna's work from the start.
    ///
    /// A drop counts from the moment it's accepted, while its files are still being measured
    /// (`arriving`): otherwise the switch could be turned off in that moment and the upload would
    /// start anyway, with no row to cancel it by.
    func isBusy(_ tool: Tool) -> Bool {
        switch tool {
        case .send: jobs.contains { $0.kind != .compress } || arriving.contains { $0.kind != .compress }
        case .compress: jobs.contains { $0.stage == .compress } || arriving.contains { $0.kind != .send }
        case .windows: false
        }
    }

    // MARK: The switches

    /// A tool's switch in the panel.
    func setTool(_ tool: Tool, on: Bool) {
        guard isOn(tool) != on, !isBusy(tool) else { return }
        if on { toolsOn.insert(tool) } else { toolsOn.remove(tool) }
        store.setOn(on, for: tool)
        logger.info("\(tool.name, privacy: .public) switched \(on ? "on" : "off", privacy: .public)")
        switch tool {
        case .send:
            if !on {
                collected = []
                isEditingEmail = false
                emailError = nil
            }
            environment.setFinderAction(of: .send, visible: on)
        case .compress:
            environment.setFinderAction(of: .compress, visible: on)
        case .windows:
            syncWindowsEngine()
            // Switched on for the first time without the grant: the panel makes way for macOS's
            // prompt, which is shown once ever.
            if on, windowsActive, !isAccessibilityTrusted, !store.hasShownAccessibilityPrompt {
                closePanel()
                askForAccessibilityIfNeeded()
            }
        }
    }

    /// A tool row's second-line button: Quit It for a paused tool, Open Settings for BetterTab
    /// without Accessibility.
    func toolNoteAction(_ tool: Tool) {
        if isPaused(tool), tool != .compress {
            logger.info("Asking the old \(tool.name, privacy: .public) app to quit")
            oldApps.quit(tool)
            lastOpened = "Quit \(tool.name)"
        } else if tool == .windows, !isAccessibilityTrusted {
            windowsEngine.openAccessibilitySettings()
            lastOpened = "System Settings › Privacy & Security › Accessibility"
        }
    }

    // MARK: The old apps

    /// An old app started or quit.
    func oldAppsChanged() {
        let running = oldApps.running
        guard running != pausedTools else { return }
        pausedTools = running
        logger.info("Old apps running: \(running.map(\.name).sorted().joined(separator: ", "), privacy: .public)")
        syncWindowsEngine()
        // An old app turning up later is asked about too, if the question was never answered: at
        // login Essentials may well be the first of the three to start. And the question answers
        // itself once there's no old app left to ask about.
        isAskingAboutOldApps = !running.isEmpty && !store.hasAnsweredOldApps
        // The old BetterTab app has gone, so BetterTab here may need its grant now.
        askForAccessibilityIfNeeded()
    }

    /// Quit Both, or Quit It, in the first-launch bubble: asks the old apps to quit and opens
    /// Login Items, because macOS doesn't let one app take another off that list.
    func quitOldApps() {
        store.hasAnsweredOldApps = true
        isAskingAboutOldApps = false
        for tool in pausedTools.sorted(by: { $0.rawValue < $1.rawValue }) { oldApps.quit(tool) }
        environment.openLoginItemsSettings()
        lastOpened = "System Settings › General › Login Items"
        _ = after(timings.accessibilityAfterQuit) { [weak self] in self?.askForAccessibilityIfNeeded() }
    }

    /// Not Now: the old apps stay, and their tools read "Paused" with Quit It until they quit.
    func keepOldApps() {
        store.hasAnsweredOldApps = true
        isAskingAboutOldApps = false
        _ = after(timings.accessibilityAfterNotNow) { [weak self] in self?.askForAccessibilityIfNeeded() }
    }

    // MARK: BetterTab's engine and its grant

    /// Runs BetterTab's engine exactly while its tool is on and the old BetterTab app isn't
    /// running. Stopped, it has no key tap, polls nothing and needs no Accessibility.
    func syncWindowsEngine() {
        if windowsActive {
            guard !isEngineRunning else { return }
            isEngineRunning = true
            windowsEngine.start()
            isAccessibilityTrusted = windowsEngine.isTrusted
        } else if isEngineRunning {
            isEngineRunning = false
            windowsEngine.stop()
            needsAccessibilityLook = false
        }
    }

    /// The engine noticed the grant arrive or go (it checks every 2 s while it's missing).
    func trustChanged() {
        isAccessibilityTrusted = windowsEngine.isTrusted
        if isAccessibilityTrusted { needsAccessibilityLook = false }
    }

    /// The first launch's second step, and every launch's reminder (spec sheet § First launch,
    /// § The menu-bar icon): while BetterTab runs without the grant, macOS's own prompt once ever,
    /// and the icon's needs-a-look badge once per launch. The old apps' question comes first.
    func askForAccessibilityIfNeeded() {
        guard windowsActive, !isAccessibilityTrusted, !isAskingAboutOldApps else { return }
        if !store.hasShownAccessibilityPrompt {
            store.hasShownAccessibilityPrompt = true
            logger.info("Showing macOS's Accessibility prompt")
            windowsEngine.showSystemPrompt()
        }
        // With the panel open the BetterTab row already says it.
        if !hasShownAccessibilityBadge, !isPanelOpen {
            hasShownAccessibilityBadge = true
            needsAccessibilityLook = true
        }
    }
}
