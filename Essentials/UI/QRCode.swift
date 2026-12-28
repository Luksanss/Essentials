import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// A text as a QR code, drawn on this Mac: the link in it goes nowhere to become one.
enum QRCode {
    /// One pixel per square, with a border of one white square, which Core Image adds. Nil only for
    /// a text too long for a code.
    static func image(of text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        // A quarter of it may be hidden or smudged.
        filter.correctionLevel = "Q"
        guard let output = filter.outputImage else { return nil }
        return CIContext(options: [.useSoftwareRenderer: true]).createCGImage(output, from: output.extent)
    }
}

/// The code on a white card, dark on light in both appearances: many readers don't take it the
/// other way round. Each square is a whole number of pixels, so its edges are sharp, and the card is
/// as big as that makes it.
struct QRCodeCard: View {
    static let longestSide: CGFloat = 216

    let text: String

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            if let code = QRCode.image(of: text) {
                // The white round it is part of the code: four squares, or a reader may miss it.
                // One is in the image already.
                let squares = CGFloat(code.width), border: CGFloat = 3
                let square = max(1, (Self.longestSide * displayScale / (squares + 2 * border)).rounded(.down)) / displayScale
                Image(decorative: code, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: squares * square, height: squares * square)
                    .padding(border * square)
            }
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 9, style: .circular))
        .accessibilityElement()
        .accessibilityLabel("QR code with the link")
        .accessibilityAddTraits(.isImage)
    }
}
