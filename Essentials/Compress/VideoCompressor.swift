import AVFoundation
import CoreMedia
import Foundation
import VideoToolbox
import os

/// Makes a video smaller: reads it with AVFoundation, redraws every frame at the planned size and
/// the right way up, and writes an MP4 through the Mac's hardware encoder. It knows nothing about
/// size limits, names or folders; `VideoPlanner` decides the numbers and `CompressRun` the rest.
///
/// The picture goes through a video composition rather than straight from decoder to encoder,
/// because that one step does everything a shared clip needs: it applies the track's rotation (a
/// portrait iPhone clip is stored sideways with a note to turn it, which not every player reads),
/// scales, squares up anamorphic pixels, honours edits, and converts colour. HDR sources are tone
/// mapped to Rec. 709 for H.264, which has no HDR that players agree on; HEVC keeps HDR as 10-bit
/// with the source's transfer curve.
nonisolated enum VideoCompressor {
    /// Whether a source is HDR, and with which curve.
    enum Dynamics: Sendable {
        case standard, hlg, pq
    }

    /// A video that was opened and found readable. It stays with the task that opened it:
    /// AVFoundation's tracks aren't `Sendable`.
    struct Opened {
        let asset: AVURLAsset
        let videoTrack: AVAssetTrack
        /// The audio that plays: enabled tracks, one from each group of alternates.
        let audioTracks: [AVAssetTrack]
        let source: VideoSource
        let duration: CMTime
        /// Turns the track's stored picture into the displayed one, with its corner at zero.
        let displayTransform: CGAffineTransform
        let displaySize: CGSize
        let dynamics: Dynamics
        let isHEVC: Bool
        /// The picture and the sound can go into an MP4 as they are (`copy`): H.264 that plays
        /// everywhere, with one AAC track or none.
        let canCopy: Bool
        let audioSampleRate: Double
        /// When the file says it was shot, as it says it: "2026-10-04T09:41:00+0200".
        let creationDate: String?
    }

    /// Why a video can't be compressed at all.
    enum OpenError: Error {
        /// Not a video AVFoundation can decode, or it has no picture.
        case notAVideo
        /// FairPlay or another protection: it plays, but can't be read.
        case protected
    }

    /// What went wrong while encoding, when AVFoundation didn't say.
    struct EncodeError: Error, CustomStringConvertible {
        let description: String
    }

    /// The original stopped giving frames or sound partway: it opened, but it's damaged or cut
    /// short. `underlying` is what the reader said.
    struct SourceError: Error {
        let underlying: any Error
    }

    // MARK: Opening

    /// Reads the file's tracks and works out what the plan needs. Throws `OpenError`, or whatever
    /// AVFoundation says about a file it can't parse.
    static func open(_ url: URL) async throws -> Opened {
        let asset = AVURLAsset(url: url)
        let (isReadable, isProtected, duration) = try await asset.load(.isReadable, .hasProtectedContent, .duration)
        guard !isProtected else { throw OpenError.protected }
        guard isReadable, duration.isNumeric, duration.seconds > 0 else { throw OpenError.notAVideo }

        var videoTrack: AVAssetTrack?
        for track in try await asset.loadTracks(withMediaType: .video) {
            let (isEnabled, isDecodable) = try await track.load(.isEnabled, .isDecodable)
            if isEnabled, isDecodable {
                videoTrack = track
                break
            }
        }
        guard let videoTrack else { throw OpenError.notAVideo }
        let (naturalSize, transform, nominalRate, dataRate, formats) = try await videoTrack.load(
            .naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate, .formatDescriptions)
        let displayed = CGRect(origin: .zero, size: naturalSize).applying(transform)
        guard displayed.width >= 2, displayed.height >= 2 else { throw OpenError.notAVideo }

        var audioTracks: [AVAssetTrack] = []
        var audioIsAAC = true
        var channels = 0
        var sampleRate = 48_000.0
        let groups = try await asset.load(.trackGroups)
        for track in try await asset.loadTracks(withMediaType: .audio) {
            let (isEnabled, isDecodable, audioFormats) = try await track.load(.isEnabled, .isDecodable, .formatDescriptions)
            guard isEnabled, isDecodable else { continue }
            // Alternates of a track already taken (another language, a spatial mix) would play
            // over it if they were mixed in.
            let isAlternate = groups.contains { group in
                let members = group.trackIDs.map(\.int32Value)
                return members.contains(track.trackID) && audioTracks.contains { members.contains($0.trackID) }
            }
            guard !isAlternate else { continue }
            if let description = audioFormats.first?.audioStreamBasicDescription {
                if audioTracks.isEmpty, description.mSampleRate > 0 { sampleRate = description.mSampleRate }
                channels = max(channels, Int(description.mChannelsPerFrame))
            }
            audioIsAAC = audioIsAAC && !audioFormats.isEmpty && audioFormats.allSatisfy { $0.mediaSubType == .mpeg4AAC }
            audioTracks.append(track)
        }

        // The date is the one piece of the file's metadata a copy keeps. Where it was shot isn't
        // copied, and nothing else is either.
        var creationDate: String?
        if let item = try? await asset.load(.creationDate) {
            if let text = try? await item.load(.stringValue) {
                creationDate = text
            } else if let date = try? await item.load(.dateValue) {
                creationDate = date.formatted(.iso8601)
            }
        }

        let source = VideoSource(
            duration: duration.seconds,
            width: Int(displayed.width.rounded()), height: Int(displayed.height.rounded()),
            framesPerSecond: nominalRate > 0 ? Double(nominalRate) : 30,
            audioChannels: audioTracks.isEmpty ? 0 : max(1, channels),
            videoBitsPerSecond: dataRate > 0 ? Double(dataRate) : nil)
        let dynamics = dynamics(of: formats.first)
        let canCopy = dynamics == .standard && !formats.isEmpty && formats.allSatisfy(AlreadyFits.isPlainH264)
            && audioTracks.count <= 1 && audioIsAAC
        return Opened(
            asset: asset, videoTrack: videoTrack, audioTracks: audioTracks, source: source, duration: duration,
            displayTransform: transform.concatenating(CGAffineTransform(translationX: -displayed.minX, y: -displayed.minY)),
            displaySize: displayed.size, dynamics: dynamics, isHEVC: formats.first?.mediaSubType == .hevc, canCopy: canCopy,
            audioSampleRate: sampleRate, creationDate: creationDate)
    }

    private static func dynamics(of format: CMFormatDescription?) -> Dynamics {
        guard let format,
              let transfer = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
        else { return .standard }
        if transfer == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String { return .hlg }
        if transfer == kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String { return .pq }
        return .standard
    }

    // MARK: Copying

    /// Puts the picture and the sound of `opened`, as they are, into an MP4 at `output`: nothing is
    /// lost, and it takes as long as copying the file. Only for one that `canCopy`. Everything else
    /// in the original (a camera's GPS trail, a second sound, its metadata) stays behind, except
    /// when it was shot. A clip that's stored on its side stays so, with its note to turn it:
    /// turning the pixels would mean encoding them.
    ///
    /// Returns whether the result is what it should be: a whole MP4 that says no place, as long and
    /// as big a picture as what was put in. When it isn't, or AVFoundation wouldn't write it, there's
    /// no file, and the caller encodes instead. Throws only `CancellationError`.
    static func copy(_ opened: Opened, to output: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> Bool {
        guard await !PictureNotes.mayBeIn(opened.videoTrack, of: opened.asset) else { return false }
        do {
            let composition = AVMutableComposition()
            for track in [opened.videoTrack] + opened.audioTracks {
                let (range, transform) = try await track.load(.timeRange, .preferredTransform)
                guard let copy = composition.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { return false }
                try copy.insertTimeRange(range, of: track, at: range.start)
                if track.mediaType == .video { copy.preferredTransform = transform }
            }
            // Not the file's own length: a track that stays behind can be the longest.
            let length = composition.duration.seconds
            guard let made = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else { return false }
            // Used by this call alone; the task beside it only reads how far it is.
            nonisolated(unsafe) let session = made
            session.shouldOptimizeForNetworkUse = true
            if let creationDate = opened.creationDate { session.metadata = [dateItem(creationDate)] }
            let watching = Task {
                for await state in session.states(updateInterval: 0.1) {
                    if case .exporting(let done) = state { progress(done.fractionCompleted) }
                }
            }
            defer { watching.cancel() }
            try await session.export(to: output, as: .mp4)
            try Task.checkCancellation()
            if MP4Outline.isPlainAndPlaceless(output), let copy = try? await open(output),
               abs(copy.source.duration - length) < 0.1, copy.displaySize == opened.displaySize,
               copy.audioTracks.count == opened.audioTracks.count {
                return true
            }
        } catch {
            try? FileManager.default.removeItem(at: output)
            if Task.isCancelled { throw CancellationError() }
            compressLog.notice("Couldn't rewrap a video: \(error.localizedDescription, privacy: .private)")
            return false
        }
        try? FileManager.default.removeItem(at: output)
        return false
    }

    /// When a video was shot, as the one piece of metadata a copy carries.
    private static func dateItem(_ creationDate: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = .commonIdentifierCreationDate
        item.value = creationDate as NSString
        return item
    }

    // MARK: Encoding

    /// Encodes `opened` as `plan` says into `output`, an MP4 with its index at the front, so it
    /// starts playing before it has fully arrived. `progress` gets 0…1 as frames are written. On
    /// any failure, cancellation included, the partial file is removed. Throws `CancellationError`,
    /// `SourceError` when the original can't be read to its end, and otherwise what the writer
    /// failed with.
    static func encode(_ opened: Opened, plan: VideoPlan, to output: URL,
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        let keepsHDR = plan.codec == .hevc && opened.dynamics != .standard
        let reader = try AVAssetReader(asset: opened.asset)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        if let creationDate = opened.creationDate { writer.metadata = [dateItem(creationDate)] }

        let pixelFormat = keepsHDR ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let videoOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: [opened.videoTrack], videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: pixelFormat])
        videoOutput.videoComposition = composition(for: opened, plan: plan, keepsHDR: keepsHDR)
        guard reader.canAdd(videoOutput) else { throw EncodeError(description: "The video can't be read for compressing") }
        let videoProvider = reader.outputProvider(for: videoOutput)

        let videoSettings = videoSettings(for: plan, dynamics: keepsHDR ? opened.dynamics : .standard)
        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
            throw EncodeError(description: "The encoder doesn't take \(plan.width) × \(plan.height) \(plan.codec.label)")
        }
        let videoReceiver = writer.inputReceiver(for: AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings))

        var audioProvider: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>?
        var audioReceiver: AVAssetWriterInput.SampleBufferReceiver?
        if let audio = plan.audio, !opened.audioTracks.isEmpty {
            // 44.1 and 48 kHz are the rates every AAC decoder plays and the encoder takes at any
            // of the plan's bitrates; the reader resamples anything else.
            let sampleRate = opened.audioSampleRate <= 44_100 ? 44_100 : 48_000
            let audioOutput = AVAssetReaderAudioMixOutput(audioTracks: opened.audioTracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: audio.channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = audio.channels == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
            let audioSettings: [String: any Sendable] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: audio.channels,
                AVEncoderBitRateKey: audio.bitsPerSecond,
                AVChannelLayoutKey: Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size),
            ]
            guard reader.canAdd(audioOutput), writer.canApply(outputSettings: audioSettings, forMediaType: .audio) else {
                throw EncodeError(description: "The audio can't be converted to AAC")
            }
            audioProvider = reader.outputProvider(for: audioOutput)
            audioReceiver = writer.inputReceiver(for: AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings))
        }

        try reader.start()
        do {
            try writer.start()
        } catch {
            reader.cancelReading()
            throw error
        }
        writer.startSession(atSourceTime: .zero)
        do {
            // The writer interleaves the tracks and holds one back while the other is behind, so
            // each is fed by its own task. A pump that fails still closes its track, so the other
            // is never left waiting for it; the audio is awaited first because it's the quick one.
            let cap = plan.frameRateCap, duration = opened.duration.seconds
            async let video: Void = pumpVideo(from: videoProvider, to: videoReceiver, cap: cap, duration: duration, progress: progress)
            async let audio: Void = pumpAudio(from: audioProvider, to: audioReceiver)
            try await audio
            try await video
            try Task.checkCancellation()
            await writer.finishWriting()
            guard writer.status == .completed else {
                throw writer.error ?? EncodeError(description: "The file couldn't be finished")
            }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: output)
            if Task.isCancelled { throw CancellationError() }
            // What the writer or the reader died of says more than the pump that noticed, and
            // which of them it was says whose fault it is: the destination's or the original's.
            if let writerError = writer.error { throw writerError }
            if let readerError = reader.error { throw SourceError(underlying: readerError) }
            throw error
        }
    }

    /// Hands the composed frames to the encoder, leaving out those over the frame-rate cap.
    private static func pumpVideo(
        from provider: sending AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>,
        to receiver: sending AVAssetWriterInput.SampleBufferReceiver, cap: Double?, duration: Double,
        progress: @Sendable (Double) -> Void
    ) async throws {
        defer { receiver.finish() }
        var gate = FrameGate(framesPerSecond: cap)
        while let frame = try await provider.next() {
            try Task.checkCancellation()
            let time = frame.presentationTimeStamp.seconds
            guard gate.admits(time) else { continue }
            try await receiver.append(frame)
            if duration > 0, time.isFinite { progress(min(1, max(0, time / duration))) }
        }
    }

    /// Hands the decoded audio to the AAC encoder. Does nothing for a result without audio.
    private static func pumpAudio(
        from provider: sending AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>?,
        to receiver: sending AVAssetWriterInput.SampleBufferReceiver?
    ) async throws {
        guard let provider, let receiver else { return }
        defer { receiver.finish() }
        while let samples = try await provider.next() {
            try Task.checkCancellation()
            try await receiver.append(samples)
        }
    }

    /// One instruction for the whole clip: draw the video track turned upright and scaled to the
    /// plan's size, at the source's own frame times, so a variable frame rate stays as it was.
    private static func composition(for opened: Opened, plan: VideoPlan, keepsHDR: Bool) -> AVVideoComposition {
        let scale = CGAffineTransform(
            scaleX: CGFloat(plan.width) / opened.displaySize.width, y: CGFloat(plan.height) / opened.displaySize.height)
        var layer = AVVideoCompositionLayerInstruction.Configuration(assetTrack: opened.videoTrack)
        layer.setTransform(opened.displayTransform.concatenating(scale), at: .zero)
        let instruction = AVVideoCompositionInstruction(configuration: AVVideoCompositionInstruction.Configuration(
            layerInstructions: [AVVideoCompositionLayerInstruction(configuration: layer)],
            timeRange: CMTimeRange(start: .zero, duration: opened.duration)))
        let colour = colour(for: keepsHDR ? opened.dynamics : .standard)
        return AVVideoComposition(configuration: AVVideoComposition.Configuration(
            colorPrimaries: colour.primaries, colorTransferFunction: colour.transfer, colorYCbCrMatrix: colour.matrix,
            frameDuration: CMTime(seconds: 1 / max(1, plan.framesPerSecond), preferredTimescale: 60_000),
            instructions: [instruction],
            renderSize: CGSize(width: plan.width, height: plan.height),
            sourceTrackIDForFrameTiming: opened.videoTrack.trackID))
    }

    /// The colour a result is in: Rec. 709, or BT.2020 with the source's HDR curve.
    private static func colour(for dynamics: Dynamics) -> (primaries: String, transfer: String, matrix: String) {
        switch dynamics {
        case .standard: (AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrix_ITU_R_709_2)
        case .hlg: (AVVideoColorPrimaries_ITU_R_2020, AVVideoTransferFunction_ITU_R_2100_HLG, AVVideoYCbCrMatrix_ITU_R_2020)
        case .pq: (AVVideoColorPrimaries_ITU_R_2020, AVVideoTransferFunction_SMPTE_ST_2084_PQ, AVVideoYCbCrMatrix_ITU_R_2020)
        }
    }

    private static func videoSettings(for plan: VideoPlan, dynamics: Dynamics) -> [String: any Sendable] {
        let colour = colour(for: dynamics)
        var compression: [String: any Sendable] = [
            AVVideoAverageBitRateKey: plan.videoBitsPerSecond,
            AVVideoExpectedSourceFrameRateKey: plan.framesPerSecond,
            // A keyframe at least every three seconds: seeking stays quick, and a low bitrate
            // isn't spent on keyframes.
            AVVideoMaxKeyFrameIntervalDurationKey: 3.0,
            AVVideoAllowFrameReorderingKey: true,
        ]
        switch plan.codec {
        case .h264:
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
            compression[AVVideoH264EntropyModeKey] = AVVideoH264EntropyModeCABAC
        case .hevc:
            compression[AVVideoProfileLevelKey] = (dynamics == .standard
                ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_HEVC_Main10_AutoLevel) as String
        }
        return [
            AVVideoCodecKey: (plan.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264).rawValue,
            AVVideoWidthKey: plan.width,
            AVVideoHeightKey: plan.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: colour.primaries,
                AVVideoTransferFunctionKey: colour.transfer,
                AVVideoYCbCrMatrixKey: colour.matrix,
            ],
            AVVideoCompressionPropertiesKey: compression,
        ]
    }
}

/// Thins frames to a frame-rate cap. It keeps the frames nearest an even grid at the cap's spacing,
/// so 60 becomes 30 by taking every other frame and 24 by taking two of every five, and it never
/// adds or moves one: a kept frame keeps its own time.
nonisolated struct FrameGate {
    private let interval: Double?
    private var nextDue = -Double.infinity

    /// `framesPerSecond` nil lets every frame through.
    init(framesPerSecond: Double?) {
        interval = framesPerSecond.map { 1 / $0 }
    }

    /// Whether the frame shown at `time` (seconds) is kept. Call once per frame, in order.
    mutating func admits(_ time: Double) -> Bool {
        guard let interval, time.isFinite else { return true }
        // A frame a sliver early is on time: timestamps are rounded to the file's time scale.
        guard time >= nextDue - interval * 0.05 else { return false }
        // After a gap in the source the grid starts again at this frame.
        nextDue = time - nextDue > interval ? time + interval : nextDue + interval
        return true
    }
}
