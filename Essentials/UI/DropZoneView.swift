import SwiftUI

/// The drop zone that fades in under the icon once a file drag comes near it (spec sheet § The
/// drop zone, final design A · Shelf), including its chrome and shadow room. Three shapes: the
/// send area alone; the send area over a shelf of preset tiles, Custom… and the formats; or, with
/// quickUschovna off, a header line over those.
///
/// Every target is laid out with `ZoneLayout`'s numbers, the ones the drop's hit-testing uses, so
/// what's drawn under the pointer is what the drop lands on. The view takes no events itself: the
/// window is a dragging destination, and `content.over` says which target to highlight.
struct DropZoneView: View {
    let content: ZoneContent

    init(content: ZoneContent) {
        self.content = content
    }

    var body: some View {
        VStack(spacing: ZoneLayout.gap) {
            switch content.shape {
            case .sendOnly:
                ZoneSendArea(content: content, height: ZoneLayout.mainHeightAlone, spacing: 4)
            case .shelf:
                ZoneSendArea(content: content, height: ZoneLayout.mainHeightOnShelf, spacing: 3)
                ZoneShelf(content: content, hasStrip: true)
                ZoneBottomRows(content: content, hasStrip: true)
                ZoneFormats(content: content)
            case .compressOnly:
                ZoneHeader(content: content)
                ZoneShelf(content: content, hasStrip: false)
                ZoneBottomRows(content: content, hasStrip: false)
                ZoneFormats(content: content)
            }
        }
        .surfaceChrome(padding: EdgeInsets(all: ZoneLayout.padding), entrance: .fade)
        // The shelf is some points and a half tall, and a window is a whole number of points: the odd half point
        // goes under the shadow's room, so the surface keeps its top and every target stays at
        // `ZoneLayout.frames(for:)`, on whole pixels.
        .padding(.bottom, height.rounded(.up) - height)
    }

    private var height: CGFloat { ZoneLayout.height(of: content) }
}

/// The zone's voice: the mark, what the drop would make, and the line under it. Accent while any
/// target is under the pointer, `--fg2` otherwise; the line stays `--fg2`, or orange over the limit.
private struct ZoneVoice {
    let content: ZoneContent
    let tokens: SurfaceTokens

    var color: Color { content.isSpeaking ? tokens.accent : tokens.fg2 }
    var detailColor: Color { content.isWarning ? tokens.orange : tokens.fg2 }
}

/// quickUschovna's send area: a dashed target with the mark, the title and the line, centred. It
/// speaks for whichever target is under the pointer, and tints only when it's the one.
private struct ZoneSendArea: View {
    let content: ZoneContent
    let height: CGFloat
    /// Between the mark and the words: 3 over the shelf, 4 alone.
    let spacing: CGFloat

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        let voice = ZoneVoice(content: content, tokens: tokens)
        let isOver = content.over != nil && content.over == content.mainTarget
        VStack(spacing: spacing) {
            GlyphLine(content.glyph, size: 22)
            VStack(spacing: 3) {
                Text(content.title)
                    .surfaceFont(13, .semibold)
                    .lineLimit(1)
                    .fixedSize()
                ZoneDetail(detail: content.detail, maxWidth: 260)
                    .surfaceFont(11)
                    .foregroundStyle(voice.detailColor)
            }
        }
        .highlightedForeground(voice.color)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background { ZoneTint(isOn: isOver).clipShape(RoundedRectangle(cornerRadius: ZoneBorder.radius, style: .circular)) }
        .overlay { ZoneBorder(isAccent: isOver) }
        .accessibilityElement(children: .combine)
    }
}

/// With quickUschovna off there's no send area: the mark, the title and the line sit in a 36 pt
/// header, left-aligned.
private struct ZoneHeader: View {
    let content: ZoneContent

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        let voice = ZoneVoice(content: content, tokens: tokens)
        HStack(spacing: 10) {
            GlyphLine(content.glyph, size: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(content.title)
                    .surfaceFont(13, .semibold)
                    .lineLimit(1)
                SplitNameText(name: content.detail)
                    .surfaceFont(11)
                    .foregroundStyle(voice.detailColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .highlightedForeground(voice.color)
        .padding(.horizontal, 8)
        .frame(height: ZoneLayout.headerHeight)
        .accessibilityElement(children: .combine)
    }
}

/// The line under the title, centred: as wide as it needs up to `maxWidth`. Past that it fills
/// `maxWidth` and its head truncates, as the prototype's `max-width` box does, while the tail (the
/// extension, a result's " (Discord)" and the size) stays whole.
private struct ZoneDetail: View {
    let detail: SplitName
    let maxWidth: CGFloat

    var body: some View {
        let tail = Text(detail.tail).lineLimit(1).fixedSize()
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                Text(detail.head).lineLimit(1).fixedSize()
                tail
            }
            HStack(spacing: 0) {
                Text(detail.head)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                tail
            }
            .frame(width: maxWidth)
        }
        .frame(maxWidth: maxWidth)
    }
}

