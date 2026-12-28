import QuickLookThumbnailing
import SwiftUI

extension EnvironmentValues {
    /// A picture to show instead of asking for a thumbnail. For the Debug gallery, whose files
    /// don't exist.
    @Entry var sampleThumbnail: Image?
}

/// A small picture of a file, as Finder's icon of it: the system makes it (Quick Look), on this
/// Mac. Its place is there from the start, with the compress mark until the picture comes, so
/// nothing moves. With several files it's the first one's, on a second sheet.
struct FileThumbnail: View {
    static let size = CGSize(width: 60, height: 44)

    let files: [URL]
    /// The magnifier in its corner: a click shows the file in Finder.
    let showsMagnifier: Bool

    @Environment(\.surfaceTokens) private var tokens
    @Environment(\.displayScale) private var displayScale
    @Environment(\.sampleThumbnail) private var sample
    @State private var picture: CGImage?

    private static let shape = RoundedRectangle(cornerRadius: 6, style: .circular)

    var body: some View {
        ZStack {
            if files.count > 1 {
                Self.shape.fill(tokens.fill)
                    .padding(.leading, 5)
                    .padding(.bottom, 5)
            }
            sheet
                .padding(.trailing, files.count > 1 ? 5 : 0)
                .padding(.top, files.count > 1 ? 5 : 0)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .task(id: files.first) {
            guard sample == nil, let file = files.first else { return }
            // The next bubble may take this view over, with another file: the last one's picture
            // goes, and one that comes late for it isn't shown.
            picture = nil
            let made = await Self.picture(of: file, scale: displayScale)
            if !Task.isCancelled { picture = made }
        }
        .accessibilityHidden(true)
    }

    private var sheet: some View {
        Color.clear
            .overlay {
                if let image = sample ?? picture.map({ Image(decorative: $0, scale: displayScale) }) {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    tokens.fill
                    GlyphLine(.compress, size: 16).foregroundStyle(tokens.fg2)
                }
            }
            .clipShape(Self.shape)
            .overlay { Self.shape.strokeBorder(tokens.separator, lineWidth: 0.5) }
            .overlay(alignment: .bottomTrailing) {
                if showsMagnifier {
                    SurfaceIcon(.magnifier)
                        .fill(.white)
                        .frame(width: 10, height: 10)
                        .padding(4)
                        .background(.black.opacity(0.55), in: Circle())
                        .padding(3)
                }
            }
    }

    /// Big enough to fill the frame whichever way the picture is turned. Nil when the system has
    /// no picture of the file.
    private static func picture(of file: URL, scale: CGFloat) async -> CGImage? {
        let side = size.width * 2
        let request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: side, height: side), scale: scale,
                                                   representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
    }
}
