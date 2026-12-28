import Foundation

// What the drop zone shows: the prototype's `renderVals`, § drag & zone, with every string as the
// spec sheet's § Every string has it.

extension AppModel {
    /// The drop zone's content, or nil while it's closed.
    var zoneContent: ZoneContent? {
        guard let drag, isDropZoneOpen else { return nil }
        return ZonePresentation.content(drag: drag, targets: targets(for: drag), over: targetUnderDrag,
                                        collected: collected)
    }

    /// The zone as it would be for these items, for a drop that arrives after its drag was
    /// written off (`SurfacePresenter.dropOnZone`). Nil when the zone would offer nothing.
    func zoneContent(for items: [URL], adding: Bool) -> ZoneContent? {
        let drag = DragState(items: items, isAdding: adding)
        let offered = targets(for: drag)
        guard !offered.isEmpty else { return nil }
        return ZonePresentation.content(drag: drag, targets: offered, over: nil, collected: collected)
    }
}

/// The drop zone's shape and words, from the spec sheet's § The drop zone and § Every string.
enum ZonePresentation {
    /// The zone for a drag: its shape from what's offered, and its voice, which always names what
    /// a drop would make (spec sheet § The drop zone). `targets` is `AppModel.targets(for:)`, and
    /// `over` the target under the pointer.
    ///
    /// *Differs from the prototype* in three small ways, each as quickUschovna is built:
    /// - A size shows whenever it's known. The prototype's files all have one; here a drag with a
    ///   folder has none before the drop (`docs/architecture.md` § The drop zone), and the
    ///   presets' "about 18.8 MB" appears a moment into the drag, once it's been worked out.
    /// - "Over the 30 GB limit" counts what's collected too, since the drop would send both, and
    ///   says the total. The prototype counts the drag alone.
    /// - The orange line only ever speaks about sending. In the prototype a drag over 30 GB also
    ///   turns Custom…'s line and the Compressor-alone header orange, where nothing is sent.
    static func content(drag: DragState, targets: [DropTarget], over: DropTarget?,
                        collected: [CollectedItem]) -> ZoneContent {
        let isAdding = targets == [.add]
        let canSend = targets.contains(.send) || isAdding
        let presets = AppModel.shelfPresets.filter { targets.contains(.compress(presetID: $0.id)) }

        // What a drop on the send area would send: the collection, then what isn't in it yet.
        let collectedPaths = Set(collected.map { AppModel.identity(of: $0.url) })
        let fresh = drag.items.indices.filter { !collectedPaths.contains(AppModel.identity(of: drag.items[$0])) }
        let sendLabel = Format.packageLabel(for: collected.map(\.url) + fresh.map { drag.items[$0] })
        let sendBytes = drag.sizes.map { sizes in
            collected.reduce(0) { $0 + $1.bytes } + fresh.reduce(0) { $0 + (sizes.indices.contains($1) ? sizes[$1] : 0) }
        }
        let dragLabel = Format.packageLabel(for: drag.items)
        let isTooBig = canSend && !isAdding && (sendBytes ?? 0) > Limits.freePackageBytes

        /// "report.mov" and " · 2.4 GB", or the label alone while the size isn't known: a drag
        /// with a folder never shows one before the drop.
        func named(_ label: String, _ bytes: Int64?) -> (head: String, rest: String) {
            (label, bytes.map { " · " + Format.size($0) } ?? "")
        }

        let voice: (head: String, rest: String)
        let title: String
        let glyph: Glyph
        var isWarning = false
        if isAdding {
            // ⌥ held: the drop joins "Ready to send".
            title = over == nil ? "Drop here to add" : "Release to add"
            voice = named(sendLabel, sendBytes)
            glyph = over == nil ? .send : .sendOpen
        } else {
            switch over {
            case .custom?:
                title = "Release to choose settings"
                voice = named(dragLabel, drag.bytes)
                glyph = .custom
            case .compress(let presetID)?:
                title = "Release to compress for \(CompressPreset.name(for: presetID))"
                voice = (outputLabel(for: drag.items, preset: CompressPreset.shipped(presetID)),
                         drag.estimates[presetID].map { " · about " + Format.size($0) } ?? "")
                glyph = .compress
            case .compressThenSend(let presetID)?:
                title = "Release to compress, then send"
                let about = drag.estimates[presetID].map { " · about " + Format.size($0) } ?? ""
                voice = ("", "\(CompressPreset.name(for: presetID)) size\(about) · one link")
                glyph = .compress
            case .send?, .add?, nil:
                if canSend {
                    title = over == nil ? "Drop here to send" : "Release to send"
                    glyph = over == nil ? .send : .sendOpen
                    if isTooBig, let sendBytes {
                        voice = ("", "\(Format.size(sendBytes)), over the \(Format.size(Limits.freePackageBytes)) limit")
                        isWarning = true
                    } else {
                        voice = named(sendLabel, sendBytes)
                    }
                } else {
                    // quickUschovna is off or paused: the header line over the tiles.
                    title = "Drop on a preset to compress"
                    voice = named(dragLabel, drag.bytes)
                    glyph = .compress
                }
            }
        }

        let name = Format.splitName(voice.head, limit: 26)
        let shape: ZoneContent.Shape = isAdding || presets.isEmpty ? .sendOnly : canSend ? .shelf : .compressOnly
        return ZoneContent(
            shape: shape, glyph: glyph, title: title,
            detail: SplitName(head: name.head, tail: name.tail + voice.rest),
            isSpeaking: over != nil, isWarning: isWarning,
            mainTarget: isAdding ? .add : canSend ? .send : nil,
            tiles: shape == .sendOnly ? [] : presets.map {
                ZoneContent.Tile(presetID: $0.id, name: $0.name, hint: drag.isAllImages ? $0.photoHint : $0.videoHint)
            },
            over: over)
    }

    /// What a preset would make of the drag: "report (Discord).mp4", or "6 files in a new folder".
    private static func outputLabel(for items: [URL], preset: CompressPreset?) -> String {
        guard items.count == 1, let item = items.first, let preset else { return "\(items.count) files in a new folder" }
        return OutputNaming.fileName(for: item, label: preset.name, kind: MediaKind.of(item) ?? .video,
                                     settings: preset.settings)
    }
}
