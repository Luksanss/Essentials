import AppKit
import SwiftUI

// Custom compression's controls: macOS's own kinds (a pop-up button, a segmented control, a
// slider) drawn at menu size to the spec sheet's numbers, so they sit in a 28 pt row of a 300 pt
// surface. They work in a panel that never activates the app: the first click acts, and nothing
// needs the app to be frontmost.

// MARK: - Pop-up button

/// A pop-up button: 22 pt high, radius 6, on `--fill`, 12 pt text with 9 pt before it and 24 pt
/// after, where the up and down chevrons sit 8 pt from the edge. As wide as its widest choice, as
/// a pop-up button is, so it doesn't change size with the choice. A click opens a real menu over
/// it with the current choice ticked.
struct PopUpButton<Option: Hashable>: View {
    /// The setting's name, for VoiceOver: "Size limit".
    let title: String
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        ZStack(alignment: .leading) {
            ForEach(options, id: \.self) { option in
                Text(label(option)).hidden()
            }
            Text(label(selection))
        }
        .surfaceFont(12)
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(tokens.fg)
        .padding(EdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 24))
        .frame(height: 22)
        .background(tokens.fill, in: RoundedRectangle(cornerRadius: 6, style: .circular))
        .overlay(alignment: .topTrailing) {
            SurfaceIcon(.upDown)
                .fill(tokens.fg2)
                .frame(width: 7, height: 10)
                .padding(.top, 6)
                .padding(.trailing, 8)
        }
        .accessibilityHidden(true)
        .overlay {
            PopUpMenuAnchor(title: title, labels: options.map(label),
                            selectedIndex: options.firstIndex(of: selection) ?? 0) { index in
                if options.indices.contains(index) { selection = options[index] }
            }
        }
    }
}

/// The part of a `PopUpButton` that is AppKit's: an invisible view over the drawn button that
/// takes the click (or Space and the arrow keys, with Full Keyboard Access) and pops up an
/// `NSMenu`, and that VoiceOver sees as the pop-up button.
private struct PopUpMenuAnchor: NSViewRepresentable {
    let title: String
    let labels: [String]
    let selectedIndex: Int
    let onPick: (Int) -> Void

    func makeNSView(context: Context) -> PopUpAnchorView {
        PopUpAnchorView()
    }

    func updateNSView(_ view: PopUpAnchorView, context: Context) {
        view.title = title
        view.labels = labels
        view.selectedIndex = selectedIndex
        view.onPick = onPick
    }
}

final class PopUpAnchorView: NSView {
    var title = ""
    var labels: [String] = []
    var selectedIndex = 0
    var onPick: (Int) -> Void = { _ in }

    /// Where the ticked item's corner goes, from the button's: far enough left and up that the
    /// item's words lie over the button's, as a pop-up button's do.
    private static let menuOffset = NSPoint(x: -14, y: -1)

    override var isFlipped: Bool { true }

    /// The panel isn't key, and the app isn't active: the first click still opens the menu.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }

    override func mouseDown(with event: NSEvent) {
        showMenu()
    }

    override func keyDown(with event: NSEvent) {
        // Space, and the down and up arrows.
        if [49, 125, 126].contains(event.keyCode) {
            showMenu()
        } else {
            super.keyDown(with: event)
        }
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }

    override func becomeFirstResponder() -> Bool {
        noteFocusRingMaskChanged()
        return super.becomeFirstResponder()
    }

