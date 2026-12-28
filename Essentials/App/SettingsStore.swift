import Foundation
import os

/// What the app keeps between launches: the sender's address, which tools are on, Custom…'s last
/// settings, what the first launch has already asked, and Recent. All of it stays on this Mac;
/// nothing is synced. quickUschovna's `SettingsStore`, grown for three tools.
final class SettingsStore {
    static let standard = SettingsStore(
        defaults: UserDefaults.standard,
        historyURL: URL.applicationSupportDirectory
            .appending(path: "Essentials", directoryHint: .isDirectory)
            .appending(path: "history.json")
    )

    private let defaults: SettingsValues
    private let historyURL: URL
    private let logger = Logger(subsystem: "com.luksanss.Essentials", category: "settings")

    /// The names things are saved under in the defaults.
    private enum Key {
        static let senderEmail = "senderEmail"
        static let customSettings = "customSettings"
        static let presets = "presets"
        static let hasAnsweredOldApps = "hasAnsweredOldApps"
        static let hasShownAccessibilityPrompt = "hasShownAccessibilityPrompt"
        static let hasMigrated = "hasMigratedFromQuickUschovna"
        static let hasRegisteredLaunchAtLogin = "hasRegisteredLaunchAtLogin"
        static func toolOff(_ tool: Tool) -> String { "toolOff.\(tool.rawValue)" }
    }

    /// `defaults` holds the small settings and `historyURL` is where Recent is saved. The app
    /// passes its `UserDefaults`; a simulated run passes a suite of its own and a temporary file.
    init(defaults: SettingsValues, historyURL: URL) {
        self.defaults = defaults
        self.historyURL = historyURL
    }

    /// The sender's address, or nil before the first send.
    var senderEmail: String? {
        get { defaults.string(forKey: Key.senderEmail) }
        set { defaults.set(newValue, forKey: Key.senderEmail) }
    }

    /// Whether a tool's switch is on. Every tool starts on, so what's saved is "off".
    func isOn(_ tool: Tool) -> Bool {
        !defaults.bool(forKey: Key.toolOff(tool))
    }

    /// Saves a tool's switch.
    func setOn(_ on: Bool, for tool: Tool) {
        defaults.set(!on, forKey: Key.toolOff(tool))
    }

    /// Custom…'s last settings, which come back the next time. The design's defaults until then.
    var customSettings: CustomSettings {
        get {
            guard let data = defaults.data(forKey: Key.customSettings),
                  let settings = try? JSONDecoder().decode(CustomSettings.self, from: data) else {
                return CustomSettings()
            }
            return settings
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Key.customSettings)
        }
    }

    /// The presets in the user's order: the shipped ones as this version has them, and the ones
    /// the user kept. Only the order and the kept ones are saved, so a new version's shipped
    /// presets come through; one that's new goes to the end.
    var presets: [CompressPreset] {
        get {
            let saved = defaults.data(forKey: Key.presets).flatMap { try? JSONDecoder().decode(SavedPresets.self, from: $0) }
            guard let saved else { return CompressPreset.shipped }
            let all = CompressPreset.shipped + saved.kept.compactMap(\.value?.preset)
            let ordered = saved.order.compactMap { id in all.first { $0.id == id } }
            return ordered + all.filter { !saved.order.contains($0.id) }
        }
        set {
            let kept = newValue.filter(\.isKept).map { KeptPreset(id: $0.id, name: $0.name, settings: $0.settings) }
            guard let data = try? JSONEncoder().encode(SavedPresets(order: newValue.map(\.id), kept: kept.map(Lossy.init))) else { return }
            defaults.set(data, forKey: Key.presets)
        }
    }

    private nonisolated struct SavedPresets: Codable {
        var order: [String]
        /// One that can't be read is left out; the rest still load.
        var kept: [Lossy<KeptPreset>]
    }

    /// The first-launch bubble about the old apps has been answered, so it never comes back.
    var hasAnsweredOldApps: Bool {
        get { defaults.bool(forKey: Key.hasAnsweredOldApps) }
        set { defaults.set(newValue, forKey: Key.hasAnsweredOldApps) }
    }

    /// macOS's Accessibility prompt has been shown, which happens once ever.
    var hasShownAccessibilityPrompt: Bool {
        get { defaults.bool(forKey: Key.hasShownAccessibilityPrompt) }
        set { defaults.set(newValue, forKey: Key.hasShownAccessibilityPrompt) }
    }

    /// quickUschovna's sender address and links have been looked for (`Migration`).
    var hasMigrated: Bool {
        get { defaults.bool(forKey: Key.hasMigrated) }
        set { defaults.set(newValue, forKey: Key.hasMigrated) }
    }

    /// Launch at Login was switched on at the first launch, so it isn't switched on again after
    /// the user turns it off.
    var hasRegisteredLaunchAtLogin: Bool {
        get { defaults.bool(forKey: Key.hasRegisteredLaunchAtLogin) }
        set { defaults.set(newValue, forKey: Key.hasRegisteredLaunchAtLogin) }
    }

    /// Recent, newest first. A record that can't be read is left out; the rest still load.
    func loadHistory() -> [HistoryRecord] {
        guard let data = try? Data(contentsOf: historyURL) else { return [] }
        do {
            return try JSONDecoder().decode([Lossy<HistoryRecord>].self, from: data).compactMap(\.value)
        } catch {
            // The kind of error for everyone, its words (which may name a path) only for the user.
            logger.error("Couldn't read the history: \(String(describing: type(of: error)), privacy: .public) \(String(describing: error), privacy: .private)")
            return []
        }
    }

    /// Saves the records that are still in date: an expired link is gone from Úschovna anyway, and
    /// a file older than Recent keeps is only forgotten here, never deleted.
    func saveHistory(_ history: [HistoryRecord]) {
        do {
            try FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(history.filter { $0.isValid() })
            try data.write(to: historyURL, options: .atomic)
        } catch {
            // A file error carries the file's path, and with it the account's name.
            let error = error as NSError
            logger.error("Couldn't save the history: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }
}

/// Where the small settings are kept: `UserDefaults`, as far as the app is concerned. A protocol
/// so the model's tests can keep them in memory instead; every `UserDefaults` suite, however
/// short-lived, leaves a file in ~/Library/Preferences.
protocol SettingsValues: AnyObject {
    func string(forKey defaultName: String) -> String?
    func bool(forKey defaultName: String) -> Bool
    func data(forKey defaultName: String) -> Data?
    func set(_ value: Any?, forKey defaultName: String)
}

extension UserDefaults: SettingsValues {}

/// A value that decodes to nil instead of failing, so one bad element doesn't lose an array.
private nonisolated struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(_ value: Value) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

extension Lossy: Encodable where Value: Encodable {
    nonisolated func encode(to encoder: Encoder) throws {
        try value?.encode(to: encoder)
    }
}
