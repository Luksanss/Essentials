import CoreGraphics

/// One piece of a glyph: a filled outline, or a cut that clears what's been drawn under it. In the
/// design's 18 × 18 SVG box, y down.
nonisolated struct GlyphLayer: @unchecked Sendable {
    // Unchecked because CGPath isn't marked Sendable; these paths are built once and never mutated.
    let path: CGPath
    var opacity: CGFloat = 1
    var cuts = false
}

/// The marks of `design/prototype/Glyph.dc.html`, as one source for both the menu-bar image
/// (`MenuBarIconRenderer`) and the mark inside the surfaces (`GlyphView`). Strokes are turned into
/// filled outlines here and SVG masks into cuts, so both renderers only fill and clear, and draw
/// exactly the same shapes.
///
/// Each SVG element is a layer of its own, in the SVG's order, because that's how a browser
/// paints them: in a translucent colour (`--fg2` in the zone), strokes of different elements show
/// darker where they cross, as in the prototype.
enum GlyphGeometry {
    /// The SVG's viewBox: a glyph is drawn in an 18 × 18 box and scaled from there.
    nonisolated static let box: CGFloat = 18

    /// The layers for a glyph, back to front. `.target` draws the `.open` cube; its accent capsule
    /// is the renderer's.
    static func layers(for glyph: Glyph) -> [GlyphLayer] {
        switch glyph {
        case .idle:
            cube
        case .open, .target:
            openCube.map { GlyphLayer(path: stroke($0, width: 1.5)) }
        case .preparing(let mark):
            // A dashed ring at 55 %, starting at 3 o'clock like an SVG circle's dashes.
            [GlyphLayer(path: stroke(ring.copy(dashingWithPhase: 0, lengths: [2.2, 2.2]), width: 1.6, cap: .butt),
                        opacity: 0.55),
             centre(mark)]
        case .progress(let fraction, let mark):
            // The track at 30 %, the part done over it at full strength.
            [GlyphLayer(path: stroke(ring, width: 1.6), opacity: 0.3),
             arc(fraction).map { GlyphLayer(path: stroke($0, width: 1.6, cap: .butt)) },
             centre(mark)].compactMap { $0 }
        case .paused(let fraction):
            // Dimmed where it stopped, with pause bars.
            [GlyphLayer(path: stroke(ring, width: 1.6), opacity: 0.25),
             arc(fraction).map { GlyphLayer(path: stroke($0, width: 1.6, cap: .butt), opacity: 0.5) },
             GlyphLayer(path: stroke(pauseBars, width: 1.7))].compactMap { $0 }
        case .done:
            [GlyphLayer(path: circle(x: 9, y: 9, radius: 7.75)),
             GlyphLayer(path: stroke(check, width: 1.8), cuts: true)]
        case .error:
            // The cube, with a ring cleared around the badge so the two don't touch, then the
            // badge with its "!" cleared out.
            cube + [
                GlyphLayer(path: circle(x: 14, y: 14, radius: 5.3), cuts: true),
                GlyphLayer(path: circle(x: 14, y: 14, radius: 4)),
                GlyphLayer(path: stroke(polyline((14, 11.7), (14, 14.1)), width: 1.5), cuts: true),
                GlyphLayer(path: circle(x: 14, y: 16.2, radius: 0.85), cuts: true)]
        case .send:
            parcel.map { GlyphLayer(path: stroke($0, width: 1.5)) }
        case .sendOpen:
            openParcel.map { GlyphLayer(path: stroke($0, width: 1.5)) }
        case .compress:
            squeeze.map { GlyphLayer(path: stroke($0, width: 1.5)) }
        case .custom:
            sliders.map { GlyphLayer(path: stroke($0, width: 1.5)) }
        case .convert:
            exchange.map { GlyphLayer(path: stroke($0, width: 1.5)) }
        case .windows:
            keycap
        }
    }

    // MARK: Shapes, as the SVG's paths

    /// The cube seen from above: its outline, its inset top (filled, then stroked 1.3, as an SVG
    /// element paints its fill and its stroke one after the other) and the three edges that meet
    /// at its front corner.
    private static let cube: [GlyphLayer] = {
        let outline = polygon((9, 1.6), (15.5, 5.35), (15.5, 12.65), (9, 16.4), (2.5, 12.65), (2.5, 5.35))
        let top = polygon((9, 3.55), (12.1, 5.35), (9, 7.15), (5.9, 5.35))
        let edges = CGMutablePath()
        edges.addPath(polyline((9, 9.1), (9, 16.4)))
        edges.addPath(polyline((2.5, 5.35), (9, 9.1), (15.5, 5.35)))
        return [GlyphLayer(path: stroke(outline, width: 1.5)),
                GlyphLayer(path: top),
                GlyphLayer(path: stroke(top, width: 1.3)),
                GlyphLayer(path: stroke(edges, width: 1.5))]
    }()