    /// Builds the menu afresh and tracks it. Returns once it has closed; a choice has been
    /// reported through `onPick` by then.
    func showMenu() {
        guard !labels.isEmpty else { return }
        let menu = makeMenu()
        let ticked = menu.items.indices.contains(selectedIndex) ? menu.items[selectedIndex] : nil
        menu.popUp(positioning: ticked, at: Self.menuOffset, in: self)
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        menu.minimumWidth = bounds.width - Self.menuOffset.x
        for (index, label) in labels.enumerated() {
            let item = NSMenuItem(title: label, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = index == selectedIndex ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    @objc private func pick(_ item: NSMenuItem) {
        onPick(item.tag)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityLabel() -> String? { title }

    override func accessibilityValue() -> Any? {
        labels.indices.contains(selectedIndex) ? labels[selectedIndex] : nil
    }

    override func accessibilityPerformPress() -> Bool {
        showMenu()
        return true
    }
}

// MARK: - Segmented control

/// A segmented control: a `--fill` track with 2 pt of padding, radius 7, and 18 pt segments with
/// 9 pt at their sides, radius 5. The chosen one is white (white at 24 % in dark mode) with a
/// hairline shadow.
struct SegmentedControl<Option: Hashable>: View {
    /// The setting's name, for VoiceOver: "Codec".
    let title: String
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    @Environment(\.surfaceTokens) private var tokens

    private static var segment: RoundedRectangle { RoundedRectangle(cornerRadius: 5, style: .circular) }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isOn = option == selection
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .surfaceFont(12)
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(tokens.fg)
                        .padding(.horizontal, 9)
                        .frame(height: 18)
                        .background {
                            if isOn {
                                // `0 1px 2px rgba(0,0,0,.15), 0 0 0 .5px rgba(0,0,0,.06)`
                                SoftShadowed(shape: Self.segment, blur: 2, y: 1, opacity: 0.15) {
                                    Self.segment.fill(tokens.segmentOn)
                                }
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5.5, style: .circular)
                                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
                                        .padding(-0.5)
                                }
                            }
                        }
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(tokens.fill, in: RoundedRectangle(cornerRadius: 7, style: .circular))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

// MARK: - Slider

/// A slider with a few whole steps, 84 × 16 pt: an 8 pt track on `--fill`, accent up to a 16 pt
/// accent knob. A click or a drag anywhere on it moves the knob to the nearest step; with Full
/// Keyboard Access the arrow keys step it; VoiceOver adjusts it.
struct StepSlider: View {
    static let size = CGSize(width: 84, height: 16)
    private static let trackHeight: CGFloat = 8

    @Binding var value: Int
    let range: ClosedRange<Int>
    /// The setting's name, for VoiceOver: "Quality".
    let label: String
    var isEnabled = true

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        let knob = Self.size.height
        // The knob stays inside the track's ends, as the design's slider does.
        let travel = Self.size.width - knob
        let x = travel * fraction
        ZStack(alignment: .leading) {
            Capsule()
                .fill(tokens.fill)
                .frame(height: Self.trackHeight)
            Capsule()
                .fill(tokens.accent)
                .frame(width: x + knob / 2 + Self.trackHeight / 2, height: Self.trackHeight)
            Circle()
                .fill(tokens.accent)
                .frame(width: knob, height: knob)
                .offset(x: x)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            guard isEnabled else { return }
            set(step(at: drag.location.x, knob: knob, travel: travel))
        })
        // Like a button: in the key loop with Full Keyboard Access, and not focused by a click.
        .focusable(isEnabled, interactions: .activate)
        .onKeyPress(.leftArrow) { nudge(-1) }
        .onKeyPress(.downArrow) { nudge(-1) }
        .onKeyPress(.rightArrow) { nudge(1) }
        .onKeyPress(.upArrow) { nudge(1) }
        .surfaceAnimation(.surfaceHighlight, value: value)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(clamped - range.lowerBound + 1) of \(range.count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(clamped + 1)
            case .decrement: set(clamped - 1)
            @unknown default: break
            }
        }
    }

    private var clamped: Int { min(max(value, range.lowerBound), range.upperBound) }

    private var fraction: CGFloat {
        guard range.count > 1 else { return 0 }
        return CGFloat(clamped - range.lowerBound) / CGFloat(range.count - 1)
    }

    /// The step whose place is nearest to `x`, a point along the slider.
    private func step(at x: CGFloat, knob: CGFloat, travel: CGFloat) -> Int {
        guard travel > 0, range.count > 1 else { return range.lowerBound }
        let fraction = min(max((x - knob / 2) / travel, 0), 1)
        return range.lowerBound + Int((fraction * CGFloat(range.count - 1)).rounded())
    }

    private func set(_ step: Int) {
        let step = min(max(step, range.lowerBound), range.upperBound)
        if step != value { value = step }
    }

    private func nudge(_ by: Int) -> KeyPress.Result {
        guard isEnabled else { return .ignored }
        set(clamped + by)
        return .handled
    }
}
