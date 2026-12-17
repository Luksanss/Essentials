import Foundation

// How a video's settings become numbers: the picture's size, the bitrates and about how big the
// file will be. Pure arithmetic with no AVFoundation, shared by the encoder and by the estimate the
// zone shows before a drop, so what the app says is what it then aims for.

/// What the plan needs to know about a video. The encoder fills it by reading the file; the
/// estimate fills what it can from Spotlight and guesses the rest.
nonisolated struct VideoSource: Equatable, Sendable {
    /// Seconds.
    var duration: Double
    /// As displayed, after any rotation.
    var width: Int
    var height: Int
    var framesPerSecond: Double
    /// 0 for a silent clip.
    var audioChannels: Int
    /// The original video track's own bitrate, when it's known. A copy is given less than this:
    /// more bits could only describe the original's flaws more exactly.
    var videoBitsPerSecond: Double?
}

/// What the audio track of a result is: AAC at 44.1 or 48 kHz.
nonisolated struct AudioPlan: Equatable, Sendable {
    var channels: Int
    var bitsPerSecond: Int
}

/// One encode, decided: what `VideoCompressor` is asked to make.
nonisolated struct VideoPlan: Equatable, Sendable {
    var width: Int
    var height: Int
    /// About how many frames a second come out.
    var framesPerSecond: Double
    /// Set when frames have to be dropped to stay under the settings' frame-rate cap.
    var frameRateCap: Double?
    var videoBitsPerSecond: Int
    /// Nil for no audio track.
    var audio: AudioPlan?
    var codec: VideoSettings.Codec
    /// About how big the file will be.
    var estimatedBytes: Int64
}

/// The size limit can't be met: even `bestBytes`, the smallest this video is allowed to get, is
/// over it.
nonisolated struct VideoWontFit: Error, Equatable, Sendable {
    var limitBytes: Int64
    var bestBytes: Int64
}