/// The shelf: a tile per preset, sharing the width equally.
private struct ZoneShelf: View {
    let content: ZoneContent
    let hasStrip: Bool

    var body: some View {
        HStack(spacing: ZoneLayout.gap) {
            ForEach(content.tiles, id: \.presetID) { tile in
                ZoneTile(tile: tile, hasStrip: hasStrip, over: content.over)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: ZoneLayout.tileHeight(hasStrip: hasStrip))
    }
}

/// One preset: its body compresses, and its top strip, when quickUschovna is on, compresses and
/// then sends. The part under the pointer tints and the whole tile's border turns accent; the
/// words keep their colours, so they keep their contrast on the tint.
private struct ZoneTile: View {
    let tile: ZoneContent.Tile
    let hasStrip: Bool
    let over: DropTarget?

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        let isOverBody = over == .compress(presetID: tile.presetID)
        let isOverStrip = over == .compressThenSend(presetID: tile.presetID)
        VStack(spacing: 0) {
            if hasStrip {
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        GlyphLine(.send, size: 12)
                        Text("then send")
                            .surfaceFont(11, .medium)
                            .lineLimit(1)
                    }
                    .highlightedForeground(isOverStrip ? tokens.fg : tokens.fg2)
                    .frame(maxWidth: .infinity)
                    .frame(height: ZoneLayout.stripHeight)
                    Rectangle()
                        .fill(tokens.separator)
                        .frame(height: ZoneLayout.stripRule)
                }
                .background { ZoneTint(isOn: isOverStrip) }
                .help("Compress, then send")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Compress for \(tile.name), then send")
            }
            VStack(spacing: 3) {
                GlyphLine(.compress, size: 16)
                Text(tile.name)
                    .surfaceFont(12, .semibold)
                    .lineLimit(1)
                Text(tile.hint)
                    .surfaceFont(11)
                    .lineLimit(1)
                    .foregroundStyle(tile.isWarning ? tokens.orange : tokens.fg2)
            }
            .foregroundStyle(tokens.fg)
            .frame(maxWidth: .infinity)
            .frame(height: hasStrip ? ZoneLayout.bodyHeight : ZoneLayout.bodyHeightAlone)
            .background { ZoneTint(isOn: isOverBody) }
            .accessibilityElement(children: .combine)
        }
        // The tile clips its parts to the inside of its border, as `overflow: hidden` does.
        .clipShape(RoundedRectangle(cornerRadius: ZoneBorder.radius - ZoneLayout.border, style: .circular))
        .padding(ZoneLayout.border)
        .overlay { ZoneBorder(isAccent: isOverBody || isOverStrip) }
    }
}

/// Under the tiles: the presets after the first three, one line each, and Custom… last, two to a
/// row. With three presets that's Custom… alone, as in the design.
private struct ZoneBottomRows: View {
    let content: ZoneContent
    let hasStrip: Bool

    var body: some View {
        let tiles = content.smallTiles
        VStack(spacing: ZoneLayout.gap) {
            ForEach(0..<(tiles.count / 2 + 1), id: \.self) { row in
                HStack(spacing: ZoneLayout.gap) {
                    ForEach(tiles.dropFirst(row * 2).prefix(2), id: \.presetID) { tile in
                        ZoneSmallTile(tile: tile, hasStrip: hasStrip, over: content.over)
                            .frame(width: ZoneLayout.smallTileWidth)
                    }
                    if row == tiles.count / 2 {
                        ZoneCustomTarget(isOver: content.over == .custom, isBeside: tiles.count % 2 == 1)
                    }
                }
            }
        }
    }
}

/// A preset beyond the first three: its name and hint in one line, and when quickUschovna is on,
/// the arrow at its end for "then send".
private struct ZoneSmallTile: View {
    let tile: ZoneContent.Tile
    let hasStrip: Bool
    let over: DropTarget?

    @Environment(\.surfaceTokens) private var tokens

    private var name: some View {
        Text(tile.name)
            .surfaceFont(12, .semibold)
            .lineLimit(1)
    }

    @ViewBuilder private var glyphAndName: some View {
        GlyphLine(.compress, size: 14)
        name.fixedSize()
    }

