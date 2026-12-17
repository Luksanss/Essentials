import SwiftUI

/// The panel a click on the icon opens (spec sheet § The panel), including its chrome and shadow
/// room. One surface, top to bottom, each section only when it has something: Ready to send,
/// Activity, Recent, Tools, then Launch at Login, Check for Updates… and Quit. Compressor's
/// presets are one level down, in the same surface.
struct PanelView: View {
    let content: PanelContent
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens

    init(content: PanelContent, actions: any SurfaceActions) {
        self.content = content
        self.actions = actions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch content.level {
            case .main: main
            case .presets: presets
            }
        }
        .foregroundStyle(tokens.fg)
        .surfaceChrome(padding: EdgeInsets(all: 6), entrance: .slideIn)
    }

    @ViewBuilder private var main: some View {
        if let ready = content.ready {
            SectionTitle("Ready to send")
            ReadyRow(ready: ready, send: actions.sendCollected, clear: actions.clearCollected)
            SurfaceSeparator()
        }
        if !content.activity.isEmpty {
            SectionTitle("Activity")
            ForEach(content.activity) { row in
                ActivityRowView(row: row, cancel: { actions.cancelJob(row.id) }, retry: actions.retry)
            }
            SurfaceSeparator()
        }
        if let recent = content.recent {
            SectionTitle("Recent")
            RecentList(recent: recent, actions: actions)
            SurfaceSeparator()
        }
        SectionTitle("Tools")
        ForEach(content.tools) { row in
            ToolRowView(row: row, actions: actions)
        }
        SurfaceSeparator()
        HoverRow(action: actions.toggleLaunchAtLogin) {
            HStack(spacing: 8) {
                Text("Launch at Login")
                    .surfaceFont(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SurfaceSwitch(isOn: content.launchAtLogin)
            }
            .padding(.horizontal, 10)
        }
        .accessibilityValue(content.launchAtLogin ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        HoverRow(action: actions.checkForUpdates) {
            FooterLabel("Check for Updates…")
        }
        SurfaceSeparator()
        if let detail = content.quitConfirmation {
            QuitConfirmation(detail: detail, cancel: actions.cancelQuit, quit: actions.quitNow)
        } else {
            HoverRow(action: actions.quitClicked) {
                FooterLabel("Quit Essentials")
            }
        }
    }

    /// One level down from Compressor's row: back, then the presets as they are. Making and
    /// editing them isn't designed yet (`docs/design-brief-compress-v1.md`).
    @ViewBuilder private var presets: some View {
        HoverRow(action: actions.showMainPanel) {
            HStack(spacing: 6) {
                SurfaceIcon(.back)
                    .fill(tokens.fg)
                    .frame(width: 7, height: 11)
                Text("Compressor")
                    .surfaceFont(13, .semibold)
            }
            .padding(.horizontal, 10)
        }
        .accessibilityLabel("Back to Compressor")
        SurfaceSeparator()
        SectionTitle("Presets")
        ForEach(content.presets) { preset in
            HStack(spacing: 8) {
                GlyphLine(.compress, size: 14)
                    .foregroundStyle(tokens.fg3)
                Text(preset.name)
                    .surfaceFont(13)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(preset.hint)
                    .surfaceFont(12)
                    .lineLimit(1)
                    .foregroundStyle(tokens.fg2)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .accessibilityElement(children: .combine)
        }
        Text("Finder’s Compress with Essentials uses the first preset.")
            .surfaceParagraph(11, lineHeight: 15)
            .foregroundStyle(tokens.fg2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 4, leading: 10, bottom: 6, trailing: 10))
    }
}

/// A footer row's words: 13 pt, 10 pt in.
private struct FooterLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .surfaceFont(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
    }
}

// MARK: - Ready to send

