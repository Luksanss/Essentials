import Foundation

// What the panel shows: the prototype's `renderVals`, § panel (spec sheet § The panel).

extension AppModel {
    /// The panel's content. Each section has something only when there's something to show.
    var panelContent: PanelContent {
        let code = PanelPresentation.code(for: history.first { $0.id == codeRecordID })
        return PanelContent(
            // A link that ran out while its code was up has nothing to show any more.
            level: panelLevel == .code && code == nil ? .main : panelLevel,
            ready: collected.isEmpty || !isOn(.send) ? nil : PanelContent.Ready(
                name: Format.splitName(Format.packageLabel(for: collected.map(\.url))),
                size: Format.size(collectedBytes)),
            activity: PanelPresentation.activity(
                jobs: jobs.filter { job in
                    switch job.kind {
                    case .send: isOn(.send)
                    case .compress: isOn(.compress)
                    case .chain: true
                    }
                },
                runningUpload: runningUploadJob?.id, runningCompress: runningCompressJob?.id, speeds: speedGuess),
            recent: isOn(.send) || isOn(.compress)
                ? PanelContent.Recent(rows: recentRecords.map { PanelPresentation.recentRow(for: $0, isCopied: copiedRecordID == $0.id) },
                                      emptyText: PanelPresentation.emptyRecent(send: isOn(.send), compress: isOn(.compress)))
                : nil,
            tools: [sendRow, compressRow, windowsRow],
            launchAtLogin: launchAtLogin,
            quitConfirmation: isConfirmingQuit ? PanelPresentation.quitDetail(for: jobs, arriving: arriving) : nil,
            presets: presets.enumerated().map { index, preset in
                PanelContent.PresetRow(
                    id: preset.id, name: preset.name,
                    hint: preset.videoHint == preset.photoHint ? preset.videoHint : "\(preset.videoHint) · \(preset.photoHint)",
                    isKept: preset.isKept, canMoveUp: index > 0, canMoveDown: index < presets.count - 1,
                    isAsking: deletingPresetID == preset.id)
            },
            code: code)
    }

    /// quickUschovna's row: its sender on a second line while it's on, or why it's paused.
    private var sendRow: PanelContent.ToolRow {
        var row = PanelContent.ToolRow(tool: .send, isOn: isOn(.send), isBusy: isBusy(.send), status: "",
                                       statusStyle: .tertiary, statusOpensPresets: false, sender: nil, note: nil)
        if !isOn(.send) {
            row.status = "Off"
        } else if isPaused(.send) {
            row.status = "Paused"
            row.statusStyle = .warning
            row.note = PanelContent.ToolRow.Note(text: "The old quickUschovna app is still running.", actionLabel: "Quit It")
        } else {
            row.sender = PanelContent.ToolRow.Sender(
                email: senderEmail.isEmpty ? "Add your email" : senderEmail, isPlaceholder: senderEmail.isEmpty,
                isEditing: isEditingEmail, error: isEditingEmail ? emailError : nil)
        }
        return row
    }

    /// Compressor's row: while it's on, its status is the way to the presets.
    private var compressRow: PanelContent.ToolRow {
        let isOn = isOn(.compress)
        return PanelContent.ToolRow(tool: .compress, isOn: isOn, isBusy: isBusy(.compress),
                                    status: isOn ? "\(presets.count) presets  ›" : "Off",
                                    statusStyle: isOn ? .secondary : .tertiary, statusOpensPresets: isOn,
                                    sender: nil, note: nil)
    }

    /// BetterTab's row: off, paused by the old app, waiting for Accessibility, or on.
    private var windowsRow: PanelContent.ToolRow {
        var row = PanelContent.ToolRow(tool: .windows, isOn: isOn(.windows), isBusy: false, status: "Off",
                                       statusStyle: .tertiary, statusOpensPresets: false, sender: nil, note: nil)
        guard isOn(.windows) else { return row }
        if isPaused(.windows) {
            row.status = "Paused"
            row.statusStyle = .warning
            row.note = PanelContent.ToolRow.Note(text: "The old BetterTab app is still running.", actionLabel: "Quit It")
        } else if !isAccessibilityTrusted {
            row.status = "Needs Accessibility"
            row.statusStyle = .warning
            row.note = PanelContent.ToolRow.Note(text: "⌘§ and the ⌘⇥ counts are off until it’s allowed.",
                                                 actionLabel: "Open Settings")
        } else {
            row.status = "⌘§ is on"
            row.statusStyle = .secondary
        }
        return row
    }
}

/// The panel's words, from the spec sheet's § The panel and § Every string.
enum PanelPresentation {
    // MARK: Activity

    /// Activity's rows: the running job of each stage with its bar first, then the waiting ones
    /// without one, each group in the order they were dropped.
    static func activity(jobs: [Job], runningUpload: UUID?, runningCompress: UUID?, speeds: SpeedGuess) -> [PanelContent.ActivityRow] {
        let rows = jobs.map { activityRow(for: $0, isRunning: $0.id == runningUpload || $0.id == runningCompress, speeds: speeds) }
        return rows.filter { $0.fraction != nil } + rows.filter { $0.fraction == nil }
    }