    var body: some View {
        let isOverBody = over == .compress(presetID: tile.presetID)
        let isOverStrip = over == .compressThenSend(presetID: tile.presetID)
        HStack(spacing: 0) {
            // As much as there's room for: the title says the rest once the drag is over it. The
            // longest name (`PresetRules.longestName`) has just enough by itself.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    glyphAndName
                    Text(tile.hint)
                        .surfaceFont(11)
                        .fixedSize()
                        .foregroundStyle(tile.isWarning ? tokens.orange : tokens.fg2)
                }
                HStack(spacing: 5) { glyphAndName }
                name.fixedSize()
                name
            }
            .foregroundStyle(tile.isWarning ? tokens.orange : tokens.fg)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { ZoneTint(isOn: isOverBody) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(tile.name), \(tile.hint)")
            if hasStrip {
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(tokens.separator)
                        .frame(width: ZoneLayout.stripRule)
                    GlyphLine(.send, size: 12)
                        .highlightedForeground(isOverStrip ? tokens.fg : tokens.fg2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: ZoneLayout.smallStripWidth - ZoneLayout.border)
                .background { ZoneTint(isOn: isOverStrip) }
                .help("Compress, then send")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Compress for \(tile.name), then send")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ZoneBorder.radius - ZoneLayout.border, style: .circular))
        .padding(ZoneLayout.border)
        .frame(height: ZoneLayout.customHeight)
        .overlay { ZoneBorder(isAccent: isOverBody || isOverStrip) }
    }
}

/// Custom…: one row under the tiles. A drop on it opens the settings; nothing compresses yet.
private struct ZoneCustomTarget: View {
    let isOver: Bool
    /// A small tile has the row's other half, so there's room for the name alone.
    var isBeside = false

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        HStack(spacing: 6) {
            GlyphLine(.custom, size: 14)
            Text("Custom…")
                .surfaceFont(12, .semibold)
            if !isBeside {
                Text("choose settings after the drop")
                    .surfaceFont(11)
                    .foregroundStyle(tokens.fg2)
            }
        }
        .lineLimit(1)
        .foregroundStyle(tokens.fg)
        .frame(maxWidth: .infinity)
        .frame(height: ZoneLayout.customHeight)
        .background { ZoneTint(isOn: isOver).clipShape(RoundedRectangle(cornerRadius: ZoneBorder.radius, style: .circular)) }
        .overlay { ZoneBorder(isAccent: isOver) }
        .help("Choose the settings after you let go")
        .accessibilityElement(children: .combine)
    }
}

/// The formats, in a row of their own at the bottom: "to JPG", "to PNG", "to HEIC". One alone, as
/// for a video, has the whole row and room to say what it keeps.
private struct ZoneFormats: View {
    let content: ZoneContent

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        if !content.formats.isEmpty {
            HStack(spacing: ZoneLayout.gap) {
                ForEach(content.formats, id: \.self) { format in
                    let isOver = content.over == .convert(format)
                    HStack(spacing: 6) {
                        GlyphLine(.convert, size: 14)
                        Text("to \(format.name)")
                            .surfaceFont(12, .semibold)
                        if content.formats.count == 1 {
                            Text("full size")
                                .surfaceFont(11)
                                .foregroundStyle(tokens.fg2)
                        }
                    }
                    .lineLimit(1)
                    .foregroundStyle(tokens.fg)
                    .frame(width: ZoneLayout.formatWidth(of: content.formats.count), height: ZoneLayout.customHeight)
                    .background { ZoneTint(isOn: isOver).clipShape(RoundedRectangle(cornerRadius: ZoneBorder.radius, style: .circular)) }
                    .overlay { ZoneBorder(isAccent: isOver) }
                    .help("The same in another format, at full size")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Convert to \(format.name)")
                }
            }
        }
    }
}

/// The accent at 14 % under a target while the drag is over it, changing over 100 ms.
private struct ZoneTint: View {
    let isOn: Bool

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        // The accent throughout, so the tint fades in as itself and not up from black.
        Rectangle()
            .fill(tokens.accent.opacity(isOn ? 0.14 : 0))
            .surfaceAnimation(.surfaceHighlight, value: isOn)
    }
}

/// CSS's `1.5px dashed` border with a 9 pt radius, as Chrome draws it on a Retina display, dash
/// for dash: see `DashedBorder`.
private struct ZoneBorder: View {
    static let radius = DashedBorder.radius

