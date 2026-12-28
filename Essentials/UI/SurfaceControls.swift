import SwiftUI

/// A name whose end never truncates (`SplitName`): the head gets the ellipsis, while the tail,
/// with the extension, stays whole, followed by `suffix` (" · 2.4 GB"), which stays whole too. A
/// truncated head takes all the room the tail leaves, as the prototype's shrinking flex item
/// does, so its ellipsis can stand a little apart from the tail.
struct SplitNameText: View {
    let name: SplitName
    var suffix = ""

    var body: some View {
        let tail = Text(name.tail + suffix).lineLimit(1).fixedSize()
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                Text(name.head).lineLimit(1).fixedSize()
                tail
            }
            HStack(spacing: 0) {
                Text(name.head)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                tail
            }
        }
    }
}

/// The design's small inline icons, from their SVG paths: stroked in viewBox units and scaled to
/// the frame as an SVG is, keeping the viewBox's proportions and centred.
nonisolated struct SurfaceIcon: Shape {
    enum Kind {
        /// The "copied" discs' check (viewBox 16).
        case check
        /// The "!" of the warning and error discs (viewBox 16).
        case exclamation
        /// ↗, "Open in browser" (viewBox 14).
        case openArrow
        /// The magnifier, "Show in Finder" (viewBox 14).
        case magnifier
        /// ×, "Cancel" and "Clear" (viewBox 10).
        case cross
        /// A pop-up button's up and down chevrons (viewBox 8 × 12).
        case upDown
        /// ‹, back from the presets level (viewBox 8 × 12).
        case back
        /// ˄ and ˅, for moving a preset in its list (viewBox 12). Not in the design.
        case moveUp, moveDown
        /// A QR code's three corners and a few of its squares (viewBox 14). Not in the design.
        case code
    }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    func path(in rect: CGRect) -> Path {
        let (viewBox, outline) = Self.outline(of: kind)
        let scale = min(rect.width / viewBox.width, rect.height / viewBox.height)
        let transform = CGAffineTransform(translationX: rect.midX - viewBox.width * scale / 2,
                                          y: rect.midY - viewBox.height * scale / 2)
            .scaledBy(x: scale, y: scale)
        return Path(outline).applying(transform)
    }

    private static func outline(of kind: Kind) -> (viewBox: CGSize, path: CGPath) {
        switch kind {
        case .check:
            return (CGSize(width: 16, height: 16), stroke([(3.5, 8.4), (6.5, 11.4), (12.5, 4.8)], width: 2))
        case .exclamation:
            let path = CGMutablePath()
            path.addPath(stroke([(8, 3.6), (8, 8.8)], width: 2))
            path.addEllipse(in: CGRect(x: 8 - 1.1, y: 12.1 - 1.1, width: 2.2, height: 2.2))
            return (CGSize(width: 16, height: 16), path)
        case .openArrow:
            let path = CGMutablePath()
            path.addPath(stroke([(4.5, 2.5), (11.5, 2.5), (11.5, 9.5)], width: 1.6))
            path.addPath(stroke([(11.5, 2.5), (2.5, 11.5)], width: 1.6))
            return (CGSize(width: 14, height: 14), path)
        case .magnifier:
            let path = CGMutablePath()
            path.addPath(CGPath(ellipseIn: CGRect(x: 2, y: 2, width: 8, height: 8), transform: nil)
                .copy(strokingWithWidth: 1.6, lineCap: .round, lineJoin: .round, miterLimit: 4))
            path.addPath(stroke([(9, 9), (12.2, 12.2)], width: 1.6))
            return (CGSize(width: 14, height: 14), path)
        case .cross:
            let path = CGMutablePath()
            path.addPath(stroke([(2, 2), (8, 8)], width: 1.6))
            path.addPath(stroke([(8, 2), (2, 8)], width: 1.6))
            return (CGSize(width: 10, height: 10), path)
        case .upDown:
            let path = CGMutablePath()
            path.addPath(stroke([(1.5, 4.2), (4, 1.7), (6.5, 4.2)], width: 1.5))
            path.addPath(stroke([(1.5, 7.8), (4, 10.3), (6.5, 7.8)], width: 1.5))
            return (CGSize(width: 8, height: 12), path)
        case .back:
            return (CGSize(width: 8, height: 12), stroke([(6, 1.5), (2, 6), (6, 10.5)], width: 1.7))
        case .moveUp:
            return (CGSize(width: 12, height: 12), stroke([(2.5, 8), (6, 4.5), (9.5, 8)], width: 1.6))
        case .moveDown:
            return (CGSize(width: 12, height: 12), stroke([(2.5, 4.5), (6, 8), (9.5, 4.5)], width: 1.6))
        case .code:
            let path = CGMutablePath()
            for corner in [CGPoint(x: 1.7, y: 1.7), CGPoint(x: 8.3, y: 1.7), CGPoint(x: 1.7, y: 8.3)] {
                path.addPath(CGPath(roundedRect: CGRect(x: corner.x, y: corner.y, width: 4, height: 4), cornerWidth: 0.8, cornerHeight: 0.8, transform: nil)
                    .copy(strokingWithWidth: 1.4, lineCap: .round, lineJoin: .round, miterLimit: 4))
            }
            for square in [CGPoint(x: 7.6, y: 7.6), CGPoint(x: 11, y: 7.6), CGPoint(x: 9.3, y: 9.3), CGPoint(x: 7.6, y: 11), CGPoint(x: 11, y: 11)] {
                path.addRect(CGRect(x: square.x, y: square.y, width: 1.7, height: 1.7))
            }
            return (CGSize(width: 14, height: 14), path)
        }
    }

    private static func stroke(_ points: [(CGFloat, CGFloat)], width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4)
    }
}

