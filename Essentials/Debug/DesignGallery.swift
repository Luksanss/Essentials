#if DEBUG
import AppKit
import SwiftUI

/// Every surface state and glyph, rendered to PNGs at 2× for comparing with the design
/// (`design/prototype/Essentials-v1.dc.html` and its spec sheet). Debug builds only.
///
/// `main.swift` calls `renderIfRequested()` before the app runs, and exits when it returns true.
/// Launch with `--render-gallery <directory>`: it writes `<state>-light.png` and
/// `<state>-dark.png` for each `GalleryState`, the glyph sheets, and an `index.html` that shows
/// them all, labelled. Add `--check-interactions` to click through the controls afterwards
/// (`GalleryInteractionCheck`). Each surface is drawn with its shadow room over the prototype's wallpaper,
/// at the spot where the prototype hangs its surfaces (x 972, y 30 on its 1280 × 800 desktop), so
/// a render lines up with a capture of the prototype. The window server's blur doesn't render
/// offscreen, so the material is drawn as its `--mat` colour over the wallpaper.
enum DesignGallery {
    /// Renders the gallery if the arguments ask for it, and says whether they did.
    static func renderIfRequested(arguments: [String] = CommandLine.arguments) -> Bool {
        guard let flag = arguments.firstIndex(of: "--render-gallery"), arguments.indices.contains(flag + 1) else {
            return false
        }
        let directory = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try render(to: directory)
            // With `--check-interactions` too, the controls are then clicked through, in windows
            // that are never on a screen (`GalleryInteractionCheck`).
            if arguments.contains("--check-interactions") {
                let result = GalleryInteractionCheck.run()
                try Data(result.report.utf8).write(to: directory.appending(path: "interactions.txt"))
                print(result.report, terminator: "")
            }
        } catch {
            FileHandle.standardError.write(Data("Gallery: \(error)\n".utf8))
        }
        return true
    }

    static func render(to directory: URL) throws {
        var sections: [(title: String, entries: [Entry])] = []
        var glyphFiles: [String] = []
        var glyphSize = CGSize.zero
        for scheme in [ColorScheme.light, .dark] {
            let file = "glyphs-\(scheme.name).png"
            glyphSize = try write(GlyphSheet(), scheme: scheme, to: directory.appending(path: file))
            glyphFiles.append(file)
        }
        sections.append(("Glyphs", [Entry(name: "glyphs",
                                          note: "Every mark at 48 and 18 pt, then the status item’s own images, each on a light and a dark menu bar.",
                                          files: glyphFiles, size: glyphSize)]))

        for group in GalleryState.groups {
            var entries: [Entry] = []
            for state in group.states {
                var files: [String] = []
                var size = CGSize.zero
                for scheme in [ColorScheme.light, .dark] {
                    let file = "\(state.name)-\(scheme.name).png"
                    let canvas = SurfaceCanvas(scheme: scheme) { state.view() }
                        .environment(\.showsBubbleHovered, state.isHovered)
                        .environment(\.showsRowHovered, state.hoveredRow)
                    size = try write(canvas, scheme: scheme, to: directory.appending(path: file))
                    files.append(file)
                }
                entries.append(Entry(name: state.name, note: state.note, files: files, size: size))
            }
            sections.append((group.title, entries))
        }
        try Data(index(sections).utf8).write(to: directory.appending(path: "index.html"))
    }

    /// One row of the index: a state's renders, light then dark.
    private struct Entry {
        let name: String
        let note: String
        let files: [String]
        /// In points: the PNGs are twice that.
        let size: CGSize
    }

    /// Renders a view at its fitting size into a 2× sRGB PNG, in a window that's never shown, so
    /// AppKit-backed controls such as text fields draw too. Returns the size in points.
    @discardableResult
    private static func write(_ view: some View, scheme: ColorScheme, to url: URL) throws -> CGSize {
        let host = NSHostingView(rootView: view
            .environment(\.colorScheme, scheme)
            .environment(\.surfaceBackdrop, .flat)
            .environment(\.playsSurfaceEntrance, false))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()

        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil,
                                            pixelsWide: Int((size.width * 2).rounded()), pixelsHigh: Int((size.height * 2).rounded()),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .retagging(with: .sRGB) else {
            throw GalleryError.bitmap(url.lastPathComponent)
        }
        bitmap.size = size
        // Without font smoothing, as text renders into a window's transparent layers, and as the
        // prototype's `-webkit-font-smoothing: antialiased` renders it.
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw GalleryError.bitmap(url.lastPathComponent)
        }
        context.cgContext.setAllowsFontSmoothing(false)
        context.cgContext.setShouldSmoothFonts(false)
        host.displayIgnoringOpacity(host.bounds, in: context)
        context.flushGraphics()
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw GalleryError.bitmap(url.lastPathComponent)
        }
        try png.write(to: url)
        window.contentView = nil
        return size
    }

    private enum GalleryError: Error {
        case bitmap(String)
    }

    // MARK: The index

    /// A page that shows every PNG at its size in points, labelled, light beside dark.
    private static func index(_ sections: [(title: String, entries: [Entry])]) -> String {
        var html = """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <title>Essentials: design gallery</title>
        <style>
        body{margin:0;padding:32px 40px 64px;background:#f5f5f7;color:#1d1d1f;font:13px/19px -apple-system,BlinkMacSystemFont,sans-serif}
        h1{margin:0 0 4px;font-size:24px}
        h2{margin:40px 0 12px;font-size:18px}
        p{margin:0 0 8px;color:#6e6e73;max-width:760px}
        .row{display:flex;gap:16px;align-items:flex-start;flex-wrap:wrap;margin:0 0 20px}
        figure{margin:0}
        figcaption{font-size:12px;color:#424245;margin:0 0 6px}
        figcaption b{color:#1d1d1f}
        img{display:block;border-radius:8px;box-shadow:0 0 0 .5px rgba(0,0,0,.15)}
        </style>
        </head>
        <body>
        <h1>Essentials: design gallery</h1>
        <p>Every surface state and glyph as the app draws it, at 2×, in light and dark. Rendered offscreen by <code>--render-gallery</code>, so the material is its flat colour over the prototype’s wallpaper. Compare with <code>design/prototype/Essentials-v1-spec.dc.html</code>.</p>

        """
        for section in sections {
            html += "<h2>\(escape(section.title))</h2>\n"
            for entry in section.entries {
                html += "<figure><figcaption><b>\(escape(entry.name))</b> · \(escape(entry.note))</figcaption><div class=\"row\">"
                for file in entry.files {
                    html += "<img src=\"\(escape(file))\" width=\"\(Int(entry.size.width.rounded()))\" alt=\"\(escape(file))\">"
                }
                html += "</div></figure>\n"
            }
        }
        html += "</body>\n</html>\n"
        return html
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

private extension ColorScheme {
    var name: String { self == .dark ? "dark" : "light" }
}

// MARK: - Backdrop

/// A surface over the prototype's desktop, cut to the surface and its shadow room. Under the
/// surface, the wallpaper is saturated 1.8 times, as the prototype's `backdrop-filter` does before
/// `--mat` goes over it; its blur makes no difference to a gradient this smooth.
private struct SurfaceCanvas<Surface: View>: View {
    let scheme: ColorScheme
    @ViewBuilder let surface: Surface

    private static var insets: (top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
        SurfaceMetrics.shadowInsets
    }

    /// Where the canvas's top-left corner is on the prototype's desktop: the surface's spot
    /// (x 972, y 30) less the shadow room.
    private static var origin: CGPoint {
        CGPoint(x: 972 - insets.leading, y: 30 - insets.top)
    }

    /// The prototype's menu bar is 24 pt tall.
    private static var menuBarHeight: CGFloat { 24 }

    var body: some View {
        surface
            .background(alignment: .topLeading) {
                GeometryReader { proxy in
                    let surface = CGRect(x: Self.insets.leading, y: Self.insets.top, width: SurfaceMetrics.width,
                                         height: proxy.size.height - Self.insets.top - Self.insets.bottom)
                    ZStack(alignment: .topLeading) {
                        wallpaper(saturation: 1)
                        wallpaper(saturation: 1.8)
                            .mask(alignment: .topLeading) {
                                RoundedRectangle(cornerRadius: SurfaceMetrics.cornerRadius, style: .circular)
                                    .frame(width: surface.width, height: surface.height)
                                    .offset(x: surface.minX, y: surface.minY)
                            }
                        // `--bar` over the wallpaper, saturated 1.6 times.
                        wallpaper(saturation: 1.6)
                            .overlay(scheme == .dark ? Color(0x000000, 0.3) : Color(0xFFFFFF, 0.4))
                            .mask(alignment: .topLeading) {
                                Rectangle().frame(height: max(Self.menuBarHeight - Self.origin.y, 0))
                            }
                    }
                }
            }
            .clipped()
    }

    private func wallpaper(saturation: Double) -> some View {
        Wallpaper(isDark: scheme == .dark, saturation: saturation)
            .frame(width: Wallpaper.size.width, height: Wallpaper.size.height)
            .offset(x: -Self.origin.x, y: -Self.origin.y)
    }
}

/// The prototype desktop's `--wall`: a 160° CSS gradient over 1280 × 800, optionally through CSS's
/// `saturate()`. The view is a little wider than the desktop, with the gradient carried on past
/// its edge: the prototype hangs its surfaces 8 pt from the desktop's right edge, which is less
/// than the shadow's room.
private struct Wallpaper: View {
    static let desktop = CGSize(width: 1280, height: 800)
    static let size = CGSize(width: desktop.width + 64, height: desktop.height)

    let isDark: Bool
    var saturation = 1.0

    var body: some View {
        let stops: [(UInt32, Double)] = isDark
            ? [(0x243A3D, 0), (0x1B2538, 0.55), (0x1E1B3A, 1)]
            : [(0xC4DBDC, 0), (0xA6BCD6, 0.52), (0x9D9FD0, 1)]
        let (start, end) = Self.endpoints(degrees: 160)
        LinearGradient(stops: stops.map { Gradient.Stop(color: Self.saturate($0.0, by: saturation), location: $0.1) },
                       startPoint: start, endPoint: end)
    }

    /// CSS's gradient line: through the desktop's centre at the angle (0° up, clockwise), long
    /// enough that the desktop's corners get the end colours. In unit points of this wider view.
    private static func endpoints(degrees: Double) -> (UnitPoint, UnitPoint) {
        let angle = degrees * .pi / 180
        let direction = CGPoint(x: sin(angle), y: -cos(angle))
        let length = abs(desktop.width * direction.x) + abs(desktop.height * direction.y)
        let centre = CGPoint(x: desktop.width / 2, y: desktop.height / 2)
        func unit(_ sign: CGFloat) -> UnitPoint {
            UnitPoint(x: (centre.x + sign * direction.x * length / 2) / size.width,
                      y: (centre.y + sign * direction.y * length / 2) / size.height)
        }
        return (unit(-1), unit(1))
    }

    /// The Filter Effects `saturate()` matrix, in sRGB as Chrome applies it. It's linear, so
    /// saturating the stops saturates the whole gradient.
    private static func saturate(_ hex: UInt32, by s: Double) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
        return Color(.sRGB,
                     red: clamp((0.213 + 0.787 * s) * r + (0.715 - 0.715 * s) * g + (0.072 - 0.072 * s) * b),
                     green: clamp((0.213 - 0.213 * s) * r + (0.715 + 0.285 * s) * g + (0.072 - 0.072 * s) * b),
                     blue: clamp((0.213 - 0.213 * s) * r + (0.715 - 0.715 * s) * g + (0.072 + 0.928 * s) * b))
    }
}

