// The compressor tests' fixtures: videos and photos made on the spot, so the tests need no media
// in the repository and nothing personal ever gets into one. Everything here is synthetic.

import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: Videos

/// One synthetic video: a moving pattern under fresh noise in every frame, which is what makes a
/// hardware encoder spend its bitrate as it would on camera footage, plus a tone on each channel.
nonisolated struct VideoFixture: Sendable {
    var name: String
    /// As encoded, before `rotation`.
    var width: Int
    var height: Int
    var framesPerSecond: Double = 30
    var seconds: Double
    /// Degrees the track's transform turns the picture when it's played: 90 makes a landscape
    /// encoding a portrait clip, as an iPhone held upright records.
    var rotation: Int = 0
    /// 0 for a silent clip.
    var audioChannels: Int = 2
    var codec: AVVideoCodecType = .h264
    /// 10-bit HEVC in BT.2020 with the HLG curve, as an iPhone's HDR video is.
    var isHDR = false
    /// With `isHDR`: the PQ curve (HDR10) instead of HLG.
    var usesPQ = false
    /// A second audio track of loud noise. `isAlternate` marks it as an alternate of the first,
    /// which a player wouldn't play (as the spatial mix next to an iPhone clip's stereo track);
    /// without it both tracks play together.
    var hasSecondAudioTrack = false
    var isAlternate = false
    /// When and where it was "shot", in the file's metadata, as a phone writes them.
    var hasCaptureMetadata = false
    /// Frame times that wander around the nominal rate, as a screen recording's do.
    var hasVariableTiming = false
    var bitsPerSecond: Int
    /// How strong the per-frame noise is, in 8-bit levels either way.
    var noise: Int = 6
}

nonisolated enum FixtureError: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let detail): detail
        }
    }
}