/// The 28 pt disc at the start of each bubble and of Custom compression's header.
struct SurfaceDisc<Mark: View>: View {
    let color: Color
    @ViewBuilder let mark: Mark

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 28, height: 28)
            .overlay { mark }
            .accessibilityHidden(true)
    }
}

/// The design's buttons: 24 pt high, radius 6, 12 pt text with 12 pt at its sides. Prominent ones
/// are accent with semibold white text; the others `--fill` with regular text. "Ready to send"'s
/// Send in the panel is the same at 22 pt.
struct SurfaceButton: View {
    let title: String
    var isProminent = true
    var height: CGFloat = 24
    let action: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        Button(action: action) {
            Text(title)
                .surfaceFont(12, isProminent ? .semibold : .regular)
                .foregroundStyle(isProminent ? .white : tokens.fg)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: height)
                .background(isProminent ? tokens.accent : tokens.fill,
                            in: RoundedRectangle(cornerRadius: 6, style: .circular))
        }
        .buttonStyle(BareButtonStyle())
    }
}

/// A button that is only words in the accent colour, 11 pt semibold: Try Again on a failed row,
/// Quit It and Open Settings under a tool.
struct SurfaceLinkButton: View {
    let title: String
    let action: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        Button(action: action) {
            Text(title)
                .surfaceFont(11, .semibold)
                .foregroundStyle(tokens.accent)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(BareButtonStyle())
    }
}

/// The line between sections: 1 pt of `--sep`, 10 pt in from the sides, 4 pt above and below
/// unless told otherwise (Custom compression's first has none above).
struct SurfaceSeparator: View {
    var top: CGFloat = 4

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        Rectangle()
            .fill(tokens.separator)
            .frame(height: 1)
            .padding(EdgeInsets(top: top, leading: 10, bottom: 4, trailing: 10))
            .accessibilityHidden(true)
    }
}

/// A section's title: 11 pt semibold `--fg2`, padding 6 10 2.
struct SectionTitle: View {
    let title: String

    @Environment(\.surfaceTokens) private var tokens

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .surfaceFont(11, .semibold)
            .foregroundStyle(tokens.fg2)
            .padding(EdgeInsets(top: 6, leading: 10, bottom: 2, trailing: 10))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The design's text field, for an email address and for a preset's name: `--field`, a hairline ring and a 3 pt accent ring
/// at 40 %. The rings always show, because the field is only on screen while it's being typed in.
/// It takes focus as soon as its surface comes in, which needs its window to be key.
struct SurfaceField: View {
    /// What it's for, for VoiceOver.
    let label: String
    @Binding var text: String
    var placeholder = ""
    let fontSize: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let horizontalPadding: CGFloat
    let onSubmit: () -> Void
    var onFocusLost: (() -> Void)?

    @Environment(\.surfaceTokens) private var tokens
    @Environment(\.isSurfaceShown) private var isSurfaceShown
    @FocusState private var isFocused: Bool
    /// Whether the field has had focus, so losing it means something: a field that never got it
    /// (its window wasn't key) mustn't report that it left.
    @State private var hasBeenFocused = false

    /// Chrome's placeholder grey, the same in both appearances.
    private static let placeholderColor = Color(0x757575)

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: fontSize))
            .foregroundStyle(tokens.fieldText)
            .opacity(tokens.fieldTextOpacity)
            .autocorrectionDisabled()
            .focusEffectDisabled()
            .accessibilityLabel(label)
            .focused($isFocused)
            .onSubmit(onSubmit)
            .background(alignment: .leading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(.system(size: fontSize))
                        .foregroundStyle(Self.placeholderColor)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background(tokens.field, in: RoundedRectangle(cornerRadius: cornerRadius, style: .circular))
            .overlay { rings.allowsHitTesting(false) }
            // Once the surface is in: a field in a transparent view can't take focus.
            .onChange(of: isSurfaceShown, initial: true) { _, shown in
                if shown { isFocused = true }
            }
            .onChange(of: isFocused) { _, focused in
                if focused {
                    hasBeenFocused = true
                } else if hasBeenFocused {
                    onFocusLost?()
                }
            }
    }

    /// `0 0 0 .5px var(--fg3), 0 0 0 3px` accent at 40 %: the hairline is drawn over the wide ring.
    private var rings: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius + 3, style: .circular)
                .strokeBorder(tokens.accent.opacity(0.4), lineWidth: 3)
                .padding(-3)
            RoundedRectangle(cornerRadius: cornerRadius + 0.5, style: .circular)
                .strokeBorder(tokens.fg3, lineWidth: 0.5)
                .padding(-0.5)
        }
    }
}

