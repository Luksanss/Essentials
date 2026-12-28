import CoreGraphics
import Foundation

// What each surface shows, as plain values. The model works these out from its state
// (`Essentials/Model/Presentation/`), with every string as the design's spec sheet has it
// (`design/prototype/Essentials-v1-spec.dc.html` § Every string), and the views
// (`Essentials/UI/`) only draw them and report what the user did through `SurfaceActions`.
// So the wording can be tested without a view, and a view can be rendered without the model.

/// A name split so its end, with the extension, never truncates: the head takes the ellipsis and
/// the tail stays whole. The prototype's `split`.
nonisolated struct SplitName: Equatable, Sendable {
    var head: String
    var tail: String = ""

    var full: String { head + tail }
}

// MARK: The drop zone

/// One place on the zone a drop can land.
nonisolated enum DropTarget: Hashable, Sendable {
    /// The send area: the drop goes out as one Úschovna link, along with anything collected.
    case send
    /// The send area while ⌥ is held: the drop is added to "Ready to send".
    case add
    /// A preset tile's body: compress with that preset.
    case compress(presetID: String)
    /// A preset tile's "then send" strip: compress, then send the results as one link.
    case compressThenSend(presetID: String)
    /// Custom…: the drop opens the settings; nothing compresses yet.
    case custom
}

/// The drop zone, final design A · Shelf (spec sheet § The drop zone).
nonisolated struct ZoneContent: Equatable, Sendable {
    enum Shape: Equatable, Sendable {
        /// The send area alone, 300 × 88: a folder, a PDF or a mixed drag, ⌥ held, or Compressor off.
        case sendOnly
        /// The send area, a tile per preset with its "then send" strip, and Custom…: 300 × 199.5,
        /// as the design's CSS adds up; its window comes out a whole 200.
        case shelf
        /// quickUschovna off or paused: a header line, tiles without strips, and Custom…: 300 × 155.
        case compressOnly
    }

    struct Tile: Equatable, Sendable {
        var presetID: String
        /// "Discord"
        var name: String
        /// "Up to 20 MB", or the photo hint while only images are dragged.
        var hint: String
    }

    var shape: Shape
    /// The mark in the send area (22 pt) or the header (18 pt): `.send`, `.sendOpen`, `.compress`
    /// or `.custom`.
    var glyph: Glyph
    /// "Drop here to send", "Release to compress for Discord"… The zone always names what the drop
    /// would make.
    var title: String
    /// The line under the title, in two parts: `detail.head` truncates in the middle of the line,
    /// `detail.tail` never does (" · 2.4 GB", "(Discord).mp4 · about 18.8 MB").
    var detail: SplitName
    /// A target is under the pointer, so the title and mark are in the accent colour.
    var isSpeaking: Bool
    /// The detail line is orange: over the 30 GB limit.
    var isWarning: Bool
    /// `.send` or `.add`; nil when `shape` is `.compressOnly`.
    var mainTarget: DropTarget?
    /// The first three presets; empty when `shape` is `.sendOnly`.
    var tiles: [Tile]
    /// The target under the pointer, if any. Over the menu-bar icon it's the first target.
    var over: DropTarget?
}

