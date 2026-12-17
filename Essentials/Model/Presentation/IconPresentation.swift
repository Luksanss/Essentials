import Foundation

// What the menu-bar icon shows, and how a running job looks from outside: the prototype's
// `jobView` and the icon part of `renderVals` (spec sheet § The menu-bar icon).

extension AppModel {
    /// The icon's state, by the spec's priority: drop target, then done (2.5 s), then needs a
    /// look, then working, then idle.
    var iconGlyph: Glyph {
        IconPresentation.glyph(isOverTarget: isDragOverIcon || targetUnderDrag != nil, isDone: doneUntil != nil,
                               needsALook: hasUnseenError, upload: runningUploadJob, compress: runningCompressJob,
                               speeds: speedGuess, leader: ringLeaderID)
    }

    /// The icon's badge is out: an upload failed and hasn't been seen, or BetterTab is waiting for
    /// Accessibility and this launch hasn't said so yet. One badge for both, by the design.
    var hasUnseenError: Bool {
        hasUnseenFailure || (needsAccessibilityLook && windowsActive && !isAccessibilityTrusted)
    }
}

/// A running job as the icon and its row see it: the prototype's `jobView`.
nonisolated struct JobProgress: Equatable, Sendable {
    /// Zipping, or reading before a compression: the dashed ring, and a grey bar.
    var isPreparing: Bool
    /// Reconnecting or failed: the ring dims where it stopped.
    var isPaused: Bool
    /// How far along its own step the job is, from 0 to 1.
    var fraction: Double
    /// How full the icon's ring is. A chain's runs across both its steps.
    var ring: Double
    /// About how long the job still needs, to pick the icon's ring. A guess until it's measured.
    var secondsLeft: Double
    /// The same once it's measured, for "25 sec left"; nil until then.
    var measuredSecondsLeft: Double?
    /// Which tool the ring's centre names.
    var mark: Glyph.Mark
}

/// The icon's states, from the spec sheet's § The menu-bar icon.
enum IconPresentation {
    /// One ring for the running job with the most time left, its centre saying which tool: it
    /// answers "when is Essentials done?" and doesn't jump back when the shorter job ends.
    /// `leader` is the job the model has the ring following (`AppModel.updateRingLeader`), which
    /// keeps it from trading sides while two jobs have about as long to go; without one, or if
    /// it's neither job, the one with more time left has it.
    static func glyph(isOverTarget: Bool, isDone: Bool, needsALook: Bool, upload: Job?, compress: Job?,
                      speeds: SpeedGuess, leader: UUID? = nil) -> Glyph {
        if isOverTarget { return .target }
        if isDone { return .done }
        if needsALook { return .error }
        // The upload first, so it keeps the ring when both have as long to go.
        let running = [upload, compress].compactMap { $0 }
        guard var followed = running.first else { return .idle }
        if let led = running.first(where: { $0.id == leader }) {
            followed = led
        } else {
            for job in running.dropFirst()
            where progress(of: job, speeds: speeds).secondsLeft > progress(of: followed, speeds: speeds).secondsLeft {
                followed = job
            }
        }
        let longest = progress(of: followed, speeds: speeds)
        if longest.isPaused { return .paused(longest.ring) }
        if longest.isPreparing { return .preparing(longest.mark) }
        return .progress(longest.ring, longest.mark)
    }

    /// How a job stands. A chain is one ring across both steps, split by the time each is
    /// expected to take (`Job.chainSplit`): its compression fills the first share and its upload
    /// the rest, so the ring carries on at the hand-over instead of starting again.
    ///
    /// *Differs from the prototype* in where the time comes from. The prototype divides by speeds
    /// it sets itself; the app uses the speed it has measured for the job, and until there is
    /// one, the speeds the last jobs ran at (`SpeedGuess`). That only decides which job the ring
    /// follows and how a chain's ring is split, never a number the user reads.
    static func progress(of job: Job, speeds: SpeedGuess) -> JobProgress {
        let split = job.kind == .chain ? (job.chainSplit ?? 0.5) : 1
        switch job.stage {
        case .compress:
            let fraction = min(1, max(0, job.compressFraction))
            let rate = job.compressRate.flatMap { $0 > 0 ? $0 : nil }
            let guessedRate = job.bytes > 0 ? speeds.compress / Double(job.bytes) : 1
            // A chain still has its upload to come, however fast that turns out to be.
            let uploadSeconds = job.kind == .chain
                ? Double(job.estimatedOutputBytes ?? job.bytes) / max(speeds.upload, 1) : 0
            return JobProgress(isPreparing: job.phase != .compressing, isPaused: false, fraction: fraction,
                               ring: job.kind == .chain ? fraction * split : fraction,
                               secondsLeft: (1 - fraction) / (rate ?? max(guessedRate, 1e-9)) + uploadSeconds,
                               measuredSecondsLeft: rate.map { (1 - fraction) / $0 + uploadSeconds },
                               mark: .squeeze)
        case .upload:
            let fraction = job.fractionSent
            let left = Double(max(job.uploadBytes - job.sent, 0))
            let zipSeconds = Double(max(job.zipTotal - job.zipDone, 0)) / max(speeds.zip, 1)
            let speed = job.bytesPerSecond.flatMap { $0 > 0 ? $0 : nil }
            // A chain's ring doesn't go dashed at the hand-over: it has nothing to zip.
            let isPreparing = job.phase == .zipping || (job.phase == .queued && job.kind != .chain)
            return JobProgress(isPreparing: isPreparing, isPaused: job.phase == .reconnecting || job.phase == .failed,
                               fraction: fraction,
                               ring: job.kind == .chain ? split + (1 - split) * fraction : fraction,
                               secondsLeft: zipSeconds + left / (speed ?? max(speeds.upload, 1)),
                               measuredSecondsLeft: speed.map { left / $0 },
                               mark: .up)
        }
    }
}
