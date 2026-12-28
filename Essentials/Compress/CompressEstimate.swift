import Foundation
import UniformTypeIdentifiers

/// Says about how big a result will be, before anything is compressed. Pure arithmetic on what's
/// known about the file, so the zone and Custom… can ask on every change of a setting.
///
/// **Videos with a known duration** get the encoder's own plan (`VideoPlanner`), so the number is
/// what the encoder then aims for: in the tests the file is 0.93 to 1.07 times the estimate on
/// footage that keeps the encoder busy. Less busy footage comes out smaller: no encoder spends
/// bits on a picture that doesn't change, so a still screen recording can be a fraction of its
/// estimate, and HEVC needs some ten seconds to come up to its bitrate, so a short HEVC clip is
/// up to a third under. When a size limit can't be met, the estimate is the smallest the video
/// could get, which is over the limit: that's how the caller can tell before the drop.
///
/// **Videos with only a size** (Spotlight hasn't indexed the file yet) are a guess: under a size
/// limit, the limit's target or the original's size, whichever is smaller; otherwise the share of
/// the file the settings' bitrate is of a typical camera original's.
///
/// **Photos** follow how JPEGs of real photos behave: about a quarter of a byte per pixel at
/// quality 3 around three megapixels, a little less per pixel as the picture grows; HEIC about
/// 55 % of that; PNG several times more.
nonisolated enum CompressEstimate {
    /// The bitrate assumed for an original nothing is known about: between an iPhone's 1080p and
    /// its 4K.
    static let assumedSourceBitsPerSecond = 24_000_000.0
    static let jpegBytesPerPixel = 0.24
    static let jpegReferencePixels = 3_100_000.0
    /// JPEG's size at each quality step, relative to step 3.
    static let photoQualityFactors = [0.55, 0.78, 1.0, 1.45, 2.1]
    static let heicFactor = 0.55
    /// A photo saved as PNG, in bytes per pixel.
    static let pngBytesPerPixel = 1.8

    static func bytes(for info: MediaInfo, settings: CompressSettings) -> Int64 {
        switch info.kind {
        case .video: video(info, settings.video)
        case .image: photo(info, settings.photo)
        }
    }

    // MARK: Videos

    static func video(_ info: MediaInfo, _ settings: VideoSettings) -> Int64 {
        let original = max(info.bytes, 1)
        guard let duration = info.duration, duration > 0 else {
            if let limit = settings.sizeLimit.bytes {
                return min(original, Int64(Double(limit) * VideoPlanner.limitMargin))
            }
            // Nothing but the size: assume a 30 fps original at least as big as the cap.
            let assumed = assumedSource(duration: 1, bitsPerSecond: assumedSourceBitsPerSecond, info: info, settings: settings)
            guard case .success(let plan) = VideoPlanner.plan(for: assumed, settings: settings) else { return original }
            let rate = Double(plan.videoBitsPerSecond + (plan.audio?.bitsPerSecond ?? 0))
            return min(original, Int64(Double(original) * rate / assumedSourceBitsPerSecond))
        }
        let total = Double(original) * 8 / duration
        let source = assumedSource(duration: duration, bitsPerSecond: total, info: info, settings: settings)
        switch VideoPlanner.plan(for: source, settings: settings) {
        case .success(let plan): return min(original, plan.estimatedBytes)
        case .failure(let wontFit): return wontFit.bestBytes
        }
    }

    /// What the planner is told about a video Spotlight only partly described: the picture is
    /// taken to be at least as big as the settings' cap, 30 frames a second, with stereo sound.
    private static func assumedSource(duration: Double, bitsPerSecond total: Double, info: MediaInfo, settings: VideoSettings) -> VideoSource {
        let hasAudio = info.hasAudio ?? true
        var width = info.pixelWidth ?? 0, height = info.pixelHeight ?? 0
        if width <= 0 || height <= 0 {
            let lines = settings.resolution.lines ?? (total < 14_000_000 ? 1080 : 2160)
            (width, height) = (lines * 16 / 9, lines)
        }
        // The original's sound is taken to be about what a phone records.
        let video = max(total * 0.5, total - (hasAudio ? 128_000 : 0))
        return VideoSource(
            duration: duration, width: width, height: height, framesPerSecond: info.framesPerSecond ?? 30,
            audioChannels: hasAudio ? 2 : 0, videoBitsPerSecond: video)
    }

    // MARK: Photos

    static func photo(_ info: MediaInfo, _ settings: PhotoSettings) -> Int64 {
        let original = Double(max(info.bytes, 1))
        let sourceType = UTType(filenameExtension: info.url.pathExtension)
        let sourceIsPNG = sourceType?.conforms(to: .png) ?? false
        var sourcePixels: Double
        var sourceLongest: Double
        // How wide the picture is for its longest side. When nothing's known, it's taken to be on
        // its side, as most photos are.
        var widthShare = 1.0
        if let width = info.pixelWidth, let height = info.pixelHeight, width > 0, height > 0 {
            sourcePixels = Double(width) * Double(height)
            sourceLongest = Double(max(width, height))
            widthShare = Double(width) / sourceLongest
        } else {
            // Guess the picture's size from the file's: about what a 4:3 photo of that format
            // weighs per pixel.
            let perPixel = sourceIsPNG ? pngBytesPerPixel : (sourceType?.conforms(to: .heic) ?? false) ? 0.15 : 0.3
            sourcePixels = max(1, original / perPixel)
            sourceLongest = (sourcePixels * 4 / 3).squareRoot()
        }
        var side = min(sourceLongest, Double(settings.longestSide.pixels ?? Int.max))
        if let maxWidth = settings.maxWidth { side = min(side, Double(maxWidth) / widthShare) }
        let pixels = max(1, sourcePixels * (side / sourceLongest) * (side / sourceLongest))

        let step = photoQualityFactors[min(max(settings.quality, 1), photoQualityFactors.count) - 1]
        let jpeg = jpegBytesPerPixel * pixels * pow(pixels / jpegReferencePixels, -0.2) * step
        var bytes: Double
        switch settings.format {
        case .jpeg: bytes = min(jpeg, original)
        case .heic: bytes = min(jpeg * heicFactor, original)
        // A PNG of a PNG shrinks with its pixels, though not quite as fast (scaling softens the
        // flat areas PNG is good at); a PNG of a photo is as big as PNGs of photos are.
        case .png: bytes = sourceIsPNG ? original * pow(pixels / sourcePixels, 0.75) : pixels * pngBytesPerPixel
        }
        if let limit = settings.sizeLimit.bytes { bytes = min(bytes, Double(limit)) }
        return max(1, Int64(bytes.rounded()))
    }
}