/// Where the zone's targets are, in points from the surface's top-left corner (the surface is
/// `SurfaceMetrics.width` wide). One source for the view's layout and for telling which target a
/// drag is over.
nonisolated enum ZoneLayout {
    static let padding: CGFloat = 6
    static let gap: CGFloat = 6
    /// The send area when nothing else is offered, and when the shelf is under it.
    static let mainHeightAlone: CGFloat = 76
    static let mainHeightOnShelf: CGFloat = 64
    /// The header line when quickUschovna is off.
    static let headerHeight: CGFloat = 36
    /// A tile's dashed border.
    static let border: CGFloat = 1.5
    /// A tile's "then send" strip, and the hairline under it.
    static let stripHeight: CGFloat = 24
    static let stripRule: CGFloat = 0.5
    /// A tile's preset part, under a strip and without one.
    static let bodyHeight: CGFloat = 54
    static let bodyHeightAlone: CGFloat = 62
    static let customHeight: CGFloat = 30

    static func height(of shape: ZoneContent.Shape) -> CGFloat {
        switch shape {
        case .sendOnly: padding + mainHeightAlone + padding
        case .shelf: padding + mainHeightOnShelf + gap + tileHeight(hasStrip: true) + gap + customHeight + padding
        case .compressOnly: padding + headerHeight + gap + tileHeight(hasStrip: false) + gap + customHeight + padding
        }
    }

    /// A whole tile, border included: 81.5 with a strip (1.5 + 24 + 0.5 + 54 + 1.5), 65 without.
    static func tileHeight(hasStrip: Bool) -> CGFloat {
        hasStrip ? border + stripHeight + stripRule + bodyHeight + border : border + bodyHeightAlone + border
    }

    /// Every target's frame. The tiles share the width equally.
    static func frames(for content: ZoneContent) -> [(target: DropTarget, frame: CGRect)] {
        let width = SurfaceMetrics.width - 2 * padding
        var frames: [(DropTarget, CGRect)] = []
        var y = padding
        switch content.shape {
        case .sendOnly:
            if let main = content.mainTarget {
                frames.append((main, CGRect(x: padding, y: y, width: width, height: mainHeightAlone)))
            }
            return frames
        case .shelf:
            if let main = content.mainTarget {
                frames.append((main, CGRect(x: padding, y: y, width: width, height: mainHeightOnShelf)))
            }
            y += mainHeightOnShelf + gap
        case .compressOnly:
            y += headerHeight + gap
        }
        let hasStrip = content.shape == .shelf
        let count = CGFloat(max(content.tiles.count, 1))
        let tileWidth = (width - (count - 1) * gap) / count
        for (index, tile) in content.tiles.enumerated() {
            let x = padding + CGFloat(index) * (tileWidth + gap)
            if hasStrip {
                let strip = border + stripHeight + stripRule
                frames.append((.compressThenSend(presetID: tile.presetID), CGRect(x: x, y: y, width: tileWidth, height: strip)))
                frames.append((.compress(presetID: tile.presetID), CGRect(x: x, y: y + strip, width: tileWidth, height: bodyHeight + border)))
            } else {
                frames.append((.compress(presetID: tile.presetID), CGRect(x: x, y: y, width: tileWidth, height: tileHeight(hasStrip: false))))
            }
        }
        y += tileHeight(hasStrip: hasStrip) + gap
        frames.append((.custom, CGRect(x: padding, y: y, width: width, height: customHeight)))
        return frames
    }

    /// The target at a point on the surface, or the nearest one: the gaps and the padding belong
    /// to whichever target is closest, so a drop that lands between two still lands.
    static func target(at point: CGPoint, in content: ZoneContent) -> DropTarget? {
        func distance(_ frame: CGRect) -> CGFloat {
            let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
            let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
            return dx * dx + dy * dy
        }
        return frames(for: content).min { distance($0.frame) < distance($1.frame) }?.target
    }
}

// MARK: The bubble

/// The bubble under the icon: 300 wide, one at a time (spec sheet § Bubbles).
nonisolated enum BubbleContent: Equatable, Sendable {
    /// "Link copied" · name · size · "Expires Oct 18". A click opens the link; ↗ on hover.
    case linkCopied(name: SplitName, size: String, expires: String)
    /// "File copied" or "Files copied" · name · size · "From 2.4 GB · next to the original". A
    /// click shows it in Finder; a magnifier on hover.
    case fileCopied(title: String, name: SplitName, size: String, line: String)
    /// "Your email (the sender)", the field, and `hint`: "Press Return to send report.mov." or,
    /// in red, "That doesn’t look like an email address."
    case email(hint: String, isError: Bool)
    /// "45 GB is too big" · "Free packages are limited to 30 GB."
    case tooBig(title: String)
    /// "Úschovna isn’t answering" · "report.mov is waiting to be sent." · Try Again
    case notAnswering(name: SplitName)
    /// A compression that failed: a red disc, a title and one line. Not in the design, which has
    /// no failure for the Compressor; it borrows "Not answering"'s shape without the button.
    case failed(title: String, line: String)
    /// "Ready to send" · name · size · "Hold ⌥ as you drop to add more." · Send, Clear
    case readyToSend(name: SplitName, size: String)
    /// First launch, with an old app still running: a title, a sentence, a note, and `quitLabel`
    /// ("Quit Both" or "Quit It") beside Not Now.
    case oldApps(title: String, body: String, note: String, quitLabel: String)
}