    /// What a job's row says, and how its bar looks: the prototype's `acts` mapping.
    ///
    /// *Differs from the prototype* in when "· 25 sec left" appears: the prototype knows its own
    /// speeds from the first tick, the app has to measure them, so the time left joins the line
    /// about a second into an upload or a compression, as in quickUschovna today.
    static func activityRow(for job: Job, isRunning: Bool, speeds: SpeedGuess) -> PanelContent.ActivityRow {
        let progress = IconPresentation.progress(of: job, speeds: speeds)
        let presetName = job.compression.map { $0.conversion == nil ? $0.label : "to \($0.label)" } ?? ""
        let sent = Format.size(job.sent), total = Format.size(job.uploadBytes)
        var row = PanelContent.ActivityRow(
            id: job.id, mark: job.stage == .compress ? .compress : .send,
            name: Format.splitName(job.stage == .upload ? job.uploadLabel : job.label, limit: 30),
            fraction: progress.fraction, isMuted: false, status: "", isFailed: false)
        func withTimeLeft(_ text: String) -> String {
            progress.measuredSecondsLeft.map { text + " · " + Format.timeLeft(seconds: $0) } ?? text
        }
        guard isRunning else {
            row.fraction = nil
            row.status = job.stage == .compress
                ? "Waiting · \(presetName)\(job.kind == .chain ? ", then send" : "")"
                : "Waiting · \(total)"
            return row
        }
        switch job.stage {
        case .compress:
            if job.phase != .compressing {
                row.status = "Reading “\(job.readingName)”…"
                row.fraction = 0
                row.isMuted = true
            } else if let conversion = job.compression?.conversion {
                row.status = withTimeLeft("Converting to \(conversion.name)")
            } else if job.kind == .chain {
                row.status = withTimeLeft("Compressing, then sending")
            } else if job.compression?.presetID == CompressPreset.customID {
                row.status = withTimeLeft("Compressing")
            } else {
                row.status = withTimeLeft("Compressing for \(presetName)")
            }
        case .upload:
            switch job.phase {
            case .zipping:
                row.status = "Zipping “\(job.zipName)”…"
                row.fraction = job.fractionZipped
                row.isMuted = true
            case .uploading:
                row.status = withTimeLeft("\(sent) of \(total)")
            case .reconnecting:
                row.status = "Reconnecting… \(sent) of \(total) sent"
                row.isMuted = true
            case .failed:
                row.status = "Úschovna isn’t answering"
                row.isMuted = true
                row.isFailed = true
            case .queued, .connecting, .reading, .compressing:
                // Queued is about to connect: the prototype moves on within a tick, and
                // quickUschovna says the same for it.
                row.status = job.sent > 0 ? "Resuming at \(sent)…" : "Connecting to Úschovna…"
            }
        }
        return row
    }

    // MARK: Recent

    /// A Recent row: a link with its days left (orange with a day or less), or compressed files
    /// with their preset and when they were made. For a moment after it's copied, `isCopied`, the
    /// line confirms that instead.
    static func recentRow(for record: HistoryRecord, isCopied: Bool, now: Date = .now) -> PanelContent.RecentRow {
        let name = Format.splitName(record.label, limit: 30)
        switch record.content {
        case .link(_, let expires):
            let left = Format.daysLeft(until: expires, now: now)
            return PanelContent.RecentRow(
                id: record.id, isLink: true, name: name,
                meta: isCopied ? "✓ Link copied" : "\(Format.size(record.bytes)) · \(left.text)",
                style: isCopied ? .confirmed : left.isSoon ? .soon : .normal,
                tooltip: "Copy the link again")
        case .files(let urls, _, let presetID):
            let several = urls.count > 1
            let count = several ? "\(urls.count) files · " : ""
            return PanelContent.RecentRow(
                id: record.id, isLink: false, name: name,
                meta: isCopied
                    ? (several ? "✓ Files copied" : "✓ File copied")
                    : "\(count)\(Format.size(record.bytes)) · \(record.presetName ?? CompressPreset.name(for: presetID)) · \(Format.when(record.date, now: now))",
                style: isCopied ? .confirmed : .normal,
                tooltip: several ? "Copy the files again" : "Copy the file again",
                files: urls)
        }
    }

    /// The QR code's level for a link's record; nil for anything else, or once the link is gone.
    static func code(for record: HistoryRecord?) -> PanelContent.Code? {
        guard let record, record.isValid(), case .link(let url, let expires) = record.content else { return nil }
        return PanelContent.Code(text: url.absoluteString, name: Format.splitName(record.label, limit: 30),
                                 expires: "Expires \(Format.day(expires))")
    }

    /// What Recent says while it's empty, for the tools that are on.
    static func emptyRecent(send: Bool, compress: Bool) -> String {
        if send, compress { return "Links and files you make stay here for 14 days." }
        return send ? "Links you send stay here for 14 days." : "Files you compress stay here for 14 days."
    }

    // MARK: Quit

    /// What "Quit while working?" has under it: "report.mov hasn’t finished uploading.",
    /// "report.mov hasn’t finished compressing." (or "converting."), or "3 jobs haven’t finished." A drop that's
    /// still being measured counts as the job it's about to become.
    static func quitDetail(for jobs: [Job], arriving: [ArrivingDrop] = []) -> String {
        let count = jobs.count + arriving.count
        if count == 1, let job = jobs.first {
            return "\(job.label) hasn’t finished \(job.stage == .upload ? "uploading" : job.compression?.conversion == nil ? "compressing" : "converting")."
        }
        if count == 1, let drop = arriving.first {
            return "\(drop.label) hasn’t finished \(drop.kind == .send ? "uploading" : drop.converts ? "converting" : "compressing")."
        }
        return "\(count) jobs haven’t finished."
    }
}
