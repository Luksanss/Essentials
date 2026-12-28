import Foundation
import os

// The presets: kept from Custom… under a name of their own, and put in order or deleted in the
// panel. Not in the design, whose presets are the three Essentials ships with.

extension AppModel {
    // MARK: Keep as Preset

    /// Whether another preset can be kept: there's room for as many as the zone can show.
    var hasRoomForPreset: Bool { presets.count < PresetRules.most }

    /// "Keep as Preset": the name is typed where Compress was.
    func startNamingPreset() {
        guard custom != nil, hasRoomForPreset else { return }
        presetNameDraft = ""
        presetNameError = nil
        isNamingPreset = true
    }

    /// Keep, or Return in the field: Custom…'s settings become a preset at the end of the list.
    /// Custom… stays open, for the files that were dropped on it.
    func keepPreset() {
        guard isNamingPreset, hasRoomForPreset else { return }
        if let problem = PresetRules.problem(with: presetNameDraft, among: presets) {
            presetNameError = problem
            return
        }
        let kept = KeptPreset(name: PresetRules.tidy(presetNameDraft), settings: customSettings.compress)
        presets.append(kept.preset)
        stopNamingPreset()
        keptPresetName = kept.name
        logger.info("Kept a preset; there are \(self.presets.count, privacy: .public) now")
    }

    /// Cancel, Esc, or Custom… closing: the field goes and nothing is kept.
    func stopNamingPreset() {
        isNamingPreset = false
        presetNameDraft = ""
        presetNameError = nil
    }

    // MARK: The panel's list

    /// Moves a preset one place up (-1) or down (1).
    func movePreset(_ id: String, by offset: Int) {
        guard let index = presets.firstIndex(where: { $0.id == id }), presets.indices.contains(index + offset) else { return }
        deletingPresetID = nil
        presets.swapAt(index, index + offset)
    }

    /// The × on a row of the user's own preset: the row asks first.
    func askToDeletePreset(_ id: String) {
        guard preset(id)?.isKept == true else { return }
        deletingPresetID = id
    }

    func keepAskedPreset() {
        deletingPresetID = nil
    }

    /// Delete: the preset leaves the list and the zone. A compression already dropped on it goes
    /// on, and what it made keeps its name in Recent.
    func deletePreset(_ id: String) {
        guard preset(id)?.isKept == true else { return }
        deletingPresetID = nil
        presets.removeAll { $0.id == id }
    }
}
