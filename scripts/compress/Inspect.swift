// What the compressor tests look at in a file: a video's tracks and frame times, which corner of
// its picture is bright, and a photo's size and metadata.

import AVFoundation
import CoreMedia
import CryptoKit
import Foundation
import ImageIO

/// What a video file holds, as a player would show it.
nonisolated struct VideoFacts: Sendable {
    var bytes: Int64 = 0
    var seconds: Double = 0
    /// "avc1", "hvc1".
    var videoCodec = ""
    /// As stored, and whether the track's transform is the identity (nothing left for a player to turn).
    var width = 0
    var height = 0
    var isUpright = true
    /// As displayed.
    var displayWidth = 0
    var displayHeight = 0
    var framesPerSecond: Double = 0
    var videoBitsPerSecond: Double = 0
    /// "ITU_R_709_2", "ITU_R_2100_HLG"…
    var transferFunction = ""
    var colorPrimaries = ""
    var bitsPerComponent = 8
    var audioCodec = ""
    var audioChannels = 0
    var audioSampleRate: Double = 0
    var audioBitsPerSecond: Double = 0
    var audioTracks = 0
    /// Whether the index ('moov') comes before the media, so the file can start playing as it arrives.
    var isFastStart = false
    /// When the file says it was shot.
    var creationDate: Date?
    /// Whether the file's metadata says where.
    var hasLocation = false
}

nonisolated enum Inspect {
    /// The file's size on disk now, or -1 when it isn't there. Not through `URL.resourceValues`,
    /// which remembers an earlier answer.
    static func fileSize(_ url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return (attributes?[.size] as? NSNumber)?.int64Value ?? -1
    }

    static func sha256(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 4 << 20), !data.isEmpty { hasher.update(data: data) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func fourCC(_ value: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8((value >> $0) & 0xFF) }, encoding: .ascii) ?? "?"
    }

    @concurrent static func video(_ url: URL) async throws -> VideoFacts {
        var facts = VideoFacts()
        facts.bytes = fileSize(url)
        let asset = AVURLAsset(url: url)
        facts.seconds = try await asset.load(.duration).seconds
        for track in try await asset.load(.tracks) {
            let (size, transform, rate, bits, formats) = try await track.load(
                .naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate, .formatDescriptions)
            guard let format = formats.first else { continue }
            if track.mediaType == .video {
                facts.videoCodec = fourCC(format.mediaSubType.rawValue)
                facts.width = Int(size.width)
                facts.height = Int(size.height)
                facts.isUpright = transform.isIdentity
                let displayed = CGRect(origin: .zero, size: size).applying(transform)
                facts.displayWidth = Int(displayed.width.rounded())
                facts.displayHeight = Int(displayed.height.rounded())
                facts.framesPerSecond = Double(rate)
                facts.videoBitsPerSecond = Double(bits)
                facts.transferFunction = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String ?? ""
                facts.colorPrimaries = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries) as? String ?? ""
                if let depth = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_BitsPerComponent) as? Int {
                    facts.bitsPerComponent = depth
                }
            } else if track.mediaType == .audio {
                facts.audioTracks += 1
                facts.audioCodec = fourCC(format.mediaSubType.rawValue)
                facts.audioChannels = Int(format.audioStreamBasicDescription?.mChannelsPerFrame ?? 0)
                facts.audioSampleRate = format.audioStreamBasicDescription?.mSampleRate ?? 0
                facts.audioBitsPerSecond = Double(bits)
            }
        }
        facts.isFastStart = try isFastStart(url)
        if let creation = try await asset.load(.creationDate) { facts.creationDate = try await creation.load(.dateValue) }
        for format in try await asset.load(.availableMetadataFormats) {
            for item in try await asset.loadMetadata(for: format) {
                let identifier = item.identifier?.rawValue.lowercased() ?? ""
                // Apple's key, QuickTime's ©xyz, and the loci box an MP4 has instead.
                if ["location", "xyz", "loci"].contains(where: identifier.contains) { facts.hasLocation = true }
            }
        }
        return facts
    }

    /// How loud the file's first audio track is: the root mean square of its samples, on a 16-bit scale.
    @concurrent static func loudness(_ url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return 0 }
        let reader = try AVAssetReader(asset: asset)
        let provider = reader.outputProvider(for: AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]))
        try reader.start()
        var sum = 0.0, count = 0
        while let buffer = try await provider.next() {
            guard let samples = CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(buffer) else { continue }
            Data(samples.content).withUnsafeBytes { raw in
                for sample in raw.bindMemory(to: Int16.self) {
                    sum += Double(sample) * Double(sample)
                    count += 1
                }
            }
        }
        return count > 0 ? (sum / Double(count)).squareRoot() : 0
    }

    /// Walks the file's top-level boxes: true when 'moov' comes before 'mdat'.
    static func isFastStart(_ url: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var offset: UInt64 = 0
        let end = try handle.seekToEnd()
        while offset + 8 <= end {
            try handle.seek(toOffset: offset)
            guard let header = try handle.read(upToCount: 16), header.count >= 8 else { return false }
            var size = UInt64(header[0]) << 24 | UInt64(header[1]) << 16 | UInt64(header[2]) << 8 | UInt64(header[3])
            let type = String(bytes: header[4..<8], encoding: .ascii) ?? ""
            if size == 1, header.count >= 16 { size = header[8..<16].reduce(0) { $0 << 8 | UInt64($1) } }
            if type == "moov" { return true }
            if type == "mdat" { return false }
            if size < 8 { return false }
            offset += size
        }
        return false
    }

    /// When each of the video's frames is shown, in seconds, in order. The frames are decoded, so
    /// these are the times a player would show them at.
    @concurrent static func frameTimes(_ url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        let provider = reader.outputProvider(for: AVAssetReaderTrackOutput(
            track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]))
        try reader.start()
        var times: [Double] = []
        while let sample = try await provider.next() {
            let time = sample.presentationTimeStamp.seconds
            if time.isFinite { times.append(time) }
        }
        return times.sorted()
    }

    /// A fingerprint of the picture's and the sound's data as they're stored, without decoding
    /// them: the same for two files only if nothing was encoded in between.
    @concurrent static func streams(_ url: URL) async throws -> [String] {
        let asset = AVURLAsset(url: url)
        var prints: [String] = []
        for type in [AVMediaType.video, .audio] {
            guard let track = try await asset.loadTracks(withMediaType: type).first else { continue }
            let reader = try AVAssetReader(asset: asset)
            let provider = reader.outputProvider(for: AVAssetReaderTrackOutput(track: track, outputSettings: nil))
            try reader.start()
            var hasher = SHA256()
            while let buffer = try await provider.next() {
                if let samples = CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(buffer) { hasher.update(data: Data(samples.content)) }
            }
            prints.append(hasher.finalize().map { String(format: "%02x", $0) }.joined())
        }
        return prints
    }

    /// The video's frame at `seconds` the way a player shows it, as 8-bit grey levels, `side` × `side`.
    @concurrent static func frame(_ url: URL, at seconds: Double = 0, side: Int = 64) async throws -> [UInt8] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        return grey(image, side: side)
    }

    /// `image` squeezed into `side` × `side` grey levels, row by row from the top.
    static func grey(_ image: CGImage, side: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: side * side)
        pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return pixels
    }

    /// The mean grey level of each corner of a `side` × `side` picture: top-left, top-right,
    /// bottom-left, bottom-right. The fixtures are brightest top-left and darkest bottom-right.
    static func corners(_ pixels: [UInt8], side: Int) -> [Double] {
        let span = max(1, side / 10)
        func mean(_ x0: Int, _ y0: Int) -> Double {
            var sum = 0
            for y in y0..<y0 + span { for x in x0..<x0 + span { sum += Int(pixels[y * side + x]) } }
            return Double(sum) / Double(span * span)
        }
        return [mean(0, 0), mean(side - span, 0), mean(0, side - span), mean(side - span, side - span)]
    }
}

