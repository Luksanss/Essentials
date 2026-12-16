import AppKit
import SwiftUI

// Placeholders, so everything else builds: the real drawing replaces this file.

/// One of the app's marks, drawn in the current foreground style on an 18 × 18 grid scaled to `size`.
struct GlyphView: View {
    let glyph: Glyph
    let size: CGFloat

    init(_ glyph: Glyph, size: CGFloat = 18) {
        self.glyph = glyph
        self.size = size
    }

    var body: some View {
        Color.clear.frame(width: size, height: size)
    }
}

/// The status item's 18 pt images: template images, except `.target`, which carries the accent.
enum MenuBarIconRenderer {
    static func image(for glyph: Glyph) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.isTemplate = true
        return image
    }
}
