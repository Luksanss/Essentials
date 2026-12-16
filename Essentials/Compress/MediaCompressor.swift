import Foundation

/// A placeholder, so everything else builds: the real compressor replaces this file.
final class MediaCompressor: CompressService {
    nonisolated func quickInfo(for url: URL) async -> MediaInfo? { nil }
    nonisolated func probe(_ url: URL) async -> MediaInfo? { nil }
    nonisolated func estimatedBytes(for info: MediaInfo, settings: CompressSettings) -> Int64 { info.bytes }

    func makeSession(for request: CompressRequest) -> CompressSession {
        fatalError("The compressor isn't built yet")
    }
}