/// What an image file holds.
nonisolated struct PhotoFacts: Sendable {
    var bytes: Int64 = 0
    /// "public.jpeg", "public.heic", "public.png".
    var type = ""
    /// As stored.
    var width = 0
    var height = 0
    /// The orientation tag; 1 when there's none.
    var orientation = 1
    var hasLocation = false
    var city: String?
    var captureDate: String?
    var cameraModel: String?
    /// "Display P3", "sRGB IEC61966-2.1".
    var profileName: String?
    var hasAlpha = false
}

extension Inspect {
    static func photo(_ url: URL) throws -> PhotoFacts {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { throw FixtureError.failed("\(url.lastPathComponent) isn't an image") }
        var facts = PhotoFacts()
        facts.bytes = fileSize(url)
        facts.type = CGImageSourceGetType(source) as String? ?? ""
        facts.width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        facts.height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        facts.orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        facts.hasLocation = properties[kCGImagePropertyGPSDictionary] != nil
        facts.city = (properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any])?[kCGImagePropertyIPTCCity] as? String
        facts.captureDate = (properties[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String
        facts.cameraModel = (properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String
        facts.profileName = properties[kCGImagePropertyProfileName] as? String
        facts.hasAlpha = properties[kCGImagePropertyHasAlpha] as? Bool ?? false
        return facts
    }

    /// Every pixel of the photo as it's stored, in 8-bit RGB.
    static func pixels(_ url: URL) throws -> Data {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw FixtureError.failed("\(url.lastPathComponent) isn't an image") }
        var pixels = Data(count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return pixels
    }

    /// The photo the way a viewer shows it (orientation applied), as `side` × `side` grey levels.
    static func picture(_ url: URL, side: Int = 64) throws -> [UInt8] {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw FixtureError.failed("\(url.lastPathComponent) isn't an image") }
        return grey(image, side: side)
    }
}
