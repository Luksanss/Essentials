import SwiftUI

extension EnvironmentValues {
    /// Draws a bubble as if the pointer were over it. For the Debug gallery, which has no pointer.
    @Entry var showsBubbleHovered = false
}

/// The bubble under the icon (spec sheet § Bubbles), including its chrome and shadow room: a
/// 28 pt disc (for files, a picture of the first) and up to four lines. A click anywhere on it goes to
/// `actions.bubbleClicked()`, except on its buttons and in the email field, and the pointer
/// coming and going is reported, because a "copied" bubble stays while it's hovered.
struct BubbleView: View {
    let content: BubbleContent
    let actions: any SurfaceActions

    @Environment(\.showsBubbleHovered) private var showsHovered
    @State private var isHovered = false

    init(content: BubbleContent, actions: any SurfaceActions) {
        self.content = content
        self.actions = actions
    }

    var body: some View {
        lines
            .frame(maxWidth: .infinity, alignment: .leading)
            .surfaceBody(padding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
            .onHover { hovered in
                isHovered = hovered
                actions.setBubbleHovered(hovered)
            }
            .onTapGesture {
                // A bubble with files takes its own clicks: a press there may become a drag.
                if case .fileCopied = content { return }
                actions.bubbleClicked()
            }
            .surfaceWindow(entrance: .slideIn)
    }

    @ViewBuilder private var lines: some View {
        let hovered = isHovered || showsHovered
        switch content {
        case .linkCopied(let name, let size, let expires):
            CopiedBubble(title: "Link copied", name: name, size: size,
                         line: expires.hasPrefix("Expires") ? expires : "Expires \(expires)",
                         hoverIcon: .openArrow, hoverHelp: "Open in browser", isHovered: hovered,
                         open: actions.bubbleClicked)
        case .fileCopied(let title, let name, let size, let line, let place, let files):
            FilesBubble(title: title, name: name, size: size, line: line, place: place, files: files,
                        isHovered: hovered, actions: actions)
        case .email(let hint, let isError):
            EmailBubble(hint: hint, isError: isError, actions: actions)
        case .tooBig(let title):
            NoticeBubble(color: SurfaceTokens.warningBadge, title: title,
                         line: "Free packages are limited to 30 GB.")
        case .notAnswering(let name):
            NotAnsweringBubble(name: name, retry: actions.retry)
        case .failed(let title, let line):
            NoticeBubble(color: SurfaceTokens.errorBadge, title: title, line: line)
        case .wontFit(let title, let line, let sendLabel):
            NoticeBubble(color: SurfaceTokens.errorBadge, title: title, line: line) {
                HStack(spacing: 8) {
                    SurfaceButton(title: sendLabel, action: actions.sendInstead)
                    SurfaceButton(title: "Not Now", isProminent: false, action: actions.dontSendInstead)
                }
                .padding(.top, 8)
            }
        case .readyToSend(let name, let size):
            ReadyBubble(name: name, size: size, send: actions.sendCollected, clear: actions.clearCollected)
        case .oldApps(let title, let body, let note, let quitLabel):
            OldAppsBubble(title: title, text: body, note: note, quitLabel: quitLabel,
                          quit: actions.quitOldApps, keep: actions.keepOldApps)
        }
    }
}

/// " · 2.4 GB" after a name. The size comes formatted; the dot between is the bubble's.
private func sizeSuffix(_ size: String) -> String {
    size.isEmpty || size.hasPrefix(" ·") ? size : " · \(size)"
}

/// A disc, then the bubble's lines beside it, top-aligned, 11 pt apart.
private struct BubbleLayout<Disc: View, Lines: View>: View {
    var spacing: CGFloat = 2
    @ViewBuilder let disc: Disc
    @ViewBuilder let lines: Lines

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            disc
            VStack(alignment: .leading, spacing: spacing) {
                lines
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The "!" discs: orange for too big, red for an error.
private struct AlertDisc: View {
    let color: Color

    var body: some View {
        SurfaceDisc(color: color) {
            SurfaceIcon(.exclamation).fill(.white).frame(width: 14, height: 14)
        }
    }
}

/// The neutral disc: one of the app's marks, 16 pt, on `--fill`.
private struct MarkDisc: View {
    let glyph: Glyph

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        SurfaceDisc(color: tokens.fill) {
            GlyphLine(glyph, size: 16).foregroundStyle(tokens.fg)
        }
    }
}

/// "File copied": a picture of what was made in the disc's place, its name and size, and how much
/// smaller it is. A click shows it in Finder, which the magnifier on the picture says under the
/// pointer, and it can be dragged from here to wherever it's going. Differs from the design, whose
/// bubble has the check.
private struct FilesBubble: View {
    let title: String
    let name: SplitName
    let size: String
    let line: String
    let place: String
    let files: [URL]
    let isHovered: Bool
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            FileThumbnail(files: files, showsMagnifier: isHovered)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .surfaceFont(13, .semibold)
                    .foregroundStyle(tokens.fg)
                SplitNameText(name: name, suffix: sizeSuffix(size))
                    .surfaceFont(12)
                Text(line)
                    .surfaceFont(12)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(tokens.fg2)
        .overlay {
            // Over the whole bubble, its padding too.
            FileDragSource(files: files, help: "\(place). Drag to use it somewhere else.", click: actions.bubbleClicked, dragging: actions.setDraggingOut)
                .padding(EdgeInsets(top: -12, leading: -14, bottom: -12, trailing: -14))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text("Show in Finder"), actions.bubbleClicked)
    }
}

/// "Link copied": what was sent, and until when. A click opens the link, so ↗ shows while the
/// pointer is over the bubble.
private struct CopiedBubble: View {
    let title: String
    let name: SplitName
    let size: String
    let line: String
    let hoverIcon: SurfaceIcon.Kind
    let hoverHelp: String
    let isHovered: Bool
    let open: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            BubbleLayout {
                SurfaceDisc(color: tokens.accent) {
                    SurfaceIcon(.check).fill(.white).frame(width: 14, height: 14)
                }
            } lines: {
                Text(title)
                    .surfaceFont(13, .semibold)
                    .foregroundStyle(tokens.fg)
                SplitNameText(name: name, suffix: sizeSuffix(size))
                    .surfaceFont(12)
                Text(line)
                    .surfaceFont(12)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if isHovered {
                SurfaceIcon(hoverIcon)
                    .fill(tokens.fg2)
                    .frame(width: 12, height: 12)
                    .padding(.top, 2)
                    .help(hoverHelp)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(tokens.fg2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: Text(hoverHelp), open)
    }
}

/// The first send without an address: the sender's email, in a field that has focus. Return sends.
private struct EmailBubble: View {
    let hint: String
    let isError: Bool
    let actions: any SurfaceActions

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        BubbleLayout(spacing: 7) {
            MarkDisc(glyph: .send)
        } lines: {
            Text("Your email (the sender)")
                .surfaceFont(13, .semibold)
                .foregroundStyle(tokens.fg)
            SurfaceField(label: "Sender email", text: Binding(get: { actions.emailDraft }, set: { actions.emailDraft = $0 }),
                       placeholder: "name@example.com",
                       fontSize: 13, height: 26, cornerRadius: 7, horizontalPadding: 8,
                       onSubmit: actions.submitBubbleEmail)
            Text(hint)
                .surfaceParagraph(11, lineHeight: 15)
                .foregroundStyle(isError ? tokens.red : tokens.fg2)
        }
    }
}

/// A disc, a title and a line, and under them whatever there is to do about it: too big (orange),
/// or a compression that failed (red).
private struct NoticeBubble<Buttons: View>: View {
    let color: Color
    let title: String
    let line: String
    @ViewBuilder var buttons: Buttons

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        BubbleLayout {
            AlertDisc(color: color)
        } lines: {
            Text(title)
                .surfaceFont(13, .semibold)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(tokens.fg)
            Text(line)
                .surfaceParagraph(12)
                .foregroundStyle(tokens.fg2)
            buttons
        }
        .accessibilityElement(children: Buttons.self == EmptyView.self ? .combine : .contain)
    }
}

