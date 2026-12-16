import AppKit
import SwiftUI

/// The design's colour tokens (`THEMES` in `design/prototype/Essentials-v1.dc.html`, and the spec
/// sheet's § Colours), read from the environment as `\.surfaceTokens`, so they follow the view's
/// appearance.
struct SurfaceTokens {
    /// `--fg`: text.
    let fg: Color
    /// `--fg2`: secondary text, such as sizes, dates, section titles and the idle zone's words.
    let fg2: Color
    /// `--fg3`: the zone's idle borders, field rings, Recent's marks, and the bar of a job that's
    /// preparing, reconnecting or failed.
    let fg3: Color
    /// `--sep`: the lines between sections, and under a tile's "then send" strip.
    let separator: Color
    /// `--hover`: a row under the pointer.
    let hover: Color
    /// `--fill`: progress tracks, pop-up buttons, the segmented track, neutral discs and buttons,
    /// a switch that's off.
    let fill: Color
    /// `--field`: a text field's background.
    let field: Color
    /// `--red`: errors in text.
    let red: Color
    /// `--orange`: warnings in text: "expires tomorrow", "Paused", "over the 30 GB limit".
    let orange: Color
    /// `--mat`: the surface's background, over the blur of what's behind it.
    let material: Color
    /// From `--shadow`: the drop shadow's colour, the hairline just outside the surface, and in
    /// dark mode a hairline highlight just inside it.
    let shadow: Color
    let outline: Color
    let innerHighlight: Color?
    /// `--segon`: the selected segment of a segmented control.
    let segmentOn: Color

    /// `--acc`: the accent colour the user picked in System Settings. The design's swatch is the
    /// system's blue, #007AFF (#0A84FF in its dark theme).
    var accent: Color { Color(nsColor: .controlAccentColor) }

    /// The accent at 14 %: a drop target under the pointer.
    var accentTint: Color { accent.opacity(0.14) }

    /// `--fg` as an opaque colour and an opacity, for text fields, whose text AppKit draws opaque
    /// whatever the colour's alpha.
    let fieldText: Color
    let fieldTextOpacity: Double

    static let light = SurfaceTokens(
        fg: Color(0x000000, 0.86), fg2: Color(0x000000, 0.56), fg3: Color(0x000000, 0.3),
        separator: Color(0x000000, 0.1), hover: Color(0x000000, 0.06), fill: Color(0x000000, 0.09),
        field: Color(0xFFFFFF), red: Color(0xD92D20), orange: Color(0xB86200),
        material: Color(0xF0F0F3, 0.8),
        shadow: Color(0x000000, 0.2), outline: Color(0x000000, 0.16), innerHighlight: nil,
        segmentOn: Color(0xFFFFFF),
        fieldText: .black, fieldTextOpacity: 0.86)

    static let dark = SurfaceTokens(
        fg: Color(0xFFFFFF, 0.88), fg2: Color(0xFFFFFF, 0.58), fg3: Color(0xFFFFFF, 0.3),
        separator: Color(0xFFFFFF, 0.1), hover: Color(0xFFFFFF, 0.08), fill: Color(0xFFFFFF, 0.14),
        field: Color(0x000000, 0.28), red: Color(0xFF6B5E), orange: Color(0xFFB340),
        material: Color(0x28282C, 0.76),
        shadow: Color(0x000000, 0.5), outline: Color(0x000000, 0.7), innerHighlight: Color(0xFFFFFF, 0.14),
        segmentOn: Color(0xFFFFFF, 0.24),
        fieldText: .white, fieldTextOpacity: 0.88)

    /// The bubbles' "too big" and error discs, the same in both appearances.
    static let warningBadge = Color(0xFF9500)
    static let errorBadge = Color(0xFF3B30)