/// The design's switch, drawn: a 26 × 15 pt track, accent when on and `--fill` when off, with a
/// 12 pt white knob.
struct SurfaceSwitch: View {
    let isOn: Bool

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        Capsule()
            .fill(isOn ? tokens.accent : tokens.fill)
            .frame(width: 26, height: 15)
            .overlay(alignment: .topLeading) {
                SoftShadowed(shape: Circle(), blur: 1.5, y: 0.5, opacity: 0.3) {
                    Circle().fill(.white)
                }
                .frame(width: 12, height: 12)
                .offset(x: isOn ? 12.5 : 1.5, y: 1.5)
            }
            .surfaceAnimation(.surfaceHighlight, value: isOn)
    }
}

/// A switch that can be clicked, with its name for VoiceOver and a tooltip. Dimmed, it shows its
/// state but doesn't turn: a tool that's working can't be switched off.
struct SwitchButton: View {
    let label: String
    let isOn: Bool
    var isDimmed = false
    var help = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SurfaceSwitch(isOn: isOn)
        }
        .buttonStyle(BareButtonStyle())
        // Dimmed as one piece, as CSS's `opacity` dims an element: the knob stays whole over its track.
        .compositingGroup()
        .opacity(isDimmed ? 0.45 : 1)
        .disabled(isDimmed)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A small CSS box-shadow round a shape: `0 {y}px {blur}px` black at `opacity`, painted only
/// outside the shape, as CSS paints it, so it doesn't darken a translucent one (the chosen segment
/// in dark mode). Drawn in a canvas, which the Debug gallery's offscreen render shows too.
struct SoftShadowed<S: Shape, Content: View>: View {
    let shape: S
    let blur: CGFloat
    let y: CGFloat
    let opacity: Double
    @ViewBuilder let content: Content

    var body: some View {
        // Room round the shape for the shadow to fade out in.
        let reach = blur * 2 + abs(y)
        content.background {
            Canvas { context, size in
                let rect = CGRect(x: reach, y: reach, width: size.width - reach * 2, height: size.height - reach * 2)
                var shadow = context
                // CSS's blur radius is twice the Gaussian's standard deviation, which is what the
                // canvas's filter takes.
                shadow.addFilter(.blur(radius: blur / 2))
                shadow.fill(shape.path(in: rect.offsetBy(dx: 0, dy: y)), with: .color(.black.opacity(opacity)))
                var cut = context
                cut.blendMode = .destinationOut
                cut.fill(shape.path(in: rect), with: .color(.black))
            }
            .padding(-reach)
            .allowsHitTesting(false)
        }
    }
}

/// A full-width row that highlights under the pointer and runs its action on a click: the footer's
/// rows and the presets level's back row. Radius 7, `--hover`.
struct HoverRow<Content: View>: View {
    var height: CGFloat = 28
    let action: () -> Void
    @ViewBuilder let content: Content

    @Environment(\.surfaceTokens) private var tokens
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: height)
                .background(isHovered ? tokens.hover : .clear, in: RoundedRectangle(cornerRadius: 7, style: .circular))
        }
        .buttonStyle(BareButtonStyle())
        .onHover { isHovered = $0 }
    }
}

/// A 4 pt bar on a `--fill` track, radius 2: a job's progress, and Custom compression's size.
struct SurfaceBar: View {
    let fraction: Double
    let color: Color

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .circular)
            .fill(tokens.fill)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    RoundedRectangle(cornerRadius: 2, style: .circular)
                        .fill(color)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .circular))
            .frame(height: 4)
    }
}

/// The 18 pt round × on a job's row, and on what's collected. It darkens under the pointer.
struct CancelButton: View {
    var help = "Cancel"
    let action: () -> Void

    @Environment(\.surfaceTokens) private var tokens
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(isHovered ? tokens.fg3 : tokens.fill)
                .frame(width: 18, height: 18)
                .overlay {
                    SurfaceIcon(.cross)
                        .fill(isHovered ? tokens.fg : tokens.fg2)
                        .frame(width: 8, height: 8)
                }
        }
        .buttonStyle(BareButtonStyle())
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
