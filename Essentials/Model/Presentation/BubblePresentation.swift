import Foundation

// What the bubble shows: the prototype's `renderVals`, § bubble (spec sheet § Bubbles).

extension AppModel {
    /// The bubble's content, or nil when there's nothing to say. A bubble of its own comes first;
    /// then the first launch's question about the old apps, until it's answered; then "Ready to
    /// send", while something is collected. So those two come back after any other bubble.
    ///
    /// *Differs from the prototype,* where the old apps' question is a bubble like any other and
    /// the next drop replaces it for good, unanswered. The spec sheet has it stay "until
    /// answered", so here it waits its turn the way "Ready to send" does in quickUschovna.
    var bubbleContent: BubbleContent? {
        if let bubble {
            return BubblePresentation.content(for: bubble, emailError: emailError)
        }
        if isAskingAboutOldApps, let question = BubblePresentation.oldApps(running: pausedTools) {
            return question
        }
        if !collected.isEmpty {
            return .readyToSend(name: Format.splitName(Format.packageLabel(for: collected.map(\.url))),
                                size: Format.size(collectedBytes))
        }
        return nil
    }

    /// The bubble is on screen: there's one to show, and neither the zone, the panel nor Custom
    /// compression has taken its place.
    var isBubbleVisible: Bool {
        bubbleContent != nil && !isPanelOpen && !isDropZoneOpen && custom == nil
    }
}

/// The bubble's words, from the spec sheet's § Bubbles and § Every string.
enum BubblePresentation {
    /// What a bubble of the model's shows. The email bubble's hint turns into the error, in red,
    /// while there is one.
    static func content(for bubble: Bubble, emailError: String?) -> BubbleContent {
        switch bubble {
        case .linkCopied(let label, let bytes, let expires, _):
            return .linkCopied(name: Format.splitName(label), size: Format.size(bytes),
                               expires: "Expires \(Format.day(expires))")
        case .filesCopied(let label, let bytes, let originalBytes, let files, let folder, let kept, let converted):
            let name = Format.splitName(label), size = Format.size(bytes)
            guard kept < files.count else {
                // Nothing was made: what's on the clipboard is what was dropped.
                return .fileCopied(title: files.count > 1 ? "They already fit" : "Already fits", name: name, size: size,
                                   line: files.count > 1 ? "Copied the originals" : "Copied the original",
                                   place: "Show in Finder", files: files)
            }
            let saving = Format.saving(ratio: originalBytes > 0 ? Double(bytes) / Double(originalBytes) : 1)
            // A conversion is about the format: the file may well have grown, and that's fine.
            let line = if let converted {
                kept > 0 ? "\(files.count - kept) converted · \(kept) unchanged"
                    : converted.from.map { "Converted from \($0)" } ?? "Converted to \(converted.to.name)"
            } else {
                "\(saving) · " + (kept > 0 ? "\(kept) already fit" : "from \(Format.size(originalBytes))")
            }
            let place = folder.map { "Show in Finder, in “\($0.lastPathComponent)”" } ?? "Show in Finder, next to the original"
            return .fileCopied(title: files.count > 1 ? "Files copied" : "File copied", name: name, size: size,
                               line: line, place: place, files: files)
        case .email(let label):
            if let emailError { return .email(hint: emailError, isError: true) }
            return .email(hint: "Press Return to send \(label).", isError: false)
        case .tooBig(let bytes):
            return .tooBig(title: "\(Format.size(bytes)) is too big")
        case .notAnswering(let label, _):
            return .notAnswering(name: Format.splitName(label))
        case .failed(let title, let line):
            return .failed(title: title, line: line)
        case .wontFit(let title, let line, let items):
            // Nothing was made of the others either, so they all go, and it says so.
            return .wontFit(title: title, line: line, sendLabel: items.count > 1 ? "Send All \(items.count) as Link" : "Send as Link")
        }
    }

    /// The first launch's question, worded for whichever old apps run; nil when none does.
    static func oldApps(running: Set<Tool>) -> BubbleContent? {
        switch (running.contains(.send), running.contains(.windows)) {
        case (true, true):
            .oldApps(title: "quickUschovna and BetterTab are still running",
                     body: "Both are built into Essentials now. Left running, they’d handle the same drops and ⌘§ a second time.",
                     note: "Quitting also stops them opening at login.", quitLabel: "Quit Both")
        case (true, false):
            .oldApps(title: "quickUschovna is still running",
                     body: "quickUschovna is built into Essentials now. Left running, it would handle the same drops a second time.",
                     note: "Quitting also stops it opening at login.", quitLabel: "Quit It")
        case (false, true):
            .oldApps(title: "BetterTab is still running",
                     body: "BetterTab is built into Essentials now. Left running, it would handle ⌘§ a second time.",
                     note: "Quitting also stops it opening at login.", quitLabel: "Quit It")
        case (false, false):
            nil
        }
    }
}