extension NoticeBubble where Buttons == EmptyView {
    init(color: Color, title: String, line: String) {
        self.init(color: color, title: title, line: line) {}
    }
}

/// Úschovna failed: the package waits for Try Again.
private struct NotAnsweringBubble: View {
    let name: SplitName
    let retry: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        BubbleLayout {
            AlertDisc(color: SurfaceTokens.errorBadge)
        } lines: {
            Text("Úschovna isn’t answering")
                .surfaceFont(13, .semibold)
                .foregroundStyle(tokens.fg)
            SplitNameText(name: name, suffix: " is waiting to be sent.")
                .surfaceFont(12)
                .foregroundStyle(tokens.fg2)
            SurfaceButton(title: "Try Again", action: retry)
                .padding(.top, 8)
        }
    }
}

/// What ⌥-drops have collected, waiting for Send (or a drop without ⌥) or Clear.
private struct ReadyBubble: View {
    let name: SplitName
    let size: String
    let send: () -> Void
    let clear: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        BubbleLayout {
            MarkDisc(glyph: .send)
        } lines: {
            Text("Ready to send")
                .surfaceFont(13, .semibold)
                .foregroundStyle(tokens.fg)
            SplitNameText(name: name, suffix: sizeSuffix(size))
                .surfaceFont(12)
                .foregroundStyle(tokens.fg2)
            Text("Hold ⌥ as you drop to add more.")
                .surfaceFont(11)
                .foregroundStyle(tokens.fg2)
            HStack(spacing: 8) {
                SurfaceButton(title: "Send", action: send)
                SurfaceButton(title: "Clear", isProminent: false, action: clear)
            }
            .padding(.top, 8)
        }
    }
}

/// First launch, with quickUschovna or BetterTab still running: what's the matter, in a title, a
/// sentence and a note that wrap, and the two answers.
private struct OldAppsBubble: View {
    let title: String
    let text: String
    let note: String
    let quitLabel: String
    let quit: () -> Void
    let keep: () -> Void

    @Environment(\.surfaceTokens) private var tokens

    var body: some View {
        BubbleLayout(spacing: 4) {
            MarkDisc(glyph: .idle)
        } lines: {
            Text(title)
                .surfaceParagraph(13, .semibold, lineHeight: 17)
                .foregroundStyle(tokens.fg)
            Text(text)
                .surfaceParagraph(12, lineHeight: 16)
                .foregroundStyle(tokens.fg2)
            Text(note)
                .surfaceParagraph(11, lineHeight: 15)
                .foregroundStyle(tokens.fg2)
            HStack(spacing: 8) {
                SurfaceButton(title: quitLabel, action: quit)
                SurfaceButton(title: "Not Now", isProminent: false, action: keep)
            }
            .padding(.top, 6)
        }
    }
}