nonisolated enum Fixtures {
    /// What a fixture with capture metadata says: when it was shot, and at the Eiffel Tower (a
    /// place, but nobody's).
    static let captureMoment = "2026-10-04T09:41:00+0200"
    static let capturePlace = "+48.8584+002.2945+035.000/"

    /// Writes `fixture` into `folder` and returns where it is.
    @concurrent static func makeVideo(_ fixture: VideoFixture, in folder: URL) async throws -> URL {
        let url = folder.appending(path: fixture.name)
        try? FileManager.default.removeItem(at: url)
        let isMP4 = url.pathExtension.lowercased() == "mp4"
        let writer = try AVAssetWriter(outputURL: url, fileType: isMP4 ? .mp4 : .mov)

        var compression: [String: any Sendable] = [
            AVVideoAverageBitRateKey: fixture.bitsPerSecond,
            AVVideoExpectedSourceFrameRateKey: fixture.framesPerSecond,
            AVVideoMaxKeyFrameIntervalDurationKey: 2.0,
        ]
        var colour: [String: any Sendable] = [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ]
        if fixture.isHDR {
            compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
            colour = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: fixture.usesPQ ? AVVideoTransferFunction_SMPTE_ST_2084_PQ : AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        let codec = fixture.isHDR ? AVVideoCodecType.hevc : fixture.codec
        var settings: [String: any Sendable] = [
            AVVideoCodecKey: codec.rawValue,
            AVVideoWidthKey: fixture.width,
            AVVideoHeightKey: fixture.height,
            AVVideoColorPropertiesKey: colour,
        ]
        // Only the H.264 and HEVC encoders take a bitrate; the others (ProRes, for a source with
        // odd sides) are left to their defaults.
        if codec == .h264 || codec == .hevc { settings[AVVideoCompressionPropertiesKey] = compression }
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw FixtureError.failed("\(fixture.name): the writer doesn't take these settings")
        }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.transform = CGAffineTransform(rotationAngle: CGFloat(fixture.rotation) * .pi / 180)
        let pixelFormat = fixture.isHDR ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let attributes = CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: pixelFormat),
            size: CVImageSize(width: fixture.width, height: fixture.height))
        let videoReceiver = writer.inputPixelBufferReceiver(for: videoInput, pixelBufferAttributes: attributes)

        var audioReceiver: AVAssetWriterInput.SampleBufferReceiver?
        var secondReceiver: AVAssetWriterInput.SampleBufferReceiver?
        if fixture.audioChannels > 0 {
            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = fixture.audioChannels == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
            let audioSettings: [String: any Sendable] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: fixture.audioChannels,
                AVEncoderBitRateKey: fixture.audioChannels == 1 ? 96_000 : 192_000,
                AVChannelLayoutKey: Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size),
            ]
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            audioReceiver = writer.inputReceiver(for: audioInput)
            if fixture.hasSecondAudioTrack {
                let secondInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                secondReceiver = writer.inputReceiver(for: secondInput)
                if fixture.isAlternate {
                    let group = AVAssetWriterInputGroup(inputs: [audioInput, secondInput], defaultInput: audioInput)
                    guard writer.canAdd(group) else { throw FixtureError.failed("\(fixture.name): the tracks can't be alternates") }
                    writer.add(group)
                }
            }
        }
        if fixture.hasCaptureMetadata {
            let date = AVMutableMetadataItem()
            date.identifier = .quickTimeMetadataCreationDate
            date.value = captureMoment as NSString
            let place = AVMutableMetadataItem()
            place.identifier = .quickTimeMetadataLocationISO6709
            place.value = capturePlace as NSString
            writer.metadata = [date, place]
        }

        try writer.start()
        writer.startSession(atSourceTime: .zero)
        // The writer interleaves the two tracks, so each has to be fed while the other is.
        async let video: Void = appendFrames(of: fixture, to: videoReceiver)
        async let audio: Void = appendTone(of: fixture, to: audioReceiver, isNoise: false)
        async let second: Void = appendTone(of: fixture, to: secondReceiver, isNoise: true)
        do {
            _ = try await (video, audio, second)
        } catch {
            writer.cancelWriting()
            throw error
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw FixtureError.failed("\(fixture.name): \(writer.error.map { "\($0)" } ?? "the writer didn't finish")")
        }
        return url
    }

    /// When each frame is shown: evenly, or wandering by up to 40 % of a frame either way.
    static func frameTimes(of fixture: VideoFixture) -> [CMTime] {
        let count = max(1, Int((fixture.seconds * fixture.framesPerSecond).rounded()))
        var random = Noise(seed: 77)
        return (0..<count).map { index in
            var seconds = Double(index) / fixture.framesPerSecond
            if fixture.hasVariableTiming, index > 0 {
                seconds += (Double(random.next() % 800) / 1000 - 0.4) / fixture.framesPerSecond
            }
            return CMTime(value: CMTimeValue((seconds * 60_000).rounded()), timescale: 60_000)
        }
    }

    private static func appendFrames(of fixture: VideoFixture, to receiver: sending AVAssetWriterInput.PixelBufferReceiver) async throws {
        guard let pool = receiver.pixelBufferPool else { throw FixtureError.failed("\(fixture.name): no pixel buffer pool") }
        let painter = FramePainter(fixture: fixture)
        for (index, time) in frameTimes(of: fixture).enumerated() {
            var buffer = try pool.makeMutablePixelBuffer()
            painter.paint(frame: index, into: &buffer)
            try await receiver.append(CVReadOnlyPixelBuffer(buffer), with: time)
        }
        receiver.finish()
    }

    /// A 440 Hz tone on the left and 660 Hz on the right under a steady hiss, in tenths of a
    /// second. The hiss is what makes the AAC encoder use the bitrate it's given: a pure tone
    /// takes almost none.
    /// `isNoise` makes it loud noise and nothing else, for the second track.
    private static func appendTone(of fixture: VideoFixture, to receiver: sending AVAssetWriterInput.SampleBufferReceiver?,
                                   isNoise: Bool) async throws {
        guard let receiver else { return }
        let channels = fixture.audioChannels
        let rate = 48_000
        let description = AudioStreamBasicDescription(
            mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: UInt32(2 * channels), mFramesPerPacket: 1, mBytesPerFrame: UInt32(2 * channels),
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 16, mReserved: 0)
        let format = try CMAudioFormatDescription(audioStreamBasicDescription: description)
        let total = Int(fixture.seconds * Double(rate))
        let chunk = rate / 10
        var random = Noise(seed: 404)
        var written = 0
        while written < total {
            let count = min(chunk, total - written)
            var samples = [Int16](repeating: 0, count: count * channels)
            for frame in 0..<count {
                let time = Double(written + frame) / Double(rate)
                for channel in 0..<channels {
                    let frequency = channel == 0 ? 440.0 : 660.0
                    let hiss = Double(Int(random.next() % 8001) - 4000)
                    samples[frame * channels + channel] = isNoise ? Int16(hiss * 7) : Int16(7000 * sin(2 * .pi * frequency * time) + hiss)
                }
            }
            var block = CMMutableDataBlockBuffer(count: samples.count * 2)
            samples.withUnsafeBytes { block.replaceSubrange(0..<$0.count, with: $0) }
            let sample = CMReadySampleBuffer(
                audioDataBuffer: CMReadOnlyDataBlockBuffer(block), formatDescription: format, sampleCount: count,
                presentationTimeStamp: CMTime(value: CMTimeValue(written), timescale: CMTimeScale(rate)))
            try await receiver.append(CMReadySampleBuffer<CMSampleBuffer.DynamicContent>(sample))
            written += count
        }
        receiver.finish()
    }
}

