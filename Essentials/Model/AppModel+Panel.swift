import Foundation

// The panel a click on the icon opens: its two levels, the sender's address edited in place,
// Launch at Login, Check for Updates… and Quit. The prototype's `toggleIcon` and the panel's
// handlers.

extension AppModel {
    /// A click on the menu-bar icon: opens or closes the panel. While Custom compression is open
    /// the click cancels that instead, and nothing is made.
    func togglePanel() {
        if custom != nil {
            cancelCustomCompression()
        } else if isPanelOpen {
            closePanel()
        } else {
            isPanelOpen = true
            panelLevel = .main
            hideBubble()
            // Opening the panel is the look both badges ask for.
            hasUnseenFailure = false
            needsAccessibilityLook = false
            launchAtLogin = environment.isLaunchAtLoginOn
            refreshHistory()
        }
    }

    /// Closes the panel, and with it whatever it had open: a level below, the email field, the
    /// question about quitting, Quick Look. A compression that failed while it was open says why
    /// now.
    func closePanel() {
        isPanelOpen = false
        showMainPanel()
        hoveredRecordID = nil
        if environment.isPreviewOpen { closePreview() }
        isConfirmingQuit = false
        isEditingEmail = false
        emailError = nil
        if let missed = missedFailure {
            missedFailure = nil
            showFailure(missed)
        }
    }

    /// Compressor's "3 presets  ›": one level down.
    func showPresets() {
        panelLevel = .presets
        isEditingEmail = false
        emailError = nil
    }

    /// A link row's QR button: one level down, to its code.
    func showCode(_ id: UUID) {
        guard case .link = history.first(where: { $0.id == id })?.content else { return }
        codeRecordID = id
        panelLevel = .code
        hoveredRecordID = nil
        isEditingEmail = false
        emailError = nil
    }

    /// "‹ Compressor", or "‹ Recent": back up.
    func showMainPanel() {
        panelLevel = .main
        codeRecordID = nil
        deletingPresetID = nil
    }

    // MARK: Quick Look

    /// The pointer came onto a Recent row, or left it.
    func setRecentHovered(_ id: UUID, _ hovered: Bool) {
        if hovered {
            hoveredRecordID = id
        } else if hoveredRecordID == id {
            hoveredRecordID = nil
        }
    }

    /// Space, in the panel: shows the files of the row under the pointer in Quick Look, or closes
    /// it, as in Finder. Says whether the key was used; it isn't while the sender is being typed,
    /// or with nothing to show under the pointer.
    func previewKeyPressed() -> Bool {
        guard isPanelOpen, panelLevel == .main, !isEditingEmail else { return false }
        let files = history.first { $0.id == hoveredRecordID }?.presentFiles ?? []
        if environment.isPreviewOpen, files.isEmpty || files == previewedFiles {
            closePreview()
            return true
        }
        guard !files.isEmpty else { return false }
        previewedFiles = files
        environment.openPreview(of: files)
        return true
    }

    func closePreview() {
        previewedFiles = []
        environment.closePreview()
    }

    // MARK: The sender, in place

    /// A click on the sender address: it turns into a field.
    func startEditingEmail() {
        emailDraft = senderEmail
        emailError = nil
        isEditingEmail = true
    }

    /// Return in the panel's email field: saves a valid address, or shows the error.
    func commitPanelEmail() {
        let address = emailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.isValidEmail(address) {
            setSenderEmail(address)
            isEditingEmail = false
            emailError = nil
        } else {
            emailError = Self.invalidEmailMessage
        }
    }

    /// The panel's email field lost focus: saves a valid address, or drops the edit.
    func endEditingEmail() {
        guard isEditingEmail else { return }
        let address = emailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.isValidEmail(address) { setSenderEmail(address) }
        isEditingEmail = false
        emailError = nil
    }

    // MARK: The footer

    /// The Launch at Login switch. The system owns the state, so it's read back afterwards.
    func toggleLaunchAtLogin() {
        environment.toggleLaunchAtLogin()
        launchAtLogin = environment.isLaunchAtLoginOn
    }

    /// "Check for Updates…": closes the panel, as a menu closes on a choice, and hands over to
    /// Sparkle's window. A Debug build has no updater, so it only beeps.
    func checkForUpdates() {
        closePanel()
        guard let onCheckForUpdates else {
            environment.beep()
            return
        }
        onCheckForUpdates()
    }

    /// "Quit Essentials": quits, or with anything running or waiting asks first, in place.
    func quitClicked() {
        if hasWork {
            isConfirmingQuit = true
        } else {
            quitNow()
        }
    }

    /// Cancel, under "Quit while working?": the Quit row comes back.
    func cancelQuit() {
        isConfirmingQuit = false
    }

    /// Quit, under "Quit while working?": every job is cancelled first. The app then waits a
    /// moment for a cancelled compression to remove what it had written before it goes
    /// (`AppDelegate.applicationShouldTerminate`), so no partial file is left behind.
    func quitNow() {
        isQuitting = true
        closePanel()
        cancelAllJobs()
        environment.quit()
    }
}
