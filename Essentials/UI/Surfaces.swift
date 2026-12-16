import SwiftUI

// Placeholders, so everything else builds: the real views replace this file. Each surface's view
// takes its content and, where it has controls, the actions; it draws its own chrome and shadow,
// with `SurfaceMetrics.shadowInsets` of clear room around the 300 pt surface.

struct DropZoneView: View {
    let content: ZoneContent

    var body: some View {
        Text(content.title).frame(width: SurfaceMetrics.width, height: ZoneLayout.height(of: content.shape))
    }
}

struct BubbleView: View {
    let content: BubbleContent
    let actions: any SurfaceActions

    var body: some View {
        Text("Bubble").frame(width: SurfaceMetrics.width, height: 64)
    }
}

struct PanelView: View {
    let content: PanelContent
    let actions: any SurfaceActions

    var body: some View {
        Text("Panel").frame(width: SurfaceMetrics.width, height: 300)
    }
}

struct CustomCompressionView: View {
    let content: CustomContent
    let actions: any SurfaceActions

    var body: some View {
        Text("Custom compression").frame(width: SurfaceMetrics.width, height: 400)
    }
}