// MARK: The panel

/// The panel a click on the icon opens (spec sheet § The panel).
nonisolated struct PanelContent: Equatable, Sendable {
    enum Level: Equatable, Sendable {
        case main
        /// One level down from Compressor's row: "‹ Compressor", then the presets.
        case presets
    }

    /// "Ready to send": what ⌥-drops have collected.
    struct Ready: Equatable, Sendable {
        var name: SplitName
        var size: String
    }

    struct ActivityRow: Equatable, Identifiable, Sendable {
        /// The job's.
        var id: UUID
        /// `.send` or `.compress`: whose row it is.
        var mark: Glyph
        var name: SplitName
        /// How full the bar is, from 0 to 1; nil for a job that's waiting, which has no bar.
        var fraction: Double?
        /// The bar is grey instead of accent: preparing, reconnecting or failed.
        var isMuted: Bool
        /// "1.1 GB of 2.4 GB · a few sec left", "Compressing for Discord · 25 sec left", "Waiting · Discord"…
        var status: String
        /// The status is red and Try Again follows it.
        var isFailed: Bool
    }

    struct RecentRow: Equatable, Identifiable, Sendable {
        enum Style: Equatable, Sendable {
            case normal
            /// Orange: a link with a day or less left.
            case soon
            /// Accent: "✓ Link copied", "✓ File copied".
            case confirmed
        }

        /// The record's.
        var id: UUID
        /// A link (↗ opens it in the browser) or compressed files (a magnifier shows them in Finder).
        var isLink: Bool
        var name: SplitName
        /// "212 MB · 13 days left", "9.6 MB · Discord · today", "6 files · 2.2 MB · Instagram · yesterday"
        var meta: String
        var style: Style
        /// "Copy the link again", "Copy the file again", "Copy the files again"
        var tooltip: String
    }

    struct Recent: Equatable, Sendable {
        var rows: [RecentRow]
        /// When there are no rows: "Links and files you make stay here for 14 days."
        var emptyText: String
    }

    struct ToolRow: Equatable, Identifiable, Sendable {
        enum StatusStyle: Equatable, Sendable {
            /// `fg2`: "⌘§ is on", "3 presets  ›"
            case secondary
            /// `fg3`: "Off"
            case tertiary
            /// Orange: "Paused", "Needs Accessibility"
            case warning
        }

        /// quickUschovna's second line while it's on: "Sender", then the address.
        struct Sender: Equatable, Sendable {
            /// The address, or "Add your email" (in accent) when there's none.
            var email: String
            var isPlaceholder: Bool
            /// The address has turned into a field (`SurfaceActions.emailDraft`).
            var isEditing: Bool
            /// "That doesn’t look like an email address.", under the field.
            var error: String?
        }

        /// A second line that needs an action: "The old BetterTab app is still running." Quit It.
        struct Note: Equatable, Sendable {
            var text: String
            var actionLabel: String
        }

        var tool: Tool
        var isOn: Bool
        /// The tool is working, so its switch is dimmed and doesn't turn.
        var isBusy: Bool
        /// "", "Off", "Paused", "3 presets  ›", "⌘§ is on", "Needs Accessibility"
        var status: String
        var statusStyle: StatusStyle
        /// The status is a button that goes to the presets level (Compressor, while on).
        var statusOpensPresets: Bool
        var sender: Sender?
        var note: Note?

        var id: Tool { tool }
    }

    struct PresetRow: Equatable, Identifiable, Sendable {
        var id: String
        var name: String
        /// "Up to 20 MB", or "1080p · 1080 px wide" when videos and photos differ.
        var hint: String
    }

    var level: Level
    var ready: Ready?
    /// Running jobs first, then the waiting ones.
    var activity: [ActivityRow]
    /// Nil while quickUschovna and Compressor are both off: the section is gone.
    var recent: Recent?
    /// Always the three, in the order quickUschovna, Compressor, BetterTab.
    var tools: [ToolRow]
    var launchAtLogin: Bool
    /// Nil: the last row is "Quit Essentials". Otherwise it has turned into "Quit while working?"
    /// with this under it ("report.mov hasn’t finished uploading."), and Cancel and Quit.
    var quitConfirmation: String?
    /// The presets level's rows.
    var presets: [PresetRow]
}

