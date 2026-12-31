import Foundation

// The bubble's comings and goings, and what closes the surfaces: the prototype's bubble timings,
// `bubbleClick`, `escape` and `onDeskDown` (spec sheet § Bubbles, § Timing).

extension AppModel {
    // MARK: Showing and hiding

    /// Shows a bubble, for `duration` seconds or, with nil, until it's dealt with. A new one
    /// replaces the old, except that the first-run email bubble, which has the keyboard, gives way
    /// only to another answer to a drop (a new email bubble, or "too big"): a job finishing in the
    /// background doesn't take the field away mid-word. That job still gets its check on the icon
    /// and its row in Recent.
    func showBubble(_ newBubble: Bubble, for duration: TimeInterval?) {
        if case .email = bubble {
            switch newBubble {
            case .email, .tooBig: break
            case .linkCopied, .filesCopied, .notAnswering, .failed, .wontFit: return
            }
        }
        bubble = newBubble
        pending = nil
        // A new bubble starts unhovered. The last one may have gone from under the pointer (a
        // click on it closes it), and a view that's gone can't say the pointer left.
        isBubbleHovered = false
        bubbleUntil = duration.map { ContinuousClock.now + .seconds($0) }
        scheduleBubbleTimeout()
    }

    /// Closes the bubble, and forgets a drop that was waiting for the sender's address in it.
    func hideBubble() {
        bubble = nil
        bubbleUntil = nil
        pending = nil
        isBubbleHovered = false
        bubbleTimer?.cancel()
    }

    /// A drop that starts a job keeps a bubble that's still news ("Link copied", "File copied",
    /// "Úschovna isn’t answering"); anything else gives way. From the prototype's `send`.
    func keepOnlyLastingBubble() {
        switch bubble {
        case .linkCopied, .filesCopied, .notAnswering, nil: break
        case .email, .tooBig, .failed, .wontFit: hideBubble()
        }
    }

    /// Shows why a compression failed. "Won't fit" waits for an answer while quickUschovna can
    /// send the originals instead; with it off there's nothing to offer, so it goes by itself like
    /// the others.
    func showFailure(_ failure: Bubble) {
        if case .wontFit(let title, let line, _) = failure {
            guard sendOn else {
                showBubble(.failed(title: title, line: line), for: timings.failedBubble)
                return
            }
            showBubble(failure, for: nil)
        } else {
            showBubble(failure, for: timings.failedBubble)
        }
    }

    /// Send as Link: the originals go out through quickUschovna as they are, on their own; what
    /// ⌥-drops have collected stays collected.
    func sendInstead() {
        guard case .wontFit(_, _, let items) = bubble else { return }
        hideBubble()
        guard sendOn else { return }
        send(items, alone: true)
    }

    /// Not Now.
    func dontSendInstead() {
        if case .wontFit = bubble { hideBubble() }
    }

    /// Closes a timed bubble when its time is up, unless the pointer is over it.
    private func scheduleBubbleTimeout() {
        bubbleTimer?.cancel()
        guard let until = bubbleUntil else { return }
        bubbleTimer = Task {
            try? await Task.sleep(until: until, clock: .continuous)
            // A bubble that was hovered or replaced meanwhile has cancelled this timer, or has a
            // later `until` and a timer of its own.
            guard !Task.isCancelled, !self.isBubbleHovered, !self.isDraggingOut, let until = self.bubbleUntil, until <= .now else { return }
            self.bubble = nil
            self.bubbleUntil = nil
        }
    }

    // MARK: Pointer

    /// A click on the bubble itself: opens the link of "Link copied", shows what "File copied"
    /// made in Finder (the folder, for several), or marks an error as seen.
    func bubbleClicked() {
        switch bubble {
        case .linkCopied(_, _, _, let link):
            openInBrowser(link)
            hideBubble()
        case .filesCopied(_, _, _, let files, let folder, _, _):
            showInFinder(files: files, folder: folder)
            hideBubble()
        case .notAnswering:
            hasUnseenFailure = false
        case .email, .tooBig, .failed, .wontFit, nil:
            break
        }
    }

    /// A timed bubble stays while the pointer is over it, and 1.5 s after it leaves.
    func setBubbleHovered(_ hovered: Bool) {
        isBubbleHovered = hovered
        if hovered {
            bubbleTimer?.cancel()
        } else {
            letBubbleLinger()
        }
    }

    /// A timed bubble gets another moment, unless a file is still being dragged out of it.
    private func letBubbleLinger() {
        guard bubbleUntil != nil, !isDraggingOut else { return }
        bubbleUntil = ContinuousClock.now + .seconds(timings.bubbleLingerAfterHover)
        scheduleBubbleTimeout()
    }

    // MARK: Dragging files out

    /// A drag of what was made has started, from the bubble or a Recent row, or has ended.
    func setDraggingOut(_ dragging: Bool) {
        guard isDraggingOut != dragging else { return }
        isDraggingOut = dragging
        if dragging {
            // Whatever noticed the drag first, it isn't one to catch.
            endDrag()
        } else {
            // The pointer let go somewhere else, and nothing says it left the bubble or the row.
            isBubbleHovered = false
            hoveredRecordID = nil
            letBubbleLinger()
        }
    }

    // MARK: Dismissal, from the surfaces

    /// Esc, in whichever surface has the keyboard. The prototype's `escape`.
    func escape() {
        if environment.isPreviewOpen {
            closePreview()
        } else if isNamingPreset {
            stopNamingPreset()
        } else if custom != nil {
            cancelCustomCompression()
        } else if deletingPresetID != nil {
            keepAskedPreset()
        } else if isEditingEmail {
            isEditingEmail = false
            emailError = nil
        } else if isPanelOpen {
            closePanel()
        } else if case .email = bubble {
            hideBubble()
        }
    }

    /// Whether Esc has anything to close, so the key is swallowed only then.
    var hasSomethingToEscape: Bool {
        if case .email = bubble { return true }
        return custom != nil || isPanelOpen
    }

    /// A click anywhere outside the surfaces: closes the panel and Custom compression, and any
    /// bubble that doesn't go by itself or wait for an answer. "Link copied" and "File copied"
    /// stay their time; "Ready to send" and the first launch's question aren't closed by it at all.
    func clickedOutside() {
        // The bubble that's out first: closing the panel can bring out one of its own (a
        // compression that failed meanwhile), which the click that closed the panel mustn't take
        // away again.
        switch bubble {
        case .linkCopied, .filesCopied, nil:
            break
        case .notAnswering:
            hasUnseenFailure = false
            hideBubble()
        case .email, .tooBig, .failed, .wontFit:
            hideBubble()
        }
        if isPanelOpen { closePanel() }
        if custom != nil { cancelCustomCompression() }
    }

    // MARK: The icon's check, and "✓ … copied"

    /// The icon shows its check for 2.5 s.
    func showDone() {
        doneUntil = .now.addingTimeInterval(timings.done)
        doneTimer?.cancel()
        doneTimer = after(timings.done) { [weak self] in self?.doneUntil = nil }
    }

    /// A Recent row reads "✓ … copied" for a moment.
    func flashCopied(_ recordID: UUID, for duration: TimeInterval) {
        copiedRecordID = recordID
        copiedTimer?.cancel()
        copiedTimer = after(duration) { [weak self] in self?.copiedRecordID = nil }
    }
}