    /// The cube opened: its top gone, and an arrow going in.
    private static let openCube: [CGPath] = {
        let sides = polyline((2.5, 7.7), (2.5, 12.8), (9, 16.5), (15.5, 12.8), (15.5, 7.7))
        let edges = CGMutablePath()
        edges.addPath(polyline((2.5, 7.7), (9, 11.4), (15.5, 7.7)))
        edges.addPath(polyline((9, 11.4), (9, 16.5)))
        let arrow = CGMutablePath()
        arrow.addPath(polyline((9, 1.1), (9, 7.6)))
        arrow.addPath(polyline((6.8, 5.4), (9, 7.7), (11.2, 5.4)))
        return [sides, edges, arrow]
    }()

    /// quickUschovna's parcel, as the SVG's three elements: the lid (`<rect x=2 y=3 width=14
    /// height=3.75 rx=1>`), the box under it with rounded bottom corners, and an up arrow inside.
    private static let parcel: [CGPath] = {
        let lid = CGPath(roundedRect: CGRect(x: 2, y: 3, width: 14, height: 3.75), cornerWidth: 1, cornerHeight: 1,
                         transform: nil)
        let box = CGMutablePath()
        box.move(to: CGPoint(x: 3.25, y: 6.75))
        box.addArc(tangent1End: CGPoint(x: 3.25, y: 15.25), tangent2End: CGPoint(x: 5, y: 15.25), radius: 1.75)
        box.addArc(tangent1End: CGPoint(x: 14.75, y: 15.25), tangent2End: CGPoint(x: 14.75, y: 13.5), radius: 1.75)
        box.addLine(to: CGPoint(x: 14.75, y: 6.75))
        let arrow = CGMutablePath()
        arrow.addPath(polyline((9, 13), (9, 9.4)))
        arrow.addPath(polyline((7.2, 11.1), (9, 9.3), (10.8, 11.1)))
        return [lid, box, arrow]
    }()

    /// The parcel opened, wider and without a lid, and an arrow pointing into it.
    private static let openParcel: [CGPath] = {
        let box = CGMutablePath()
        box.move(to: CGPoint(x: 2.5, y: 7.5))
        box.addArc(tangent1End: CGPoint(x: 2.5, y: 15.25), tangent2End: CGPoint(x: 4.25, y: 15.25), radius: 1.75)
        box.addArc(tangent1End: CGPoint(x: 15.5, y: 15.25), tangent2End: CGPoint(x: 15.5, y: 13.5), radius: 1.75)
        box.addLine(to: CGPoint(x: 15.5, y: 7.5))
        let arrow = CGMutablePath()
        arrow.addPath(polyline((9, 2.6), (9, 11.2)))
        arrow.addPath(polyline((6.6, 8.8), (9, 11.2), (11.4, 8.8)))
        return [box, arrow]
    }()

    /// Compressor: an arrow from above and one from below, meeting a bar.
    private static let squeeze: [CGPath] = {
        let down = CGMutablePath()
        down.addPath(polyline((9, 1.8), (9, 6.4)))
        down.addPath(polyline((6.7, 4.3), (9, 6.6), (11.3, 4.3)))
        let up = CGMutablePath()
        up.addPath(polyline((9, 16.2), (9, 11.6)))
        up.addPath(polyline((6.7, 13.7), (9, 11.4), (11.3, 13.7)))
        return [down, polyline((3.2, 9), (14.8, 9)), up]
    }()

    /// Custom…: two sliders, their tracks broken around the knobs.
    private static let sliders: [CGPath] = {
        let tracks = CGMutablePath()
        tracks.addPath(polyline((2.5, 5.5), (9, 5.5)))
        tracks.addPath(polyline((14.6, 5.5), (15.5, 5.5)))
        tracks.addPath(polyline((2.5, 12.5), (3.4, 12.5)))
        tracks.addPath(polyline((9, 12.5), (15.5, 12.5)))
        return [tracks, circle(x: 11.8, y: 5.5, radius: 2.3), circle(x: 6.2, y: 12.5, radius: 2.3)]
    }()