/// A small, fast, repeatable random source: the fixtures come out the same on every run.
nonisolated struct Noise {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

/// Paints a fixture's frames: a plaid that drifts, a checkered box that crosses it, a bright block
/// in the encoded picture's top-left corner and a dark one bottom-right (so a test can tell which
/// way up a result is), and noise that's new in every frame.
nonisolated struct FramePainter {
    let fixture: VideoFixture
    private let noise: [Int8]
    private static let noiseMask = (1 << 22) - 1

    init(fixture: VideoFixture) {
        self.fixture = fixture
        var random = Noise(seed: 2026)
        let amplitude = max(0, fixture.noise)
        noise = (0...Self.noiseMask).map { _ in
            amplitude == 0 ? 0 : Int8(Int(random.next() % UInt64(2 * amplitude + 1)) - amplitude)
        }
    }

    func paint(frame: Int, into buffer: inout CVMutablePixelBuffer) {
        let width = fixture.width, height = fixture.height
        let isDeep = fixture.isHDR
        let time = Double(frame) / fixture.framesPerSecond
        // The plaid: a column wave and a row wave, each sliding a few pixels a frame.
        let columns = (0..<width).map { Int32(118 + 46 * sin((Double($0) + 180 * time) / 37)) }
        let rows = (0..<height).map { Int32(34 * sin((Double($0) - 110 * time) / 53)) }
        let chromaColumns = (0..<(width + 1) / 2).map { UInt8(128 + 38 * sin((Double($0) + 60 * time) / 61)) }
        let chromaRows = (0..<(height + 1) / 2).map { UInt8(128 + 38 * cos((Double($0) + 45 * time) / 47)) }
        let boxSize = min(width, max(16, height / 5))
        let boxX = Int(time * Double(width) / 4) % max(1, width - boxSize)
        let boxY = height / 2 - boxSize / 2 + Int(Double(height) / 6 * sin(time * 2))
        let markerWidth = width / 8, markerHeight = height / 8
        var random = Noise(seed: UInt64(frame) &+ 11)
        var line = [UInt8](repeating: 0, count: width)

        buffer.accessUnsafeMutableRawPlaneBytes { planes in
            guard planes.count == 2, let luma = planes[0].bytes.baseAddress, let chroma = planes[1].bytes.baseAddress else { return }
            let lumaStride = planes[0].properties.bytesPerRow, chromaStride = planes[1].properties.bytesPerRow
            noise.withUnsafeBufferPointer { noise in
                for y in 0..<height {
                    // Each row takes its noise from a different place in the table, so no two
                    // frames have the same grain.
                    let offset = Int(truncatingIfNeeded: random.next()) & Self.noiseMask
                    let start = min(offset, noise.count - width)
                    let rowValue = rows[y]
                    for x in 0..<width {
                        let value = columns[x] + rowValue + Int32(noise[start + x])
                        line[x] = UInt8(min(235, max(16, value)))
                    }
                    if y >= boxY && y < boxY + boxSize {
                        for x in boxX..<boxX + boxSize {
                            let value = Int32(((x - boxX) / 8 + (y - boxY) / 8) % 2 == 0 ? 200 : 50) + Int32(noise[start + x])
                            line[x] = UInt8(min(235, max(16, value)))
                        }
                    }
                    if y < markerHeight { for x in 0..<markerWidth { line[x] = 235 } }
                    if y >= height - markerHeight { for x in (width - markerWidth)..<width { line[x] = 16 } }
                    let row = luma + y * lumaStride
                    if isDeep {
                        let deep = row.assumingMemoryBound(to: UInt16.self)
                        for x in 0..<width { deep[x] = UInt16(line[x]) << 8 }
                    } else {
                        line.withUnsafeBytes { bytes in
                            if let base = bytes.baseAddress { row.copyMemory(from: base, byteCount: width) }
                        }
                    }
                }
            }
            for y in 0..<(height + 1) / 2 {
                let row = chroma + y * chromaStride
                let red = chromaRows[y]
                if isDeep {
                    let deep = row.assumingMemoryBound(to: UInt16.self)
                    for x in 0..<(width + 1) / 2 {
                        deep[x * 2] = UInt16(chromaColumns[x]) << 8
                        deep[x * 2 + 1] = UInt16(red) << 8
                    }
                } else {
                    let plain = row.assumingMemoryBound(to: UInt8.self)
                    for x in 0..<(width + 1) / 2 {
                        plain[x * 2] = chromaColumns[x]
                        plain[x * 2 + 1] = red
                    }
                }
            }
        }
    }
}

// MARK: Photos

/// One synthetic photo: a sky-like gradient, a few discs, a patch of fine stripes, blotches at
/// several scales (real photos have detail at every scale, which is why they stay heavy when
/// they're shrunk) and a little sensor-like noise, with the metadata a phone writes: a capture
/// date, a camera, a place, and an orientation tag that turns the stored picture.
nonisolated struct PhotoFixture: Sendable {
    var name: String
    /// As stored, before `orientation`.
    var width: Int
    var height: Int
    var type: UTType = .jpeg
    /// The Exif orientation: 1 is upright, 6 means "turn a quarter clockwise to display".
    var orientation: Int = 6
    var hasLocation = true
    /// Display P3, as an iPhone's photos are, instead of sRGB.
    var isWideColor = false
    /// A transparent hole in the middle (PNG).
    var hasAlpha = false
    var quality: Double = 0.9
    var noise: Int = 5
}

extension Fixtures {
    static let captureDate = "2026:10:04 09:41:00"

    /// Writes `fixture` into `folder` and returns where it is.
    static func makePhoto(_ fixture: PhotoFixture, in folder: URL) throws -> URL {
        let url = folder.appending(path: fixture.name)
        try? FileManager.default.removeItem(at: url)
        let width = fixture.width, height = fixture.height
        let name = fixture.isWideColor ? CGColorSpace.displayP3 : CGColorSpace.sRGB
        guard let space = CGColorSpace(name: name),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: (fixture.hasAlpha ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue),
              let base = context.data
        else { throw FixtureError.failed("\(fixture.name): no bitmap") }

        var random = Noise(seed: UInt64(width) &* 31 &+ UInt64(height))
        let pixels = base.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let discs: [(x: Double, y: Double, radius: Double, colour: (Int, Int, Int))] = [
            (0.3, 0.6, 0.18, (220, 60, 50)), (0.7, 0.35, 0.12, (40, 160, 90)), (0.55, 0.75, 0.1, (250, 200, 40)),
        ]
        let markerWidth = width / 8, markerHeight = height / 8
        // Blotches: a grid of random levels at each of three scales.
        let scales = fixture.noise == 0 ? [] : [(size: 48, strength: 14), (size: 12, strength: 9), (size: 3, strength: 6)]
        let grids: [(size: Int, columns: Int, levels: [Int8])] = scales.map { scale in
            let columns = width / scale.size + 1, rows = height / scale.size + 1
            let levels = (0..<columns * rows).map { _ in Int8(Int(random.next() % UInt64(2 * scale.strength + 1)) - scale.strength) }
            return (scale.size, columns, levels)
        }
        for y in 0..<height {
            let v = Double(y) / Double(height)
            for x in 0..<width {
                let u = Double(x) / Double(width)
                var red = Int(70 + 90 * v + 30 * u), green = Int(120 + 70 * v), blue = Int(210 - 80 * v)
                for grid in grids {
                    let level = Int(grid.levels[(y / grid.size) * grid.columns + x / grid.size])
                    red += level; green += level; blue += level
                }
                for disc in discs {
                    let dx = (u - disc.x) * Double(width) / Double(height), dy = v - disc.y
                    if dx * dx + dy * dy < disc.radius * disc.radius { (red, green, blue) = disc.colour }
                }
                // A patch of fine stripes: detail that costs a JPEG bytes, as foliage does.
                if u > 0.62 && u < 0.92 && v > 0.6 && v < 0.9, (x / 3 + y / 5) % 2 == 0 { red -= 50; green -= 50; blue -= 50 }
                var alpha = 255
                if x < markerWidth && y < markerHeight {
                    (red, green, blue) = (255, 255, 255)
                } else if x >= width - markerWidth && y >= height - markerHeight {
                    (red, green, blue) = (0, 0, 0)
                } else {
                    let grain = fixture.noise == 0 ? 0 : Int(random.next() % UInt64(2 * fixture.noise + 1)) - fixture.noise
                    red += grain; green += grain; blue += grain
                    if fixture.hasAlpha, abs(u - 0.5) < 0.1, abs(v - 0.3) < 0.1 { (red, green, blue, alpha) = (0, 0, 0, 0) }
                }
                let offset = (y * width + x) * 4
                pixels[offset] = UInt8(min(255, max(0, red)))
                pixels[offset + 1] = UInt8(min(255, max(0, green)))
                pixels[offset + 2] = UInt8(min(255, max(0, blue)))
                pixels[offset + 3] = UInt8(alpha)
            }
        }
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, fixture.type.identifier as CFString, 1, nil)
        else { throw FixtureError.failed("\(fixture.name): no image destination") }
        var properties: [CFString: Any] = [
            kCGImagePropertyOrientation: fixture.orientation,
            kCGImageDestinationLossyCompressionQuality: fixture.quality,
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: captureDate,
                kCGImagePropertyExifLensModel: "Synthetic 26mm f/1.8",
            ] as [CFString: Any],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Essentials Tests",
                kCGImagePropertyTIFFModel: "Synthetic Camera",
            ] as [CFString: Any],
        ]
        if fixture.hasLocation {
            // The Eiffel Tower: a place, but nobody's.
            properties[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: 48.8584, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 2.2945, kCGImagePropertyGPSLongitudeRef: "E",
            ] as [CFString: Any]
            properties[kCGImagePropertyIPTCDictionary] = [kCGImagePropertyIPTCCity: "Paris"] as [CFString: Any]
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.failed("\(fixture.name): couldn't be written") }
        return url
    }
}
