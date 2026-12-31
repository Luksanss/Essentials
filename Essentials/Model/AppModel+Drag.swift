import Foundation

// The file drag and what the zone offers it: the prototype's `targets`, and quickUschovna's drag
// following, extended for a zone with several targets.

extension AppModel {
    // MARK: What the zone offers

    /// The targets a drag is offered, in the zone's order: the prototype's `targets`. With ⌥ held
    /// and quickUschovna taking drops, only adding. Otherwise sending while quickUschovna takes
    /// drops, and, when the Compressor is on and every item is a video or an image, a tile per
    /// preset (with its "then send" strip while quickUschovna takes drops), Custom…, and the
    /// formats the items don't have yet.
    /// Empty when there's nothing to offer: no zone opens and the icon takes no drop.
    func targets(for drag: DragState) -> [DropTarget] {
        guard !drag.items.isEmpty else { return [] }
        if drag.isAdding, sendOn { return [.add] }
        var targets: [DropTarget] = []
        if sendOn { targets.append(.send) }
        if compressOn, drag.isAllMedia {
            for preset in presets {
                targets.append(.compress(presetID: preset.id))
                if sendOn { targets.append(.compressThenSend(presetID: preset.id)) }
            }
            targets.append(.custom)
            targets += drag.conversions.map(DropTarget.convert)
        }
        return targets
    }

    /// The same for items that arrive without a drag having been followed: a drop on the icon.
    func targets(for items: [URL], adding: Bool) -> [DropTarget] {
        targets(for: DragState(items: items, isAdding: adding))
    }

    /// Whether the icon takes a drag of these items: only when the zone would offer something, and
    /// never one of the app's own.
    func acceptsDrop(of items: [URL], adding: Bool) -> Bool {
        !isDraggingOut && !targets(for: items, adding: adding).isEmpty
    }

    /// The drop zone opens once a file drag comes near the menu-bar icon (`DragMonitor`) or onto
    /// it, if there's anything to offer, and stays until the drag ends. The prototype opens it for
    /// every file drag, which on a real desktop got in the way of ordinary drags in Finder
    /// (`../quickUschovna/docs/spec.md` § Ways in).
    var isDropZoneOpen: Bool {
        guard let drag, drag.isZoneOpen else { return false }
        return !targets(for: drag).isEmpty
    }

    /// The target the drag counts as being over: the zone's own, or over the icon the first one.
    /// Nil when the pointer's target has just left the zone, as when ⌥ goes down over a tile.
    var targetUnderDrag: DropTarget? {
        guard let drag else { return nil }
        let offered = targets(for: drag)
        if isDragOverIcon { return offered.first }
        guard let over = drag.over, offered.contains(over) else { return nil }
        return over
    }

    // MARK: Following the drag

    /// A file drag has started somewhere on screen. Nothing is opened or listed before the drop:
    /// the files aren't the app's to read yet, and in Desktop, Documents or Downloads reading one
    /// would raise macOS's permission prompt in the middle of the drag. Sizes come from the
    /// files' metadata (a folder has none to show), and the presets' estimates from
    /// `CompressService.quickInfo`, both off the main actor.
    ///
    /// Not for a drag out of the app's own bubble or panel: it's on its way somewhere else, and a
    /// zone would only be in its way.
    func beginDrag(_ items: [URL], adding: Bool) {
        guard !isDraggingOut else { return }
        // The click that starts a drag has closed these already; a drag played by the Debug tools
        // closes them here, as the prototype does when a drag starts.
        if isPanelOpen { closePanel() }
        custom = nil
        dragMeasuring?.cancel()
        dragEstimating?.cancel()
        let state = DragState(items: items, isAdding: adding)
        drag = state
        if !state.hasFolder {
            dragMeasuring = Task {
                let sizes = await FileMeasure.fileSizes(of: items)
                guard !Task.isCancelled, self.drag?.items == items else { return }
                self.drag?.sizes = sizes
            }
        }
        if compressOn, state.isAllMedia {
            let service = CompressServiceBox(compressService)
            let settings = Dictionary(uniqueKeysWithValues: presets.map { ($0.id, $0.settings) })
            dragEstimating = Task {
                let estimates = await Self.estimates(for: items, settings: settings, service: service)
                guard !Task.isCancelled, self.drag?.items == items else { return }
                self.drag?.estimates = estimates
            }
        }
    }

    /// The drag has come near the icon (`DragMonitor`): the zone opens, if it has anything to offer.
    func openDropZone() {
        drag?.isZoneOpen = true
    }

    /// The drag moved over one of the zone's targets, or off the zone (nil). Each new target is a
    /// tick of the trackpad, so where the drop would go can be felt as well as seen.
    func dragOver(_ target: DropTarget?) {
        guard let drag, drag.over != target else { return }
        self.drag?.over = target
        if target != nil { environment.tick() }
    }

    /// A file drag came over the menu-bar icon (true) or left it (false). Reaching the icon opens
    /// the drop zone for the rest of the drag, if coming near it hasn't already.
    func dragOverIcon(_ over: Bool) {
        isDragOverIcon = over
        if over { drag?.isZoneOpen = true }
    }

    /// ⌥ went down (true) or up (false) during a file drag. The zone changes shape with it, so
    /// the target under the pointer is found again on the drag's next move.
    func dragAdding(_ adding: Bool) {
        guard let drag, drag.isAdding != adding else { return }
        self.drag?.isAdding = adding
        self.drag?.over = nil
    }

    /// The drag ended, with a drop or without one.
    func endDrag() {
        dragMeasuring?.cancel()
        dragEstimating?.cancel()
        drag = nil
        isDragOverIcon = false
    }
}
