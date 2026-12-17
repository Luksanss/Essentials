import CoreServices
import Foundation
import ImageIO

/// Finds out what a file is before it's compressed, two ways: `quick` from what the system already
/// knows, without opening the file, and `read` by opening it.
nonisolated enum MediaProbe {
    /// The file's kind and size, plus whatever Spotlight has indexed for it: a video's duration,
    /// its picture's size and whether it has sound. Nil when it isn't a video or an image by its
    /// extension, or isn't a file.
    ///
    /// Nothing here opens the file: the size is a directory lookup and the rest is a question to
    /// the Spotlight index. That matters during a drag, when a file in Desktop, Documents or
    /// Downloads isn't the app's to read yet and opening it would raise macOS's permission prompt.
    /// A file Spotlight hasn't indexed (just recorded, or on a volume without an index) only has
    /// its kind and size.
    static func quick(_ url: URL) -> MediaInfo? {
        guard let kind = MediaKind.of(url), let size = fileSize(url) else { return nil }
        var info = MediaInfo(url: url, kind: kind, bytes: size)
        let names = [kMDItemDurationSeconds, kMDItemPixelWidth, kMDItemPixelHeight, kMDItemOrientation, kMDItemAudioChannelCount]
        guard let item = MDItemCreateWithURL(nil, url as CFURL),
              let attributes = MDItemCopyAttributes(item, names as CFArray) as? [CFString: Any]
        else { return info }

        if let width = (attributes[kMDItemPixelWidth] as? NSNumber)?.intValue,
           let height = (attributes[kMDItemPixelHeight] as? NSNumber)?.intValue, width > 0, height > 0 {
            // Spotlight says whether the picture is shown upright (1) or on its side (0); if the
            // numbers are the stored ones and disagree with that, they're swapped.
            let isPortrait = (attributes[kMDItemOrientation] as? NSNumber).map { $0.intValue == 1 }
            let isSwapped = isPortrait.map { $0 != (height > width) && width != height } ?? false
            info.pixelWidth = isSwapped ? height : width
            info.pixelHeight = isSwapped ? width : height
        }
        if kind == .video, let duration = (attributes[kMDItemDurationSeconds] as? NSNumber)?.doubleValue, duration > 0 {
            info.duration = duration
            // The index lists the channels of a file that has sound, and nothing for one without.
            info.hasAudio = ((attributes[kMDItemAudioChannelCount] as? NSNumber)?.intValue ?? 0) > 0
        }
        return info
    }

    /// The size of the file at `url` as it is on disk now, or nil when there's no file there. It
    /// asks the file system each time: `URL.resourceValues` would answer from what the URL
    /// remembers, which for a file that was just written again is the size it had before.
    static func fileSize(_ url: URL) -> Int64? {
        var status = stat()
        guard stat(url.path(percentEncoded: false), &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return nil }
        return Int64(status.st_size)
    }

    /// The same facts read from the file itself, exactly. Nil when it can't be read as what its
    /// extension says. Only for files the app may open: after a drop, or from a Quick Action.
    static func read(_ url: URL) async -> MediaInfo? {
        guard let kind = MediaKind.of(url), let size = fileSize(url) else { return nil }
        var info = MediaInfo(url: url, kind: kind, bytes: size)
        switch kind {
        case .video:
            guard let opened = try? await VideoCompressor.open(url) else { return nil }
            info.duration = opened.source.duration
            info.pixelWidth = opened.source.width
            info.pixelHeight = opened.source.height
            info.framesPerSecond = opened.source.framesPerSecond
            info.hasAudio = opened.source.audioChannels > 0
        case .image:
            guard let opened = try? PhotoCompressor.open(url) else { return nil }
            info.pixelWidth = opened.width
            info.pixelHeight = opened.height
        }
        return info
    }
}