// MARK: Custom compression

/// What a drop on Custom… opens, in the zone's place (spec sheet § Custom compression). The
/// settings themselves are `SurfaceActions.customSettings`.
nonisolated struct CustomContent: Equatable, Sendable {
    /// The header's second line: "report.mov", then `size`.
    var name: SplitName
    /// " · 2.4 GB"
    var size: String
    /// Which sections show: only those for what was dropped.
    var showsVideo: Bool
    var showsPhotos: Bool
    /// "About 431.5 MB"
    var estimate: String
    /// " · from 2.4 GB"
    var from: String
    /// "−82 %", "+40 %", "0 %"
    var saving: String
    /// The bar: the result's share of the original, from 0.02 to 1.
    var fraction: Double
    /// "Next to the original, with “(Custom)” in its name", "6 files, into a new folder"
    var destination: String
    /// quickUschovna is on, so "Then send with quickUschovna" shows.
    var canSend: Bool
    /// "Compress", or "Compress & Send"
    var actionLabel: String
}

// MARK: What the views report

/// Everything a surface can ask for. `AppModel` is the real one; the design gallery has a stand-in
/// that does nothing.
protocol SurfaceActions: AnyObject {
    // The bubble
    /// A click on the bubble itself: opens the link, shows the file in Finder, or marks an error seen.
    func bubbleClicked()
    func setBubbleHovered(_ hovered: Bool)
    /// The text in whichever email field is open: the bubble's or the panel's.
    var emailDraft: String { get set }
    /// Return in the bubble's email field.
    func submitBubbleEmail()
    /// Try Again, in the bubble or on a failed row.
    func retry()
    /// Send and Clear, in "Ready to send" (the bubble's and the panel's).
    func sendCollected()
    func clearCollected()
    /// Quit Both / Quit It, and Not Now, in the first-launch bubble.
    func quitOldApps()
    func keepOldApps()

    // The panel
    func cancelJob(_ id: UUID)
    /// A click on a Recent row: the link or the files go on the clipboard again.
    func copyRecent(_ id: UUID)
    /// A Recent row's trailing button: opens the link in the browser, or shows the files in Finder.
    func openRecent(_ id: UUID)
    func setTool(_ tool: Tool, on: Bool)
    /// A tool row's note action: Quit It, or Open Settings.
    func toolNoteAction(_ tool: Tool)
    /// A click on the sender address; Return in its field; the field losing focus.
    func startEditingEmail()
    func commitPanelEmail()
    func endEditingEmail()
    func showPresets()
    func showMainPanel()
    func toggleLaunchAtLogin()
    func checkForUpdates()
    /// "Quit Essentials"; then Cancel or Quit under "Quit while working?".
    func quitClicked()
    func cancelQuit()
    func quitNow()

    // Custom compression
    var customSettings: CustomSettings { get set }
    /// Compress (or Compress & Send), and Return.
    func startCustomCompression()
    /// Cancel. Esc and a click elsewhere do the same through the model.
    func cancelCustomCompression()
}