/// What ⌥-drops have collected: its name and × to clear it, then its size and Send.
private struct ReadyRow: View {
    let ready: PanelContent.Ready
    let send: () -> Void
    let clear: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                GlyphLine(.send, size: 14)
                    .foregroundStyle(tokens.fg2)
                SplitNameText(name: ready.name)
                    .surfaceFont(13, .medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(ready.name.full)
                CancelButton(help: "Clear", action: clear)
            }
            HStack(spacing: 8) {
                Text(ready.size)
                    .surfaceFont(11)
                    .lineLimit(1)
                    .foregroundStyle(tokens.fg2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SurfaceButton(title: "Send", height: 22, action: send)
            }
            .padding(.leading, 22)
        }
        .padding(EdgeInsets(top: 5, leading: 10, bottom: 7, trailing: 10))
    }
}

// MARK: - Activity

/// One job: whose it is, its name and a cancel button, a bar unless it's waiting, and what's
/// happening to it.
private struct ActivityRowView: View {
    let row: PanelContent.ActivityRow
    let cancel: () -> Void
    let retry: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                GlyphLine(row.mark, size: 14)
                    .foregroundStyle(tokens.fg2)
                SplitNameText(name: row.name)
                    .surfaceFont(13, .medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(row.name.full)
                CancelButton(action: cancel)
            }
            if let fraction = row.fraction {
                SurfaceBar(fraction: fraction, color: row.isMuted ? tokens.fg3 : tokens.accent)
                    .padding(.leading, 22)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 8) {
                Text(row.status)
                    .surfaceFont(11)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(row.isFailed ? tokens.red : tokens.fg2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if row.isFailed {
                    SurfaceLinkButton(title: "Try Again", action: retry)
                }
            }
            .padding(.leading, 22)
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 7, trailing: 10))
    }
}

// MARK: - Recent

/// Links and compressed files, newest first: at most 228 pt of them, then the list scrolls.
private struct RecentList: View {
    let recent: PanelContent.Recent
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens

    private static let maxHeight: CGFloat = 228

    var body: some View {
        if recent.rows.isEmpty {
            Text(recent.emptyText)
                .surfaceParagraph(12)
                .foregroundStyle(tokens.fg2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 3, leading: 10, bottom: 8, trailing: 10))
        } else if CGFloat(recent.rows.count) * RecentRowView.height > Self.maxHeight {
            ScrollView {
                rows
            }
            .frame(height: Self.maxHeight)
        } else {
            rows
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(recent.rows) { row in
                RecentRowView(row: row, copy: { actions.copyRecent(row.id) }, open: { actions.openRecent(row.id) })
            }
        }
    }
}

/// A link or compressed files: a click copies it again, and the button at its end opens the link
/// in the browser (↗) or shows the files in Finder (a magnifier).
private struct RecentRowView: View {
    static let height: CGFloat = 39

    let row: PanelContent.RecentRow
    let copy: () -> Void
    let open: () -> Void

    @Environment(\.surfaceTokens) private var tokens
    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .trailing) {
            Button(action: copy) {
                HStack(spacing: 8) {
                    GlyphLine(row.isLink ? .send : .compress, size: 14)
                        .foregroundStyle(tokens.fg3)
                    VStack(alignment: .leading, spacing: 1) {
                        SplitNameText(name: row.name)
                            .surfaceFont(13)
                            .help(row.name.full)
                        Text(row.meta)
                            .surfaceFont(11)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(metaColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The trailing button's place: it lies over the row, so it takes its own clicks.
                    Color.clear.frame(width: 24, height: 24)
                }
                .padding(EdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 6))
                .frame(height: Self.height)
                .background(isHovered ? tokens.hover : .clear, in: RoundedRectangle(cornerRadius: 7, style: .circular))
            }
            .buttonStyle(BareButtonStyle())
            .help(row.tooltip)
            .accessibilityHint(row.tooltip)
            IconButton(icon: row.isLink ? .openArrow : .magnifier, iconSize: row.isLink ? 11 : 12,
                       help: row.isLink ? "Open in browser" : "Show in Finder", action: open)
                .padding(.trailing, 6)
        }
        .onHover { isHovered = $0 }
    }

    private var metaColor: Color {
        switch row.style {
        case .normal: tokens.fg2
        case .soon: tokens.orange
        case .confirmed: tokens.accent
        }
    }
}

