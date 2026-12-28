import AppKit
import QuickLookUI

/// Quick Look for the files of a Recent row: the system's own preview, in its own window.
final class FilePreview: NSObject, FilePreviewing, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = FilePreview()

    private var files: [URL] = []

    /// There's something to show, so the panel's window should answer for Quick Look.
    var isWanted: Bool { !files.isEmpty }

    var isOpen: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func open(_ urls: [URL]) {
        files = urls
        guard let panel = QLPreviewPanel.shared() else { return }
        // Essentials is rarely the active app, and the panel it's opened from is above every
        // other window.
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.updateController()
        // Nobody asked for it: the panel's window isn't key (a scripted run, or a click in Quick
        // Look has just taken the keyboard).
        if panel.dataSource == nil { fill(panel) }
        if panel.isVisible {
            panel.reloadData()
            panel.currentPreviewItemIndex = 0
        } else {
            // Without the keyboard, which stays with the panel: Space there closes this again.
            panel.orderFrontRegardless()
        }
    }

    func close() {
        files = []
        guard isOpen else { return }
        QLPreviewPanel.shared().orderOut(nil)
    }

    /// Whether a point on the screen is on the preview. What it shows may be another process's
    /// view, so a click there can look like a click in another app.
    func covers(_ point: NSPoint) -> Bool {
        isOpen && QLPreviewPanel.shared().frame.contains(point)
    }

    func fill(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    func leave(_ panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { files.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        files.indices.contains(index) ? files[index] as NSURL : nil
    }
}
