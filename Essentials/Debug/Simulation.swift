#if DEBUG
import Foundation

/// A simulated run (`--simulate`): stand-ins for Úschovna, the Compressor, BetterTab's engine and
/// the old apps, and settings of its own, so every scenario of the design can be played without
/// sending anything, encoding anything, needing a grant, or touching the real settings and the
/// real old apps (which may well be running on the same Mac). Kept together so `DebugControl` can
/// switch them while the app runs.
///
/// On the command line:
/// - `--simulate [MB/s]`: turns all of it on; the number is the upload speed (300).
/// - `--simulate-failure <fraction>`, `--simulate-offline <fraction>`: as quickUschovna's, the
///   first attempt of every upload fails there, or the "network" drops there for 3 s.
/// - `--simulate-compress <MB/s>`: how fast the stand-in compresses, in originals' megabytes (240).
/// - `--real-compress`: the real `MediaCompressor` instead, with everything else simulated. It
///   writes real copies next to the originals.
/// - `--simulate-old-apps <send|windows|both>`: the old apps "run" at launch, for the first
///   launch's bubble.
/// - `--simulate-no-accessibility`: BetterTab starts without its grant.
/// - `--simulate-fresh`: the simulated settings and Recent start empty, as on a first launch.
/// - `--simulate-desktop`: the clipboard, the browser and Finder are only written down (`state`
///   shows what would have gone to them), so a scripted run doesn't disturb the Mac it runs on.
/// - `--real-quick-look`: with `--simulate-desktop`, Space in Recent opens the real Quick Look.
final class Simulation {
    let upload: SimulatedUploadService
    /// Nil with `--real-compress`.
    let compress: SimulatedCompressService?
    let engine: SimulatedWindowsEngine
    let oldApps: SimulatedOldApps
    /// Nil unless `--simulate-desktop`.
    let recording: RecordingEnvironment?

    private init(upload: SimulatedUploadService, compress: SimulatedCompressService?, engine: SimulatedWindowsEngine,
                 oldApps: SimulatedOldApps, recording: RecordingEnvironment?) {
        self.upload = upload
        self.compress = compress
        self.engine = engine
        self.oldApps = oldApps
        self.recording = recording
    }

    static let defaultsSuite = "com.luksanss.Essentials.simulated"
    static var historyURL: URL {
        FileManager.default.temporaryDirectory.appending(path: "Essentials-simulated-history.json")
    }

    /// The parts of a simulated run, or nil without `--simulate`.
    static func parts(arguments: [String]) -> AppParts? {
        guard let upload = SimulatedUploadService(arguments: arguments),
              let defaults = UserDefaults(suiteName: defaultsSuite) else { return nil }
        let compress: SimulatedCompressService? = arguments.contains("--real-compress") ? nil
            : SimulatedCompressService(megabytesPerSecond: SimulatedUploadService.value(after: "--simulate-compress", in: arguments) ?? 240)
        if arguments.contains("--simulate-fresh") {
            defaults.removePersistentDomain(forName: defaultsSuite)
            try? FileManager.default.removeItem(at: historyURL)
            if let compress { try? FileManager.default.removeItem(at: compress.outputRoot) }
        }
        let running: Set<Tool> = switch argument(after: "--simulate-old-apps", in: arguments) {
        case "send": [.send]
        case "windows": [.windows]
        case "both": [.send, .windows]
        default: []
        }
        let simulation = Simulation(
            upload: upload, compress: compress,
            engine: SimulatedWindowsEngine(isTrusted: !arguments.contains("--simulate-no-accessibility")),
            oldApps: SimulatedOldApps(running: running),
            recording: arguments.contains("--simulate-desktop") 
                ? RecordingEnvironment(preview: arguments.contains("--real-quick-look") ? FilePreview.shared : nil) : nil)
        return AppParts(
            uploadService: upload, compressService: compress ?? MediaCompressor(), windowsEngine: simulation.engine,
            oldApps: simulation.oldApps, store: SettingsStore(defaults: defaults, historyURL: historyURL),
            // A simulated run never changes which Quick Actions Finder shows, or what opens at login.
            environment: simulation.recording ?? MacEnvironment(changesSystemSettings: false, preview: FilePreview.shared),
            simulation: simulation)
    }

    private static func argument(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        return arguments.dropFirst(index + 1).first
    }
}
#endif