    let isAccent: Bool

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        DashedBorder()
            .fill(isAccent ? tokens.accent : tokens.fg3)
            .surfaceAnimation(.surfaceHighlight, value: isAccent)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The dashes of a `ZoneBorder`, as outlines to fill.
///
/// Chrome paints a border that's the same on every side as one dashed stroke round the box,
/// clipped to the border's band. The stroke starts on the top edge where the top-left corner
/// ends, runs clockwise, and begins with a dash. A dash is twice the border's width, and a gap
/// starts out as wide as the border, then is stretched or squeezed so a whole number of dashes
/// fits the way round. Measured on the prototype (158 dashes round the 288 × 76 send area, 152
/// round the 288 × 64 one, 137 round Custom…, 73 and 66 round the tiles), the stroke turns the
/// corners 3/8 of the border's width inside the outer edge, which is where its length, and so the
/// number of dashes, comes from.
private nonisolated struct DashedBorder: Shape {
    static let radius: CGFloat = 9

    func path(in rect: CGRect) -> Path {
        let width = ZoneLayout.border
        let radius = min(Self.radius, rect.width / 2, rect.height / 2)
        // The radius the stroke turns the corners at, which measures the pattern along them.
        let turn = radius - width * 3 / 8
        let quarter = CGFloat.pi / 2 * turn
        let across = rect.width - 2 * radius, down = rect.height - 2 * radius
        let length = 2 * across + 2 * down + 4 * quarter
        let dash = 2 * width
        let period = dash + Self.gap(along: length, dash: dash, wanted: width)

        // The way round, clockwise from the end of the top-left corner: a side, then the corner
        // after it, four times. Each piece knows how to draw the part of a dash that lies on it.
        let inner = radius - width
        let pieces: [(length: CGFloat, add: (inout Path, CGFloat, CGFloat) -> Void)] = [
            (across, { path, from, to in
                path.addRect(CGRect(x: rect.minX + radius + from, y: rect.minY, width: to - from, height: width))
            }),
            (quarter, Self.corner(CGPoint(x: rect.maxX - radius, y: rect.minY + radius), from: -.pi / 2, turn: turn, outer: radius, inner: inner)),
            (down, { path, from, to in
                path.addRect(CGRect(x: rect.maxX - width, y: rect.minY + radius + from, width: width, height: to - from))
            }),
            (quarter, Self.corner(CGPoint(x: rect.maxX - radius, y: rect.maxY - radius), from: 0, turn: turn, outer: radius, inner: inner)),
            (across, { path, from, to in
                path.addRect(CGRect(x: rect.maxX - radius - to, y: rect.maxY - width, width: to - from, height: width))
            }),
            (quarter, Self.corner(CGPoint(x: rect.minX + radius, y: rect.maxY - radius), from: .pi / 2, turn: turn, outer: radius, inner: inner)),
            (down, { path, from, to in
                path.addRect(CGRect(x: rect.minX, y: rect.maxY - radius - to, width: width, height: to - from))
            }),
            (quarter, Self.corner(CGPoint(x: rect.minX + radius, y: rect.minY + radius), from: .pi, turn: turn, outer: radius, inner: inner)),
        ]

        var path = Path()
        var start: CGFloat = 0
        for piece in pieces where piece.length > 0 {
            // The dashes that reach into this piece: dash `n` covers `n * period ..< n * period + dash`.
            var n = max(((start - dash) / period).rounded(.down), 0)
            while n * period < start + piece.length {
                let from = max(n * period, start), to = min(n * period + dash, start + piece.length)
                if to > from { piece.add(&path, from - start, to - start) }
                n += 1
            }
            start += piece.length
        }
        return path
    }

    /// The part of a dash on a corner: the border's band between two angles, as far round the
    /// corner as the stroke has travelled along its own, tighter turn.
    private static func corner(_ centre: CGPoint, from angle: CGFloat, turn: CGFloat, outer: CGFloat, inner: CGFloat)
        -> (inout Path, CGFloat, CGFloat) -> Void {
        { path, from, to in
            let a = Angle(radians: angle + from / turn), b = Angle(radians: angle + to / turn)
            var sector = Path()
            sector.addArc(center: centre, radius: outer, startAngle: a, endAngle: b, clockwise: false)
            sector.addArc(center: centre, radius: inner, startAngle: b, endAngle: a, clockwise: true)
            sector.closeSubpath()
            path.addPath(sector)
        }
    }

    /// Chrome's choice of gap for a closed path: of the two whole numbers of dashes nearest to
    /// what fits at the wanted gap, the one whose gap comes closer to it.
    private static func gap(along length: CGFloat, dash: CGFloat, wanted: CGFloat) -> CGFloat {
        let fewer = (length / (dash + wanted)).rounded(.down)
        guard fewer >= 1 else { return wanted }
        let more = fewer + 1
        let wider = (length - fewer * dash) / fewer
        let narrower = (length - more * dash) / more
        return narrower <= 0 || abs(wider - wanted) < abs(narrower - wanted) ? wider : narrower
    }
}
