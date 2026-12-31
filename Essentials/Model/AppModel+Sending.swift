import Foundation
import os

// Sending, exactly as quickUschovna does it today: one drop is one package with one link, an
// ⌥-drop collects instead, over 30 GB is refused, and the first send asks for the sender's
// address. The prototype's `send`, `collect` and `submitEmail`.

extension AppModel {
    // MARK: Drops

    /// A drop on the zone or the icon: the prototype's `dropOn`. `target` is the zone target it
    /// landed on, or nil for the icon itself, which stands for the first target. With ⌥ held it's
    /// collected instead, wherever it landed, as long as quickUschovna takes drops.
    func drop(_ urls: [URL], on target: DropTarget?, adding: Bool) {
        let items = urls.filter(\.isFileURL)
        guard !items.isEmpty, !isQuitting else { return }
        let offered = targets(for: items, adding: adding)
        endDrag()
        if adding, sendOn {
            collect(items)
            return
        }
        guard let landed = Self.resolve(target, among: offered) else {
            logger.info("A drop of \(items.count, privacy: .public) item(s) landed on nothing the zone offers")
            return
        }
        switch landed {
        case .send, .add: send(items)
        case .compress(let presetID): compress(items, presetID: presetID, thenSend: false)
        case .compressThenSend(let presetID): compress(items, presetID: presetID, thenSend: true)
        case .custom: openCustom(items)
        case .convert(let conversion): convert(items, to: conversion)
        }
    }

    /// The target a drop counts for: the one it landed on if the zone offers it, the first one for
    /// the icon. The send area is `.send` or `.add` by ⌥ alone, so a drop there that caught ⌥ going
    /// up or down still sends, as the prototype's does.
    private static func resolve(_ target: DropTarget?, among offered: [DropTarget]) -> DropTarget? {
        guard let target else { return offered.first }
        if offered.contains(target) { return target }
        if target == .send || target == .add {
            return offered.first { $0 == .send || $0 == .add }
        }
        return nil
    }

    // MARK: Sending

    /// Sends what was dropped (or picked in Finder) as one package, together with anything
    /// collected. The collection is taken at once, so a second Send while a big folder is still
    /// being measured can't take it again; it's put back if the send doesn't go ahead (too big,
    /// or no sender yet), as the prototype leaves it. `alone` leaves the collection where it is:
    /// Send as Link is about the files that didn't fit and nothing else.
    func send(_ urls: [URL], alone: Bool = false) {
        let taken = alone ? [] : collected
        let items = alone ? urls : withCollected(urls.filter(\.isFileURL))
        guard !items.isEmpty, !isQuitting else { return }
        closeForDrop()
        if !alone { collected = [] }
        let drop = arrive(.send, items)
        Task {
            let bytes = await FileMeasure.totalSize(of: items)
            guard self.arrived(drop) else { return }
            if !self.enqueueSend(items, bytes: bytes, alone: alone) {
                let returned = Set(taken.map { Self.identity(of: $0.url) })
                self.collected = taken + self.collected.filter { !returned.contains(Self.identity(of: $0.url)) }
            }
        }
    }

    /// A drop has been accepted and is being measured: from here it counts as work.
    func arrive(_ kind: Job.Kind, _ items: [URL], converts: Bool = false) -> ArrivingDrop {
        let drop = ArrivingDrop(kind: kind, label: Format.packageLabel(for: items), converts: converts)
        arriving.append(drop)
        return drop
    }

    /// The drop has been measured. False if the app is quitting, and the drop is let go instead of
    /// starting something the quit would cut off.
    func arrived(_ drop: ArrivingDrop) -> Bool {
        arriving.removeAll { $0.id == drop.id }
        return !isQuitting
    }

    /// Finder's Quick Actions › Send with Úschovna, and anything else opened with the app: the
    /// same as a drop, but only while quickUschovna takes drops.
    func sendFromFinder(_ urls: [URL]) {
        guard sendOn else {
            logger.info("Ignored \(urls.count, privacy: .public) item(s) from Finder: quickUschovna is off or paused")
            return
        }
        send(urls)
    }

    /// Send, in "Ready to send": the collection goes out as one package.
    func sendCollected() {
        send([])
    }