/// Turns settings into a `VideoPlan`.
///
/// **The bitrate ladder.** Quality 3 at 1080p and 30 frames a second is 6 Mbit/s of H.264, which
/// holds up on camera footage from the hardware encoder. From there:
/// - other sizes scale with the pixel count to the power 0.75 (bigger pictures need fewer bits per
///   pixel): about 17 Mbit/s at 2160p, 3.3 at 720p, 1.8 at 480p;
/// - other frame rates scale with the square root (60 fps costs 1.41×, 24 fps 0.89×);
/// - the quality steps 1…5 multiply by 0.4, 0.63, 1, 1.5 and 2.25;
/// - HEVC needs 0.6× for the same picture;
/// - and never more than nine tenths of the original's own bitrate: a copy at the original's rate
///   would be the same size with one more generation of loss, and no smaller.
///
/// **A size limit** wins over all of that. The file aims for 94 % of the limit: on the tests'
/// footage the H.264 encoder lands within 2 % of its bitrate and HEVC up to 4 % over, and a file
/// that still comes out over the limit costs a whole second encode (`CompressRun`). What's left
/// after the audio and the container is the video's bitrate. When that's under a fifth of the ladder's quality-3 figure for the
/// picture's size, the bitrate is too thin for it and the size drops a step: 2160, 1440, 1080,
/// 720, 540, 480 and 360 lines.
///
/// **The floor** is 360 lines (or the original's size, when that's smaller) at a fifth of its
/// quality-3 bitrate: about 230 kbit/s of H.264 at 30 fps, with the audio at its lowest step.
/// A video that would need less is refused before anything is encoded: at that point it's a
/// smear, and better sent as a link.
nonisolated enum VideoPlanner {
    /// Quality 3, H.264, 1920 × 1080, 30 fps.
    static let referenceBitsPerSecond = 6_000_000.0
    static let referencePixels = 1920.0 * 1080.0
    static let qualityFactors = [0.4, 0.63, 1.0, 1.5, 2.25]
    static let hevcFactor = 0.6
    /// The most of the original's own video bitrate a copy gets.
    static let sourceShare = 0.9
    /// Under a size limit, the share of the quality-3 bitrate below which the picture gets smaller
    /// instead.
    static let thinFactor = 0.2
    /// The short sides a size limit steps down through.
    static let steps = [2160, 1440, 1080, 720, 540, 480, 360]
    static let floorLines = 360
    /// The share of a size limit the file aims for.
    static let limitMargin = 0.94
    /// AAC bitrates, best first. Under a size limit the audio takes the best one that's at most
    /// an eighth of the file.
    static let stereoBitsPerSecond = [128_000, 96_000, 64_000]
    static let monoBitsPerSecond = [64_000, 48_000, 32_000]
    static let audioShare = 0.125
    /// The largest picture a result has. For H.264 that's what level 5.2 holds, which is as far as
    /// "plays everywhere" goes and as far as the hardware encoder does (a bigger H.264 picture is
    /// encoded in software, at a fraction of the speed); HEVC goes to 8K. A bigger original is
    /// scaled to fit.
    static let h264LongSide = 4096
    static let h264ShortSide = 2304
    static let hevcLongSide = 8192
    static let hevcShortSide = 4320

    /// The ladder's bitrate for a picture of this size and frame rate.
    static func ladderBitsPerSecond(width: Int, height: Int, framesPerSecond: Double, codec: VideoSettings.Codec, quality: Int) -> Double {
        let pixels = Double(max(1, width * height))
        let rate = min(120, max(1, framesPerSecond))
        let step = qualityFactors[min(max(quality, 1), qualityFactors.count) - 1]
        return referenceBitsPerSecond * pow(pixels / referencePixels, 0.75) * (rate / 30).squareRoot() * step
            * (codec == .hevc ? hevcFactor : 1)
    }

    /// The source's picture scaled so its short side is `lines`, with even sides, as the encoders
    /// need. Never bigger than the source.
    static func size(of source: VideoSource, shortSide lines: Int, codec: VideoSettings.Codec) -> (width: Int, height: Int) {
        let short = Double(max(1, min(source.width, source.height)))
        let long = Double(max(source.width, source.height, 1))
        var scale = min(1, Double(lines) / short)
        let longLimit = Double(codec == .hevc ? hevcLongSide : h264LongSide)
        let shortLimit = Double(codec == .hevc ? hevcShortSide : h264ShortSide)
        scale = min(scale, longLimit / long, shortLimit / short)
        func even(_ value: Double) -> Int { max(2, Int((value / 2).rounded()) * 2) }
        // An odd side that isn't scaled loses its last line rather than gaining one.
        func side(_ value: Int) -> Int { scale == 1 ? max(2, value / 2 * 2) : even(Double(value) * scale) }
        return (side(source.width), side(source.height))
    }

    /// About what the MP4 container adds: its header, and a table entry for every frame and audio
    /// packet.
    static func containerBytes(duration: Double, framesPerSecond: Double, hasAudio: Bool) -> Double {
        let frames = duration * framesPerSecond
        let packets = hasAudio ? duration * 48_000 / 1024 : 0
        return 2_500 + frames * 14 + packets * 5
    }

    /// The plan for `source` under `settings`. `budgetScale` shrinks the size limit's budget: an
    /// encode that came out over the limit is planned again with less.
    static func plan(for source: VideoSource, settings: VideoSettings, budgetScale: Double = 1) -> Result<VideoPlan, VideoWontFit> {
        let duration = max(source.duration, 0.01)
        let cap = settings.frameRate.framesPerSecond
        let sourceRate = source.framesPerSecond > 0 ? source.framesPerSecond : 30
        // A source a hair over the cap (30.02 for 30) isn't thinned: every frame it lost would
        // show as a stutter.
        let dropsFrames = cap.map { sourceRate > $0 * 1.02 } ?? false
        let rate = dropsFrames ? (cap ?? sourceRate) : sourceRate
        let channels = settings.audio == .remove ? 0 : (settings.audio == .mono ? min(1, source.audioChannels) : min(2, source.audioChannels))
        let audioSteps = channels == 1 ? monoBitsPerSecond : stereoBitsPerSecond
        let sourceShort = min(source.width, source.height)
        let cappedShort = min(sourceShort, settings.resolution.lines ?? sourceShort)
        let overhead = containerBytes(duration: duration, framesPerSecond: rate, hasAudio: channels > 0)

        func make(lines: Int, video: Double, audio: Int) -> VideoPlan {
            let size = size(of: source, shortSide: lines, codec: settings.codec)
            let total = (video + Double(audio)) * duration / 8 + overhead
            return VideoPlan(
                width: size.width, height: size.height, framesPerSecond: rate, frameRateCap: dropsFrames ? cap : nil,
                videoBitsPerSecond: max(1, Int(video)), audio: channels > 0 ? AudioPlan(channels: channels, bitsPerSecond: audio) : nil,
                codec: settings.codec, estimatedBytes: Int64(total.rounded()))
        }
        func ladder(lines: Int, quality: Int) -> Double {
            let size = size(of: source, shortSide: lines, codec: settings.codec)
            return ladderBitsPerSecond(width: size.width, height: size.height, framesPerSecond: rate, codec: settings.codec, quality: quality)
        }
        func wanted(lines: Int) -> Double {
            min(ladder(lines: lines, quality: settings.quality), source.videoBitsPerSecond.map { $0 * sourceShare } ?? .infinity)
        }

        guard let limit = settings.sizeLimit.bytes else {
            return .success(make(lines: cappedShort, video: wanted(lines: cappedShort), audio: channels > 0 ? audioSteps[0] : 0))
        }

        // Bits a second the whole file may use.
        let budget = (Double(limit) * limitMargin * budgetScale - overhead) * 8 / duration
        let audio = channels > 0 ? (audioSteps.first { Double($0) <= budget * audioShare } ?? audioSteps[audioSteps.count - 1]) : 0
        let available = budget - Double(audio)
        let candidates = [cappedShort] + steps.filter { $0 < cappedShort && $0 >= min(floorLines, cappedShort) }
        for lines in candidates {
            let want = wanted(lines: lines)
            if want <= available { return .success(make(lines: lines, video: want, audio: audio)) }
            if available >= ladder(lines: lines, quality: 3) * thinFactor {
                return .success(make(lines: lines, video: available, audio: audio))
            }
        }
        let lowest = candidates[candidates.count - 1]
        let floorAudio = channels > 0 ? audioSteps[audioSteps.count - 1] : 0
        let best = make(lines: lowest, video: min(wanted(lines: lowest), ladder(lines: lowest, quality: 3) * thinFactor), audio: floorAudio)
        return .failure(VideoWontFit(limitBytes: limit, bestBytes: max(best.estimatedBytes, limit + 1)))
    }
}