/// The 24 pt button at the end of a Recent row: `--fg3`, and under the pointer `--fg` on `--fill`.
private struct IconButton: View {
    let icon: SurfaceIcon.Kind
    let iconSize: CGFloat
    let help: String
    let action: () -> Void

    @Environment(\.surfaceTokens) private var tokens
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            SurfaceIcon(icon)
                .fill(isHovered ? tokens.fg : tokens.fg3)
                .frame(width: iconSize, height: iconSize)
                .frame(width: 24, height: 24)
                .background(isHovered ? tokens.fill : .clear, in: RoundedRectangle(cornerRadius: 6, style: .circular))
        }
        .buttonStyle(BareButtonStyle())
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Tools

/// One tool: its tile, its name, what it has to say, and its switch. Under it, only when there's
/// something: quickUschovna's sender address, or a note with something to do about it.
private struct ToolRowView: View {
    let row: PanelContent.ToolRow
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ToolTile(tool: row.tool, isOn: row.isOn)
                Text(row.tool.name)
                    .surfaceFont(13)
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(row.isOn ? tokens.fg : tokens.fg2)
                ToolStatus(row: row, showPresets: actions.showPresets)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                SwitchButton(label: row.tool.name, isOn: row.isOn, isDimmed: row.isBusy, help: switchHelp) {
                    actions.setTool(row.tool, on: !row.isOn)
                }
            }
            .frame(height: 26)
            if let sender = row.sender {
                SenderLine(sender: sender, actions: actions)
            }
            if let note = row.note {
                HStack(spacing: 6) {
                    Text(note.text)
                        .surfaceParagraph(11, lineHeight: 15)
                        .foregroundStyle(tokens.fg2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    SurfaceLinkButton(title: note.actionLabel) { actions.toolNoteAction(row.tool) }
                }
                .padding(EdgeInsets(top: 0, leading: 26, bottom: 4, trailing: 0))
            }
        }
        .padding(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 6))
    }

    /// The switch's tooltip, as the prototype's: what a click would do, or why it won't.
    private var switchHelp: String {
        if row.isBusy {
            return row.tool == .send ? "Busy: cancel its uploads or let them finish first"
                                     : "Busy: cancel it or let it finish first"
        }
        return "Turn \(row.tool.name) \(row.isOn ? "off" : "on")"
    }
}

/// A tool's 20 pt tile: its colour, top to bottom, with its mark in white and a hairline of light
/// along the top; `--fill` with a `--fg3` mark while the tool is off.
private struct ToolTile: View {
    let tool: Tool
    let isOn: Bool

    @Environment(\.surfaceTokens) private var tokens

    private static let shape = RoundedRectangle(cornerRadius: 6, style: .circular)

    var body: some View {
        GlyphLine(mark, size: 13)
            .foregroundStyle(isOn ? Color.white : tokens.fg3)
            .frame(width: 20, height: 20)
            .background {
                if isOn {
                    let colors = SurfaceTokens.tile(for: tool)
                    // `0 .5px 1px rgba(0,0,0,.2)` under it, `inset 0 .5px 0 rgba(255,255,255,.35)` in it.
                    SoftShadowed(shape: Self.shape, blur: 1, y: 0.5, opacity: 0.2) {
                        Self.shape.fill(LinearGradient(colors: [colors.top, colors.bottom], startPoint: .top, endPoint: .bottom))
                    }
                    .overlay { TopHighlight(shape: Self.shape) }
                } else {
                    Self.shape.fill(tokens.fill)
                }
            }
            .accessibilityHidden(true)
    }