// MARK: - Glyphs

/// As the spec sheet's cards (§ The menu-bar icon): each mark at 48 pt, then at 18 pt on a light
/// and a dark menu bar, drawn by `GlyphView`; and under those, the status item's own images from
/// `MenuBarIconRenderer`, tinted as macOS tints a template.
private struct GlyphSheet: View {
    @Environment(\.colorScheme) private var scheme

    private static let glyphs: [(name: String, glyph: Glyph)] = [
        ("idle", .idle), ("target", .target), ("preparing · up", .preparing(.up)),
        ("progress 35 % · up", .progress(0.35, .up)), ("preparing · squeeze", .preparing(.squeeze)),
        ("progress 60 % · squeeze", .progress(0.6, .squeeze)), ("paused 60 %", .paused(0.6)),
        ("done", .done), ("error", .error), ("open", .open), ("send", .send), ("sendOpen", .sendOpen),
        ("compress", .compress), ("custom", .custom), ("convert", .convert), ("windows", .windows),
    ]

    var body: some View {
        let isDark = scheme == .dark
        HStack(alignment: .top, spacing: 8) {
            ForEach(Self.glyphs, id: \.name) { entry in
                VStack(spacing: 6) {
                    GlyphView(entry.glyph, size: 48)
                        .foregroundStyle(isDark ? Color(0xF5F5F7) : Color(0x1D1D1F))
                        .frame(width: 88, height: 76)
                        .background(isDark ? Color(0x2C2C2E) : Color(0xF4F4F6), in: RoundedRectangle(cornerRadius: 8))
                    bars { tint in
                        GlyphView(entry.glyph, size: 18).foregroundStyle(tint)
                    }
                    bars { tint in
                        StatusItemImage(glyph: entry.glyph).foregroundStyle(tint)
                    }
                    Text(entry.name)
                        .font(.system(size: 10))
                        .foregroundStyle(isDark ? Color(0xF5F5F7) : Color(0x1D1D1F))
                        .multilineTextAlignment(.center)
                        .frame(width: 88, height: 26, alignment: .top)
                }
            }
        }
        .padding(12)
        .background(isDark ? Color(0x1C1C1E) : Color.white)
    }

    /// A light and a dark stretch of menu bar, 24 pt tall, as on the spec sheet's cards.
    private func bars(@ViewBuilder _ mark: (Color) -> some View) -> some View {
        HStack(spacing: 0) {
            mark(.black)
                .frame(width: 44, height: 24)
                .background(Color(0xDDE3E9))
            mark(.white)
                .frame(width: 44, height: 24)
                .background(Color(0x22282F))
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// `MenuBarIconRenderer`'s image, tinted like a template when it is one.
private struct StatusItemImage: View {
    let glyph: Glyph

    var body: some View {
        let image = MenuBarIconRenderer.image(for: glyph)
        Image(nsImage: image)
            .renderingMode(image.isTemplate ? .template : .original)
            .resizable()
            .frame(width: image.size.width, height: image.size.height)
    }
}
#endif
