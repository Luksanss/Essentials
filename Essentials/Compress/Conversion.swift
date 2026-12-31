import Foundation
import UniformTypeIdentifiers

/// One of the zone's format tiles: the same picture or video in another format, at its full size
/// and about as good as it was. Compressing is about how big a file is, converting about what
/// opens it, so a conversion has none of a preset's limits.
///
/// It's an ordinary compression with settings of its own (`settings`). What's different is told
/// by `CompressRequest.converts`: the result is named by its format alone, "IMG_2041.jpg", and a
/// file that already has the format is left as it is.
nonisolated enum Conversion: String, CaseIterable, Sendable {
    /// Opens everywhere.
    case jpg
    /// Loses nothing, and keeps what's transparent. A photo gets several times bigger.
    case png
    /// About half a JPEG's size, for Apple's devices and newer browsers.
    case heic
    /// Plays everywhere: H.264 and AAC. A video that's made of those already is only rewrapped,
    /// which loses nothing and takes a moment.
    case mp4
    /// For photos and videos dragged together: each becomes what opens everywhere.
    case jpgAndMP4

    /// "JPG", "JPG and MP4": as the tile and the status lines call it.
    var name: String {
        switch self {
        case .jpg: "JPG"
        case .png: "PNG"
        case .heic: "HEIC"
        case .mp4: "MP4"
        case .jpgAndMP4: "JPG and MP4"
        }
    }

    /// Full size and high quality. Where it was taken is left out, as from every copy.
    ///
    /// HEIC is a step under the best: there it's still smaller than the JPEG it comes from, which
    /// is what HEIC is for. The step above takes twice the bytes.
    var settings: CompressSettings {
        let format: PhotoSettings.Format = switch self {
        case .jpg, .mp4, .jpgAndMP4: .jpeg
        case .png: .png
        case .heic: .heic
        }
        return CompressSettings(
            video: VideoSettings(sizeLimit: .none, resolution: .original, quality: 5, codec: .h264, frameRate: .original, audio: .keep),
            photo: PhotoSettings(longestSide: .original, format: format, quality: self == .heic ? 4 : 5))
    }

    /// The formats worth offering for some files, going by their names alone, so it's safe during
    /// a drag: those at least one of the files doesn't have yet. Empty when there's nothing to
    /// convert (only MP4s), or something among them that isn't a photo or a video.
    static func offered(for urls: [URL]) -> [Conversion] {
        let kinds = urls.map(MediaKind.of)
        guard !urls.isEmpty, !kinds.contains(nil) else { return [] }
        let offers: [Conversion] = !kinds.contains(.video) ? [.jpg, .png, .heic] : !kinds.contains(.image) ? [.mp4] : [.jpgAndMP4]
        return offers.filter { offer in
            let settings = offer.settings
            return urls.contains { !settings.isFormat(of: $0) }
        }
    }

    /// What stands in for a preset's ID and name in Recent.
    static let recordID = "convert"
    static let recordName = "Converted"
}

nonisolated extension CompressSettings {
    /// Whether a file has the format these settings make, by its name alone.
    func isFormat(of url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return switch MediaKind.of(url) {
        case .video: type == .mpeg4Movie
        case .image: type == photo.format.type
        case nil: false
        }
    }
}
