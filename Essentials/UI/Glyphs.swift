import AppKit
import SwiftUI

/// One of the app's marks (`design/prototype/Glyph.dc.html`), drawn in the current foreground
/// style on an 18 × 18 grid scaled to `size`. `.target` carries its own colours: the opened cube
/// in white on an accent capsule that reaches 5 pt past the glyph on either side and 2 pt above
/// and below, outside the view's frame, as the design's negative margin has it.
struct GlyphView: View {
    let glyph: Glyph
    let size: CGFloat

    @Environment(\.surfaceTokens) private var tokens

    init(_ glyph: Glyph, size: CGFloat = 18) {
        self.glyph = glyph
        self.size = size
    }

    var body: some View {
        let layers = GlyphGeometry.layers(for: glyph)
        if glyph == .target {
            GlyphCanvas(layers: layers, size: size)
                .foregroundStyle(.white)
                .background {
                    RoundedRectangle(cornerRadius: GlyphPainter.capsuleRadius, style: .circular)
                        .fill(tokens.accent)
                        .padding(.horizontal, -GlyphPainter.capsulePadding.width)
                        .padding(.vertical, -GlyphPainter.capsulePadding.height)
                }
        } else {
            GlyphCanvas(layers: layers, size: size)
        }
    }
}

/// A glyph on the baseline of a line of the prototype's 13 px text, which is where every glyph in
/// the surfaces sits: the line's 2.5 pt of descent hangs under it, and a glyph shorter than the
/// line's 12.5 pt of ascent has the rest above it. Laid out in this box, a glyph lands where the
/// prototype has it, a little above the middle of whatever centres it.
struct GlyphLine: View {
    let glyph: Glyph
    let size: CGFloat

    /// Chrome's ascent and descent for the system font at 13 px, on a Retina display.
    private static let ascent: CGFloat = 12.5
    private static let descent: CGFloat = 2.5

    init(_ glyph: Glyph, size: CGFloat) {
        self.glyph = glyph
        self.size = size
    }

    var body: some View {
        GlyphView(glyph, size: size)
            .padding(.top, max(Self.ascent - size, 0))
            .padding(.bottom, Self.descent)
    }
}

/// The status item's images (`design/prototype/Glyph.dc.html`, spec sheet § The menu-bar icon).
/// Every state is an 18 pt template image that macOS tints for the menu bar, except `.target`:
/// that one is 28 × 22 pt, in colour, the opened cube in white on the accent capsule. The images
/// draw on demand, so they're sharp at any scale.
enum MenuBarIconRenderer {
    static func image(for glyph: Glyph) -> NSImage {
        let painter = GlyphPainter(layers: GlyphGeometry.layers(for: glyph))
        let image: NSImage
        if glyph == .target {
            image = NSImage(size: GlyphPainter.targetSize, flipped: true, drawingHandler: painter.drawOnCapsule)
        } else {
            let side = GlyphGeometry.box
            image = NSImage(size: NSSize(width: side, height: side), flipped: true, drawingHandler: painter.drawTemplate)
            image.isTemplate = true
        }
        image.accessibilityDescription = "Essentials"
        return image
    }
}

/// Draws glyph layers into AppKit's current context. Nonisolated, because AppKit may draw an
/// image on any thread.
private nonisolated final class GlyphPainter: Sendable {
    /// `padding: 2px 5px; border-radius: 5px` around the 18 pt glyph.
    static let capsulePadding = CGSize(width: 5, height: 2)
    static let capsuleRadius: CGFloat = 5
    static let targetSize = NSSize(width: GlyphGeometry.box + 2 * capsulePadding.width,
                                   height: GlyphGeometry.box + 2 * capsulePadding.height)

    private let layers: [GlyphLayer]

    init(layers: [GlyphLayer]) {
        self.layers = layers
    }

    /// Black at each layer's opacity, which is all a template image keeps.
    func drawTemplate(_ rect: NSRect) -> Bool {
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.scaleBy(x: rect.width / GlyphGeometry.box, y: rect.height / GlyphGeometry.box)
        fill(in: context, color: .black)
        return true
    }

    /// The accent capsule, then the glyph in white in its middle.
    func drawOnCapsule(_ rect: NSRect) -> Bool {
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        context.scaleBy(x: rect.width / Self.targetSize.width, y: rect.height / Self.targetSize.height)
        let capsule = CGRect(origin: .zero, size: Self.targetSize)
        context.addPath(CGPath(roundedRect: capsule, cornerWidth: Self.capsuleRadius,
                               cornerHeight: Self.capsuleRadius, transform: nil))
        context.setFillColor(NSColor.controlAccentColor.cgColor)
        context.fillPath()
        context.translateBy(x: Self.capsulePadding.width, y: Self.capsulePadding.height)
        fill(in: context, color: .white)
        return true
    }

    /// In a transparency layer of its own, so the cuts clear only the glyph.
    private func fill(in context: CGContext, color: NSColor) {
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for layer in layers {
            context.addPath(layer.path)
            if layer.cuts {
                context.setBlendMode(.clear)
            } else {
                context.setBlendMode(.normal)
                context.setFillColor(color.withAlphaComponent(layer.opacity).cgColor)
            }
            context.fillPath()
        }
        context.endTransparencyLayer()
    }
}

private struct GlyphCanvas: View {
    let layers: [GlyphLayer]
    let size: CGFloat

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: size / GlyphGeometry.box, y: size / GlyphGeometry.box)
            // A layer of its own, so the cuts clear only the glyph.
            context.drawLayer { glyph in
                for layer in layers {
                    var piece = glyph
                    if layer.cuts {
                        piece.blendMode = .destinationOut
                        piece.fill(Path(layer.path), with: .color(.black))
                    } else {
                        piece.opacity = layer.opacity
                        piece.fill(Path(layer.path), with: .foreground)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
