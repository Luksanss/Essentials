import AppKit

/// The menu-bar item: its icon follows `AppModel.iconGlyph`, a click opens or closes the panel (or
/// cancels Custom compression), and files dropped on it go to the zone's first target, or are
/// collected with ⌥ held. quickUschovna's.
final class StatusItemController {
    private let model: AppModel
    /// A fixed width, the prototype's 32 pt item, so the icon's wider drag-over image (its accent
    /// capsule) doesn't push the items beside it around.
    private let item = NSStatusBar.system.statusItem(withLength: 32)
    private let drop = FileDrop()
    /// Called when the item moves: at launch, as macOS slides it into its place in the menu bar,
    /// and later when the user ⌘-drags it along the bar or the displays change.
    var onMove: (() -> Void)?
    /// Called when a file drag comes onto the item, before the model hears of it.
    var onFilesOver: (([URL]) -> Void)?
    /// Kept for as long as the app runs, which is as long as this object lives.
    private var moveObservers: [NSObjectProtocol] = []
    /// Where the surfaces last hung, for when the item can't say.
    private var lastAnchor: (left: CGFloat, top: CGFloat, screen: NSRect)?

    init(model: AppModel) {
        self.model = model
        guard let button = item.button else { return }
        button.setAccessibilityLabel("Essentials")
        button.target = self
        button.action = #selector(clicked)
        if let window = button.window {
            // With only BetterTab on there's nothing to drop files on, so the icon refuses them.
            drop.accepts = { [weak model] urls in model?.acceptsDrop(of: urls, adding: FileDrop.isAddingHeld) ?? false }
            drop.onEnter = { [weak self] urls in self?.onFilesOver?(urls) }
            drop.onHover = { [weak model] over in model?.dragOverIcon(over) }
            drop.onAdding = { [weak model] adding in model?.dragAdding(adding) }
            drop.onDrop = { [weak model] urls, adding, _ in model?.drop(urls, on: nil, adding: adding) }
            drop.attach(to: window)
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
                moveObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onMove?() }
                })
            }
        }
        observe { [weak self] in self?.update() }
    }

    /// Where the surfaces hang, in screen coordinates: their left edge, 8 pt left of the item and
    /// kept 8 pt inside the screen, their top, 6 pt under the menu bar, and the item's screen.
    ///
    /// Nil until the item is in its place. A status item's window starts out empty in the screen's
    /// bottom-left corner and is slid into the menu bar over the first tenth of a second (seen on
    /// macOS 27: `{0, 0, 48, 0}`, then `{0, 949, 48, 33}`, `{869, 916, …}` and so on up to
    /// `{869, 949, 48, 33}`). quickUschovna never shows anything that early; Essentials' first
    /// launch does, so a surface waits for the item (`onMove` says when to look again).
    ///
    /// Once it has been in place, a moment when it isn't (no screen, or somewhere odd, as may
    /// happen while a full-screen Space hides the menu bar) gives the last place it was: a bubble
    /// still comes out there, as quickUschovna's does.
    var surfaceAnchor: (left: CGFloat, top: CGFloat, screen: NSRect)? {
        guard let button = item.button, let window = button.window,
              let screen = window.screen?.frame, Self.isInMenuBar(window.frame, on: screen) else { return lastAnchor }
        let itemFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
        let lowest = screen.minX + SurfaceMetrics.screenMargin
        let highest = screen.maxX - SurfaceMetrics.screenMargin - SurfaceMetrics.width
        let left = min(max(itemFrame.minX - SurfaceMetrics.leadingOffset, lowest), highest)
        let anchor = (left, window.frame.minY - SurfaceMetrics.gapBelowMenuBar, screen)
        lastAnchor = anchor
        return anchor
    }

    /// Whether the item's window has reached the menu bar: it has a height, it's away from the
    /// screen's left edge, where no item can sit, and its top is at the top of the screen (or above
    /// it, while the menu bar hides itself).
    private static func isInMenuBar(_ frame: NSRect, on screen: NSRect) -> Bool {
        frame.height > 0 && frame.minX > screen.minX && frame.maxY >= screen.maxY - 1
    }

    /// The item itself, in screen coordinates, for the Debug tools.
    var itemFrame: NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// What takes the item's drops, for the Debug tools.
    var dropDestination: FileDrop { drop }

    /// Where a file drag opens the drop zone before it reaches the item: the zone's place, widened
    /// by `SurfaceMetrics.dropZoneApproach` to its sides and below, and the menu bar above it. The
    /// zone's height changes with what it offers, so this goes by its tallest shape with the
    /// presets there are: the area a drag has to reach then doesn't move with ⌥ or with what's
    /// dragged. The row of formats isn't counted: the margin is more than it takes, and the zone
    /// shouldn't open any further from the icon for it.
    var dropZoneApproach: NSRect? {
        guard let anchor = surfaceAnchor else { return nil }
        let margin = SurfaceMetrics.dropZoneApproach
        let small = max(0, model.presets.count - PresetRules.bigTiles)
        let tallest = [ZoneContent.Shape.sendOnly, .shelf, .compressOnly].map { ZoneLayout.height(of: $0, smallTiles: small) }.max() ?? 0
        let bottom = anchor.top - tallest - margin
        return NSRect(x: anchor.left - margin, y: bottom,
                      width: SurfaceMetrics.width + 2 * margin, height: anchor.screen.maxY - bottom)
    }

    private func update() {
        guard let button = item.button else { return }
        button.image = MenuBarIconRenderer.image(for: model.iconGlyph)
        // The prototype shades the item while the panel or Custom compression is open, like an
        // open menu.
        button.highlight(model.isPanelOpen || model.custom != nil)
    }

    @objc private func clicked() {
        model.togglePanel()
    }
}