    private var mark: Glyph {
        switch tool {
        case .send: .send
        case .compress: .compress
        case .windows: .windows
        }
    }
}

/// CSS's `inset 0 .5px 0` in white at 35 %: the half point just inside a shape's top edge.
private struct TopHighlight<S: Shape>: View {
    let shape: S

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            var sliver = shape.path(in: rect)
            sliver.addPath(shape.path(in: rect.offsetBy(dx: 0, dy: 0.5)))
            context.clip(to: shape.path(in: rect))
            context.fill(sliver, with: .color(.white.opacity(0.35)), style: FillStyle(eoFill: true))
        }
        .allowsHitTesting(false)
    }
}

/// What a tool says beside its name, right-aligned: words, or for Compressor while it's on, a
/// button that goes down to its presets.
private struct ToolStatus: View {
    let row: PanelContent.ToolRow
    let showPresets: () -> Void

    @Environment(\.surfaceTokens) private var tokens
    @State private var isHovered = false

    var body: some View {
        if row.status.isEmpty {
            Color.clear.frame(height: 1)
        } else if row.statusOpensPresets {
            Button(action: showPresets) {
                words
                    .padding(3)
                    .background(isHovered ? tokens.hover : .clear, in: RoundedRectangle(cornerRadius: 5, style: .circular))
            }
            .buttonStyle(BareButtonStyle())
            .onHover { isHovered = $0 }
            .help("Presets")
        } else {
            words
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
        }
    }

    private var words: some View {
        // "3 presets  ›" is written with two spaces, which the prototype's HTML shows as one.
        Text(row.status.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " "))
            .surfaceFont(12)
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(color)
    }

    private var color: Color {
        switch row.statusStyle {
        case .secondary: tokens.fg2
        case .tertiary: tokens.fg3
        case .warning: tokens.orange
        }
    }
}

/// quickUschovna's second line: "Sender", then the address as a button. A click turns it into a
/// field in place; Return or leaving it saves, and an address that doesn't look like one says so
/// under the field.
private struct SenderLine: View {
    let sender: PanelContent.ToolRow.Sender
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("Sender")
                    .surfaceFont(12)
                    .fixedSize()
                    .foregroundStyle(tokens.fg2)
                if sender.isEditing {
                    EmailField(text: Binding(get: { actions.emailDraft }, set: { actions.emailDraft = $0 }),
                               fontSize: 12, height: 22, cornerRadius: 5, horizontalPadding: 6,
                               onSubmit: actions.commitPanelEmail, onFocusLost: actions.endEditingEmail)
                } else {
                    Button(action: actions.startEditingEmail) {
                        Text(sender.email)
                            .surfaceFont(12)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(sender.isPlaceholder ? tokens.accent : tokens.fg)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(isHovered ? tokens.hover : .clear, in: RoundedRectangle(cornerRadius: 5, style: .circular))
                    }
                    .buttonStyle(BareButtonStyle())
                    .onHover { isHovered = $0 }
                    // The button's padding hangs into the gap, so the address starts where the gap ends.
                    .padding(.leading, -5)
                    .help("Change the sender email")
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 22)
            if let error = sender.error {
                Text(error)
                    .surfaceParagraph(11, lineHeight: 15)
                    .foregroundStyle(tokens.red)
            }
        }
        .padding(EdgeInsets(top: 0, leading: 26, bottom: 4, trailing: 0))
    }
}

// MARK: - Quit

/// Quitting while anything runs or waits asks first, in place of the Quit row.
private struct QuitConfirmation: View {
    let detail: String
    let cancel: () -> Void
    let quit: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Quit while working?")
                    .surfaceFont(13, .semibold)
                Text(detail)
                    .surfaceParagraph(12)
                    .foregroundStyle(tokens.fg2)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                SurfaceButton(title: "Cancel", isProminent: false, action: cancel)
                SurfaceButton(title: "Quit", action: quit)
            }
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
    }
}