    /// Another format: an arrow to the right over one to the left. Not in the design, drawn like its
    /// other arrows.
    private static let exchange: [CGPath] = {
        let there = CGMutablePath()
        there.addPath(polyline((3, 6), (14.6, 6)))
        there.addPath(polyline((11.9, 3.2), (14.8, 6), (11.9, 8.8)))
        let back = CGMutablePath()
        back.addPath(polyline((15, 12), (3.4, 12)))
        back.addPath(polyline((6.1, 9.2), (3.2, 12), (6.1, 14.8)))
        return [there, back]
    }()

    /// BetterTab's keycap: the key's side showing at 45 % under its face, and an A knocked out of
    /// the face. The SVG's two masks are the two cuts.
    private static let keycap: [GlyphLayer] = {
        func key(top: CGFloat) -> CGPath {
            CGPath(roundedRect: CGRect(x: 1.5, y: top, width: 15, height: 13.5), cornerWidth: 3.5, cornerHeight: 3.5,
                   transform: nil)
        }
        let letter = CGMutablePath()
        letter.addPath(polyline((5.8, 11.4), (9, 4.1), (12.2, 11.4)))
        letter.addPath(polyline((6.95, 8.9), (11.05, 8.9)))
        return [GlyphLayer(path: key(top: 3.5), opacity: 0.45),
                GlyphLayer(path: key(top: 1), cuts: true),
                GlyphLayer(path: key(top: 1)),
                GlyphLayer(path: stroke(letter, width: 1.7), cuts: true)]
    }()

    /// What a ring's centre says: ↑ for an upload (stroke 1.5), the small squeeze for a
    /// compression (stroke 1.3).
    private static func centre(_ mark: Glyph.Mark) -> GlyphLayer {
        switch mark {
        case .up: GlyphLayer(path: stroke(upArrow, width: 1.5))
        case .squeeze: GlyphLayer(path: stroke(smallSqueeze, width: 1.3))
        }
    }

    private static let upArrow: CGPath = {
        let path = CGMutablePath()
        path.addPath(polyline((9, 12.1), (9, 6.3)))
        path.addPath(polyline((6.8, 8.5), (9, 6.2), (11.2, 8.5)))
        return path
    }()

    private static let smallSqueeze: CGPath = {
        let path = CGMutablePath()
        path.addPath(polyline((9, 4.7), (9, 7.3)))
        path.addPath(polyline((7.5, 6), (9, 7.5), (10.5, 6)))
        path.addPath(polyline((5.9, 9), (12.1, 9)))
        path.addPath(polyline((9, 13.3), (9, 10.7)))
        path.addPath(polyline((7.5, 12), (9, 10.5), (10.5, 12)))
        return path
    }()

    private static let pauseBars: CGPath = {
        let path = CGMutablePath()
        path.addPath(polyline((7.3, 6.6), (7.3, 11.4)))
        path.addPath(polyline((10.7, 6.6), (10.7, 11.4)))
        return path
    }()

    private static let check = polyline((5.6, 9.3), (7.9, 11.6), (12.4, 6.9))

    /// The ring's track: a circle of radius 7, from 3 o'clock, clockwise on screen.
    private static let ring: CGPath = {
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: 9, y: 9), radius: 7, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        return path
    }()

    /// The filled part of the ring: from 12 o'clock, clockwise on screen, as the SVG's
    /// `rotate(-90)` and `stroke-dasharray`. Nil when there's nothing to draw.
    private static func arc(_ fraction: Double) -> CGPath? {
        let fraction = min(max(fraction, 0), 1)
        guard fraction > 0 else { return nil }
        let path = CGMutablePath()
        let start = -CGFloat.pi / 2
        path.addArc(center: CGPoint(x: 9, y: 9), radius: 7, startAngle: start,
                    endAngle: start + 2 * .pi * fraction, clockwise: false)
        return path
    }

    // MARK: Helpers

    private static func polyline(_ points: (CGFloat, CGFloat)...) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        return path
    }

    private static func polygon(_ points: (CGFloat, CGFloat)...) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    private static func circle(x: CGFloat, y: CGFloat, radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2), transform: nil)
    }

    /// The outline of a stroke, with the SVG's round caps and joins unless told otherwise.
    private static func stroke(_ path: CGPath, width: CGFloat, cap: CGLineCap = .round) -> CGPath {
        path.copy(strokingWithWidth: width, lineCap: cap, lineJoin: .round, miterLimit: 4)
    }
}
