import Foundation

// What Custom compression shows around its controls: the prototype's `renderVals`, § custom (spec
// sheet § Custom compression). The controls themselves read and write
// `SurfaceActions.customSettings`.

extension AppModel {
    /// Custom compression's content, or nil while it's closed. The estimate follows the settings
    /// as they change: it's the compressor's own arithmetic over what's known about each file.
    var customContent: CustomContent? {
        guard let draft = custom else { return nil }
        let settings = customSettings
        let estimate = draft.infos.reduce(Int64(0)) { $0 + compressService.estimatedBytes(for: $1, settings: settings.compress) }
        let keeping: CustomContent.Keeping = isNamingPreset ? .naming(error: presetNameError)
            : keptPresetName.map { .kept(name: $0) } ?? (hasRoomForPreset ? .offered : .full)
        return CustomPresentation.content(items: draft.items, kinds: draft.infos.map(\.kind), bytes: draft.bytes,
                                          estimatedBytes: estimate, thenSend: settings.thenSend, canSend: sendOn, keeping: keeping)
    }
}

/// Custom compression's words, from the spec sheet's § Custom compression and § Every string.
enum CustomPresentation {
    /// What surrounds the controls: the header, the estimate with its saving and bar, where the
    /// result goes, and what the button says. `bytes` is the originals' size and `estimatedBytes`
    /// what the results would come to.
    static func content(items: [URL], kinds: [MediaKind], bytes: Int64, estimatedBytes: Int64, thenSend: Bool,
                        canSend: Bool, keeping: CustomContent.Keeping = .offered) -> CustomContent {
        let ratio = bytes > 0 ? Double(estimatedBytes) / Double(bytes) : 1
        return CustomContent(
            name: Format.splitName(Format.packageLabel(for: items), limit: 26),
            size: " · \(Format.size(bytes))",
            showsVideo: kinds.contains(.video),
            showsPhotos: kinds.contains(.image),
            estimate: "About \(Format.size(estimatedBytes))",
            from: " · from \(Format.size(bytes))",
            saving: Format.saving(ratio: ratio),
            fraction: min(1, max(0.02, ratio)),
            destination: items.count > 1
                ? "\(items.count) files, into a new folder"
                : "Next to the original, with “(Custom)” in its name",
            canSend: canSend,
            actionLabel: thenSend && canSend ? "Compress & Send" : "Compress",
            keeping: keeping)
    }
}
