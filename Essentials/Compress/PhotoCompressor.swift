import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes a photo smaller with ImageIO: decodes it at the size it's wanted, the right way up, and
/// encodes it as JPEG, HEIC or PNG. The result is built in memory, so nothing is on disk until it
/// is whole and known to fit.
///
/// **What stays and what goes.** The colour profile stays (the pixels keep their colour space, and
/// ImageIO embeds it), and so do the capture date, the camera and the exposure (the Exif and TIFF
/// blocks). The orientation is applied to the pixels and the tag reset, so the copy looks right
/// even where the tag is ignored. Where the photo was taken (the GPS block and IPTC's place names)
/// goes unless the settings keep it. Maker notes, embedded thumbnails and XMP aren't carried over,
/// and an HDR gain map isn't either: the copy is the standard-range picture.
///
/// **Quality.** The five steps are ImageIO qualities 0.5, 0.65, 0.75, 0.85 and 0.92; PNG has none.
///
/// **A size limit** (presets only) lowers the quality in steps of 0.12 down to 0.35, then the
/// longest side by a quarter at a time down to 512 px. A photo over the limit even then doesn't
/// fit. A JPEG or HEIC written in its own format never comes out bigger than it went in if a
/// lower quality can prevent it: that would be the opposite of what was asked.
nonisolated enum PhotoCompressor {
    static let qualities = [0.5, 0.65, 0.75, 0.85, 0.92]
    static let qualityStep = 0.12
    static let qualityFloor = 0.35
    /// The quality used once the picture itself is being shrunk to fit.
    static let shrinkQuality = 0.5
    static let shrinkFactor = 0.75
    static let sideFloor = 512

    /// A photo that was opened and found readable. It stays with the task that opened it.
    struct Opened {
        let source: CGImageSource
        let properties: [CFString: Any]
        /// As displayed, after the orientation tag.
        let width: Int
        let height: Int
        /// "public.jpeg", "public.heic"…
        let typeIdentifier: String
    }

    enum PhotoError: Error {
        /// Not an image ImageIO can decode.
        case notAnImage
        /// ImageIO wouldn't encode it.
        case cannotEncode
    }

    /// Even the smallest version allowed is over the size limit.
    struct WontFit: Error {
        let limitBytes: Int64
        let bestBytes: Int64
    }

    /// The ImageIO quality for a settings step 1…5.
    static func quality(for step: Int) -> Double {
        qualities[min(max(step, 1), qualities.count) - 1]
    }

    // MARK: Opening

    /// Reads the file's header: its size, orientation and metadata. Throws `PhotoError.notAnImage`.
    static func open(_ url: URL) throws -> Opened {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { throw PhotoError.notAnImage }
        // Orientations 5…8 are the quarter turns: the displayed picture is the stored one on its side.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let isTurned = (5...8).contains(orientation)
        return Opened(
            source: source, properties: properties, width: isTurned ? height : width, height: isTurned ? width : height,
            typeIdentifier: CGImageSourceGetType(source) as String? ?? "")
    }

    /// IPTC's names for a place.
    private static var placeNames: [CFString] {
        [kCGImagePropertyIPTCCity, kCGImagePropertyIPTCSubLocation, kCGImagePropertyIPTCProvinceState,
         kCGImagePropertyIPTCCountryPrimaryLocationCode, kCGImagePropertyIPTCCountryPrimaryLocationName,
         kCGImagePropertyIPTCContentLocationCode, kCGImagePropertyIPTCContentLocationName]
    }

    /// Whether the photo says where it was taken.
    static func hasPlace(_ opened: Opened) -> Bool {
        if opened.properties[kCGImagePropertyGPSDictionary] != nil { return true }
        let iptc = opened.properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] ?? [:]
        return placeNames.contains { iptc[$0] != nil }
    }

    /// The size a photo of `width` × `height` comes out at under `settings`: the longest side and
    /// the width capped, never enlarged.
    static func outputSize(width: Int, height: Int, settings: PhotoSettings) -> (width: Int, height: Int) {
        scaled(width: width, height: height, longestSide: outputLongestSide(width: width, height: height, settings: settings))
    }

    /// How long the result's longest side is: whichever of the two caps is tighter. ImageIO scales
    /// by the longest side alone, so a cap on the width is turned into one on that.
    static func outputLongestSide(width: Int, height: Int, settings: PhotoSettings) -> Int {
        let longest = max(width, height, 1)
        var side = min(longest, settings.longestSide.pixels ?? longest)
        if let maxWidth = settings.maxWidth, width > maxWidth {
            side = min(side, Int((Double(longest) * Double(maxWidth) / Double(width)).rounded()))
        }
        return max(1, side)
    }

    private static func scaled(width: Int, height: Int, longestSide side: Int) -> (width: Int, height: Int) {
        let longest = max(width, height, 1)
        guard side < longest else { return (width, height) }
        let scale = Double(side) / Double(longest)
        return (max(1, Int((Double(width) * scale).rounded())), max(1, Int((Double(height) * scale).rounded())))
    }

    // MARK: Compressing

    /// The compressed photo's bytes. `originalBytes` is the source file's size, which a photo that
    /// keeps its format doesn't grow past, unless it `mayGrow`: one that's converted is made again
    /// only to leave out where it was taken, and shouldn't look worse for it. Throws `WontFit`,
    /// `PhotoError`, or `CancellationError` between attempts.
    static func compress(_ opened: Opened, settings: PhotoSettings, originalBytes: Int64, mayGrow: Bool = false) throws -> Data {
        let type = settings.format.type
        let isLossy = settings.format != .png
        var side = outputLongestSide(width: opened.width, height: opened.height, settings: settings)
        var level = quality(for: settings.quality)
        let limit = settings.sizeLimit.bytes
        // A lossy file re-encoded in its own format shouldn't grow.
        let ceiling: Int64? = !mayGrow && isLossy && opened.typeIdentifier == type.identifier ? originalBytes : nil

        var image = try render(opened, longestSide: side, flattened: settings.format == .jpeg)
        var best: Data?
        while true {
            try Task.checkCancellation()
            let data = try encode(image, as: type, quality: isLossy ? level : nil,
                                  properties: outputProperties(for: opened, image: image, keepLocation: settings.keepLocation))
            if best.map({ data.count < $0.count }) ?? true { best = data }
            let fitsLimit = limit.map { Int64(data.count) <= $0 } ?? true
            let fitsCeiling = ceiling.map { Int64(data.count) <= $0 } ?? true
            if fitsLimit && fitsCeiling { return data }

            if isLossy, level > qualityFloor + 0.001 {
                level = max(qualityFloor, level - qualityStep)
            } else if !fitsLimit, side > sideFloor {
                // Only a size limit makes the picture smaller; staying under the original's size
                // is given up at the quality floor.
                side = max(sideFloor, Int(Double(side) * shrinkFactor))
                level = min(quality(for: settings.quality), shrinkQuality)
                image = try render(opened, longestSide: side, flattened: settings.format == .jpeg)
            } else {
                break
            }
        }
        guard let best else { throw PhotoError.cannotEncode }
        if let limit, Int64(best.count) > limit { throw WontFit(limitBytes: limit, bestBytes: Int64(best.count)) }
        return best
    }

    /// The picture decoded with its longest side at `side`, turned the way its orientation tag
    /// says. `flattened` puts transparency on white, for JPEG, which has none.
    private static func render(_ opened: Opened, longestSide side: Int, flattened: Bool) throws -> CGImage {
        let options: [CFString: Any] = [
            // From the full picture, never from a small preview the camera embedded.
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, side),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(opened.source, 0, options as CFDictionary) else {
            throw PhotoError.notAnImage
        }
        guard flattened, hasAlpha(image) else { return image }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        return context.makeImage() ?? image
    }

    private static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    private static func encode(_ image: CGImage, as type: UTType, quality: Double?, properties: [CFString: Any]) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw PhotoError.cannotEncode
        }
        var properties = properties
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination), data.length > 0 else { throw PhotoError.cannotEncode }
        return data as Data
    }

    /// The metadata the copy carries: the original's Exif, TIFF and IPTC, with the orientation
    /// reset (the pixels are upright now), the size corrected, and the location left out unless
    /// it's kept.
    private static func outputProperties(for opened: Opened, image: CGImage, keepLocation: Bool) -> [CFString: Any] {
        var output: [CFString: Any] = [kCGImagePropertyOrientation: 1]
        if var exif = opened.properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = image.width
            exif[kCGImagePropertyExifPixelYDimension] = image.height
            output[kCGImagePropertyExifDictionary] = exif
        }
        if var tiff = opened.properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            output[kCGImagePropertyTIFFDictionary] = tiff
        }
        if let aux = opened.properties[kCGImagePropertyExifAuxDictionary] { output[kCGImagePropertyExifAuxDictionary] = aux }
        if var iptc = opened.properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
            iptc[kCGImagePropertyIPTCImageOrientation] = nil
            if !keepLocation {
                for key in placeNames { iptc[key] = nil }
            }
            if !iptc.isEmpty { output[kCGImagePropertyIPTCDictionary] = iptc }
        }
        if keepLocation, let gps = opened.properties[kCGImagePropertyGPSDictionary] { output[kCGImagePropertyGPSDictionary] = gps }
        for key in [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] {
            if let value = opened.properties[key] { output[key] = value }
        }
        return output
    }
}