    /// Queues a send, once its size is known: refused over 30 GB, held for the first-run email
    /// bubble without a sender, and otherwise a job at the back of the upload queue. Says whether
    /// a job was queued.
    private func enqueueSend(_ items: [URL], bytes: Int64, alone: Bool) -> Bool {
        let label = Format.packageLabel(for: items)
        if bytes > Limits.freePackageBytes {
            logger.info("Refused \(items.count, privacy: .public) items: \(bytes, privacy: .public) bytes is over the limit")
            showBubble(.tooBig(bytes: bytes), for: timings.tooBigBubble)
            return false
        }
        guard !senderEmail.isEmpty else {
            askForEmail(before: .send(items: items, alone: alone), label: label)
            return false
        }
        keepOnlyLastingBubble()
        var job = Job.send(items: items, label: label, bytes: bytes, uploadOrder: nextUploadOrder())
        let folders = items.filter(FileMeasure.isDirectory)
        job.zipName = folders.count == 1 ? folders[0].lastPathComponent : "\(folders.count) folders"
        jobs.append(job)
        let sent = Set(items.map(Self.identity(of:)))
        collected.removeAll { sent.contains(Self.identity(of: $0.url)) }
        logger.info("Queued a package of \(items.count, privacy: .public) items, \(bytes, privacy: .public) bytes")
        updateActivity()
        startWorkers()
        return true
    }

    /// The next place in the upload queue.
    func nextUploadOrder() -> Int {
        uploadSequence += 1
        return uploadSequence
    }

    // MARK: Collecting, with ⌥

    /// An ⌥-drop: sets the items aside until Send or a drop without ⌥, so files from several
    /// folders can go out as one package. As quickUschovna does it: a bubble that's out stays
    /// (only "too big" gives way), and "Ready to send" shows once it has gone. The prototype
    /// clears every bubble but "Link copied" instead.
    func collect(_ urls: [URL]) {
        let items = uncollected(urls.filter(\.isFileURL))
        guard !items.isEmpty, !isQuitting else { return }
        closeForDrop()
        Task {
            var added: [CollectedItem] = []
            for item in items {
                added.append(CollectedItem(url: item, bytes: await FileMeasure.totalSize(of: [item])))
            }
            // quickUschovna switched off while they were measured: its collection went with it.
            guard self.isOn(.send), !self.isQuitting else { return }
            let total = self.collectedBytes + added.reduce(0) { $0 + $1.bytes }
            if total > Limits.freePackageBytes {
                self.logger.info("Refused to collect \(added.count, privacy: .public) items: \(total, privacy: .public) bytes is over the limit")
                self.showBubble(.tooBig(bytes: total), for: self.timings.tooBigBubble)
                return
            }
            if case .tooBig = self.bubble { self.hideBubble() }
            // A second ⌥-drop of the same files may have been measured meanwhile.
            self.collected += added.filter { item in
                !self.collected.contains { Self.identity(of: $0.url) == Self.identity(of: item.url) }
            }
            self.logger.info("Collected \(added.count, privacy: .public) items, \(self.collected.count, privacy: .public) in all")
        }
    }

    /// Clear, in "Ready to send": forgets the collection. The files themselves are untouched.
    func clearCollected() {
        collected = []
    }

    var collectedBytes: Int64 { collected.reduce(0) { $0 + $1.bytes } }

    /// Of `urls`, those not collected yet, each once.
    func uncollected(_ urls: [URL]) -> [URL] {
        var seen = Set(collected.map { Self.identity(of: $0.url) })
        return urls.filter { seen.insert(Self.identity(of: $0)).inserted }
    }

    /// The collection, then those of `urls` not in it: what a drop without ⌥ sends.
    func withCollected(_ urls: [URL]) -> [URL] {
        collected.map(\.url) + uncollected(urls)
    }

    // MARK: The first-run email

    /// No sender address yet: the drop waits while the bubble asks for it. The prototype's
    /// `pending`.
    func askForEmail(before drop: PendingDrop, label: String) {
        emailDraft = ""
        emailError = nil
        showBubble(.email(label: label), for: nil)
        pending = drop
    }

    /// Return in the first-run bubble's email field: saves a valid address and carries on with
    /// the drop that was waiting for it.
    func submitBubbleEmail() {
        let address = emailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidEmail(address) else {
            emailError = Self.invalidEmailMessage
            return
        }
        let waiting = pending
        setSenderEmail(address)
        emailError = nil
        hideBubble()
        switch waiting {
        case .send(let items, let alone): send(items, alone: alone)
        case .chain(let items, let compression): compress(items, compression: compression, thenSend: true)
        case nil: break
        }
    }
}