    /// A tool's tile in the Tools section, top to bottom: taken from the app icon's faces, and the
    /// only colour in the app besides the accent (spec sheet § Colours, "tool tiles").
    static func tile(for tool: Tool) -> (top: Color, bottom: Color) {
        switch tool {
        case .send: (Color(0x1F9C8C), Color(0x17806F))
        case .compress: (Color(0x3A8DE0), Color(0x2A6FC4))
        case .windows: (Color(0x6A68E0), Color(0x4F4CC8))
        }
    }
}

extension EnvironmentValues {
    var surfaceTokens: SurfaceTokens { colorScheme == .dark ? .dark : .light }
}

extension Color {
    /// An sRGB colour from a CSS hex value, as the design writes them.
    init(_ hex: UInt32, _ opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

extension View {
    /// The system font at one of the design's sizes, in the line box Chrome gives it, so text sits
    /// where the prototype has it. `lineHeight` is CSS's `line-height` where the design sets one
    /// (15 for 11 pt notes); otherwise it's `SurfaceLine.height`.
    ///
    /// Only the box differs from SwiftUI's own: SwiftUI's lines are a point taller (16, 15 and 14
    /// for 13, 12 and 11 pt), and a line centred in Chrome's box has its baseline exactly where
    /// Chrome puts it.
    func surfaceFont(_ size: CGFloat, _ weight: Font.Weight = .regular, lineHeight: CGFloat? = nil) -> some View {
        font(.system(size: size, weight: weight))
            .frame(height: lineHeight ?? SurfaceLine.height(size))
    }

    /// Text that may wrap, at one of the design's sizes: every line gets `lineHeight` (CSS's
    /// `line-height`, or Chrome's own when the design sets none), with its baseline where Chrome
    /// puts it. SwiftUI keeps a line's ascent and gives or takes the difference under the
    /// baseline, where CSS splits it above and below, so the text is moved by half of it.
    func surfaceParagraph(_ size: CGFloat, _ weight: Font.Weight = .regular, lineHeight: CGFloat? = nil) -> some View {
        let height = lineHeight ?? SurfaceLine.height(size)
        return font(.system(size: size, weight: weight))
            .lineHeight(.exact(points: height))
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: (height - SurfaceLine.naturalHeight(size)) / 2)
    }
}

enum SurfaceLine {
    /// Chrome's `line-height: normal` for the system font on a Retina display, where the design
    /// was drawn and approved: 15 pt at 13 px, 14 at 12, 13 at 11. (On a 1× display Chrome rounds
    /// the font's ascent and descent to whole pixels instead, and its lines are 16, 15 and 13.)
    static func height(_ size: CGFloat) -> CGFloat {
        naturalHeight(size) - 1
    }

    /// SwiftUI's own line height for the system font: 16 pt at 13, 15 at 12, 14 at 11.
    static func naturalHeight(_ size: CGFloat) -> CGFloat {
        size + 3
    }
}

/// A button that only shows its label: the surfaces draw their own hover states, and the design's
/// buttons have no pressed look.
struct BareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
    }
}

extension View {
    /// `animation`, unless Reduce Motion is on: the prototype switches every transition off under
    /// `prefers-reduced-motion`.
    func surfaceAnimation<Value: Equatable>(_ animation: Animation, value: Value) -> some View {
        modifier(MotionAwareAnimation(animation: animation, value: value))
    }
}

extension View {
    /// The foreground colour, changing over 100 ms when it changes, and nothing else with it: the
    /// zone's words turn accent as their text changes, and the new text mustn't slide into place.
    func highlightedForeground(_ color: Color) -> some View {
        modifier(HighlightedForeground(color: color))
    }
}

private struct HighlightedForeground: ViewModifier {
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .surfaceHighlight) { $0.foregroundStyle(color) }
    }
}

private struct MotionAwareAnimation<Value: Equatable>: ViewModifier {
    let animation: Animation
    let value: Value

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension Animation {
    /// A drop target's tint, border and words change over 100 ms ease-out (spec sheet § Timing).
    static let surfaceHighlight = Animation.easeOut(duration: 0.1)
    /// Entrances, and Custom's size bar: 120 ms ease-out.
    static let surfaceEntrance = Animation.easeOut(duration: 0.12)
}
