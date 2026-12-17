import Foundation
import os

/// The Compressor's log. File names are private; sizes, durations and settings are public.
nonisolated let compressLog = Logger(subsystem: "com.luksanss.Essentials", category: "compress")

/// The real compressor: videos through AVFoundation and the Mac's hardware encoders
/// (`VideoCompressor`), photos through ImageIO (`PhotoCompressor`). Everything happens on this
/// Mac; nothing here opens a network connection.
///
/// It keeps nothing between requests: each gets a session of its own, and the estimates are
/// arithmetic.
final class MediaCompressor: CompressService {
    private let tuning: CompressTuning

    /// The app passes nothing; see `CompressTuning` for what the tests pass.
    init(tuning: CompressTuning = CompressTuning()) {
        self.tuning = tuning
    }

    nonisolated func quickInfo(for url: URL) async -> MediaInfo? {
        await Self.quick(url)
    }

    nonisolated func probe(_ url: URL) async -> MediaInfo? {
        await Self.read(url)
    }

    /// See `CompressEstimate`. For a video whose size limit can't be met, this is the smallest it
    /// could get, which is over the limit.
    nonisolated func estimatedBytes(for info: MediaInfo, settings: CompressSettings) -> Int64 {
        CompressEstimate.bytes(for: info, settings: settings)
    }

    func makeSession(for request: CompressRequest) -> CompressSession {
        MediaCompressSession(request: request, tuning: tuning)
    }

    // Asking Spotlight and opening a file both wait on other processes or the disk, so neither
    // runs on the caller's actor, which is the main one.

    @concurrent private nonisolated static func quick(_ url: URL) async -> MediaInfo? {
        MediaProbe.quick(url)
    }

    @concurrent private nonisolated static func read(_ url: URL) async -> MediaInfo? {
        await MediaProbe.read(url)
    }
}

/// One request's compression. It lives on the main actor like the rest of the app, but only to
/// hand events over in order: the work itself is `CompressRun`, off the main actor.
final class MediaCompressSession: CompressSession {
    private let request: CompressRequest
    private let tuning: CompressTuning
    private var hasStarted = false

    init(request: CompressRequest, tuning: CompressTuning = CompressTuning()) {
        self.request = request
        self.tuning = tuning
    }

    func run(onEvent: @escaping @MainActor (CompressEvent) -> Void) async throws -> CompressResult {
        guard !hasStarted else {
            throw CompressFailure.failed(name: request.items.first?.lastPathComponent ?? "", detail: "This compression already ran")
        }
        hasStarted = true
        // Events go through one stream to one main-actor task, so they arrive in the order they
        // were reported, and all of them before `run` returns or throws.
        let (events, continuation) = AsyncStream.makeStream(of: CompressEvent.self)
        let delivery = Task {
            for await event in events { onEvent(event) }
        }
        let outcome: Result<CompressResult, any Error>
        do {
            outcome = .success(try await CompressRun.perform(request, progress: CompressProgress(events: continuation), tuning: tuning))
        } catch {
            outcome = .failure(error)
        }
        continuation.finish()
        await delivery.value
        return try outcome.get()
    }
}
