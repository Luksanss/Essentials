import AVFoundation
import CoreMedia
import Foundation
import UniformTypeIdentifiers

/// Tells whether a video is already what a preset would make of it, so it's left alone instead of
/// being encoded a second time, which could only make it look worse. It has to be an MP4 that
/// plays everywhere as it is (H.264 in 8-bit 4:2:0, stored upright, with at most one AAC track),
/// under the preset's size limit, and no bigger or faster than the preset's caps.
///
/// It also mustn't say where it was shot: a copy never does, so an original that does isn't the
/// same thing. When in doubt the answer is no, and the video is compressed as any other.
nonisolated enum AlreadyFits {
    /// A frame rate reads as 30.01 as often as 30, and a phone's wanders: this much over the cap
    /// still counts as within it.
    static let frameRateTolerance = 1.02

    /// The whole answer, for a file that may be opened.
    static func check(_ url: URL, bytes: Int64, settings: VideoSettings) async -> Bool {
        guard settings.mayLeaveAlone(url, bytes: bytes), MP4Outline.isPlainAndPlaceless(url),
              let opened = try? await VideoCompressor.open(url), opened.dynamics == .standard else { return false }
        if let lines = settings.resolution.lines, min(opened.source.width, opened.source.height) > lines { return false }
        if let cap = settings.frameRate.framesPerSecond, opened.source.framesPerSecond > cap * frameRateTolerance { return false }
        return await hasPlainTracks(opened.asset)
    }

    /// One upright H.264 picture, at most one AAC sound, and nothing else: a track of timed
    /// metadata is where a camera writes its GPS trail, and a second sound would be lost by
    /// players that only play the first.
    private static func hasPlainTracks(_ asset: AVURLAsset) async -> Bool {
        guard let tracks = try? await asset.load(.tracks) else { return false }
        var videos = 0, sounds = 0
        for track in tracks {
            guard let (formats, transform) = try? await track.load(.formatDescriptions, .preferredTransform) else { return false }
            switch track.mediaType {
            case .video:
                videos += 1
                guard transform == .identity, !formats.isEmpty, formats.allSatisfy(isPlainH264) else { return false }
            case .audio:
                sounds += 1
                guard !formats.isEmpty, formats.allSatisfy({ $0.mediaSubType == .mpeg4AAC }) else { return false }
            default:
                return false
            }
        }
        return videos == 1 && sounds <= 1
    }

    /// H.264 in a profile every player has: Baseline, Main, Extended or High. The others are
    /// 10-bit or keep more colour, which browsers and phones don't decode. The profile is the
    /// second byte of the decoder's configuration.
    private static func isPlainH264(_ format: CMFormatDescription) -> Bool {
        guard format.mediaSubType == .h264,
              let atoms = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any],
              let configuration = atoms["avcC"] as? Data, configuration.count > 1 else { return false }
        return [66, 77, 88, 100].contains(configuration[configuration.startIndex + 1])
    }
}

/// Looks at an MP4's outline (its top-level boxes), for what AVFoundation doesn't say: whether it
/// really is an MP4, whether it's all there, and whether anything in it speaks of a place.
///
/// The place is looked for as plain bytes in everything but the picture and sound. There are
/// several ways to write one (Apple's key, the older `©xyz` and `loci` boxes, XMP), each found
/// under a different name, and one that was missed would be sent along unnoticed. A chance match
/// only costs an encode.
nonisolated enum MP4Outline {
    /// More boxes than this is a recording in fragments, which not every player takes.
    private static let mostBoxes = 32
    /// The most that's read of the descriptions: hours of video have a few megabytes.
    private static let mostBytes = 64_000_000

    private static let placeMarks: [Data] = [
        Data("location".utf8), Data([0xA9, 0x78, 0x79, 0x7A]), Data("loci".utf8), Data("GPSLatitude".utf8), Data("GPSCoordinates".utf8),
    ]

    static func isPlainAndPlaceless(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return false }
        var offset: UInt64 = 0
        var boxes = 0, scanned = 0
        var hasMovie = false, hasMedia = false
        while offset < end {
            boxes += 1
            guard boxes <= mostBoxes, let box = header(at: offset, in: handle, end: end) else { return false }
            switch box.type {
            case "ftyp":
                // QuickTime's own brand: a .mov under an .mp4's name.
                guard boxes == 1, let brand = read(4, at: offset + box.headerLength, from: handle), brand != Data("qt  ".utf8) else { return false }
            case "mdat":
                hasMedia = true
            case "moof":
                return false
            default:
                if box.type == "moov" { hasMovie = true }
                // With its header: a box can be the place itself, by its type.
                guard box.length <= UInt64(mostBytes - scanned), let content = read(Int(box.length), at: offset, from: handle) else { return false }
                scanned += Int(box.length)
                if placeMarks.contains(where: { content.range(of: $0) != nil }) { return false }
            }
            if boxes == 1, box.type != "ftyp" { return false }
            offset += box.length
        }
        return hasMovie && hasMedia
    }

    /// A box's type and how long it is, or nil when it isn't one or runs past the end of the file:
    /// a download that was cut short.
    private static func header(at offset: UInt64, in handle: FileHandle, end: UInt64) -> (type: String, length: UInt64, headerLength: UInt64)? {
        guard end - offset >= 8, let bytes = read(8, at: offset, from: handle),
              let type = String(data: bytes.suffix(4), encoding: .isoLatin1) else { return nil }
        var length = number(bytes.prefix(4)), headerLength: UInt64 = 8
        if length == 1 {
            // Too long for 32 bits: the real length follows.
            guard let long = read(8, at: offset + 8, from: handle) else { return nil }
            (length, headerLength) = (number(long), 16)
        } else if length == 0 {
            // To the end of the file.
            length = end - offset
        }
        guard length >= headerLength, length <= end - offset else { return nil }
        return (type, length, headerLength)
    }

    private static func number(_ bytes: Data) -> UInt64 {
        bytes.reduce(0) { $0 << 8 | UInt64($1) }
    }

    /// Exactly `count` bytes, or nil.
    private static func read(_ count: Int, at offset: UInt64, from handle: FileHandle) -> Data? {
        if count == 0 { return Data() }
        guard (try? handle.seek(toOffset: offset)) != nil, let data = try? handle.read(upToCount: count), data.count == count else { return nil }
        return data
    }
}
