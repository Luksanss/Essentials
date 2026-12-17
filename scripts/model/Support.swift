// What the model's scenarios stand on: a world (one model on the Debug stand-ins, with settings of
// its own), the files they drag, and the checks they make.

import Foundation

// MARK: Checks

struct Failure: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw Failure(description: message()) }
}

func expectEqual<Value: Equatable>(_ actual: Value, _ expected: Value, _ what: String) throws {
    if actual != expected { throw Failure(description: "\(what): expected \(expected), got \(actual)") }
}

func require<Value>(_ value: Value?, _ what: String) throws -> Value {
    guard let value else { throw Failure(description: "missing: \(what)") }
    return value
}

/// Waits until `condition` holds, or fails after `timeout`. The stand-ins run in real time, only
/// fast, so the scenarios wait for what they expect instead of sleeping a fixed while.
func until(_ what: String, timeout: Duration = .seconds(8), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        if ContinuousClock.now > deadline { throw Failure(description: "timed out waiting until \(what)") }
        try await Task.sleep(for: .milliseconds(1))
    }
}

func pause(_ seconds: Double) async {
    try? await Task.sleep(for: .seconds(seconds))
}

// MARK: Names

/// A zone target as the Debug tools spell it: `send`, `add`, `cz:discord`, `czs:discord`, `custom`.
func name(of target: DropTarget) -> String {
    switch target {
    case .send: "send"
    case .add: "add"
    case .compress(let presetID): "cz:\(presetID)"
    case .compressThenSend(let presetID): "czs:\(presetID)"
    case .custom: "custom"
    }
}

let everyTarget = ["send", "cz:discord", "czs:discord", "cz:instagram", "czs:instagram", "cz:email", "czs:email", "custom"]
let compressTargets = ["cz:discord", "cz:instagram", "cz:email", "custom"]

// MARK: The files that get dragged

/// The prototype's sample files, in a temporary folder. The big ones are sparse: they have their
/// size but take no room, and nothing here reads them.
enum Files {
    static let root = FileManager.default.temporaryDirectory.appending(path: "essentials-model-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    static let downloads = root.appending(path: "Downloads", directoryHint: .isDirectory)
    static let desktop = root.appending(path: "Desktop", directoryHint: .isDirectory)

    static let report = downloads.appending(path: "report.mov")
    static let recording = downloads.appending(path: "Screen Recording 2026-10-03 at 14.12.mov")
    static let photos = (0..<6).map { downloads.appending(path: "IMG_\(2041 + $0).heic") }
    static let invoice = downloads.appending(path: "invoice-september.pdf")
    static let rawFootage = downloads.appending(path: "Raw footage", directoryHint: .isDirectory)
    static let long = downloads.appending(path: "Final_Final_v7_Prezentace_pro_klienta_Q4_2026_schvalena_verze_OPRAVDU_posledni.mov")
    static let wedding = downloads.appending(path: "wedding-4k-master.mov")
    static let teaser = downloads.appending(path: "teaser.mp4")
    static let contract = desktop.appending(path: "contract-signed.pdf")
    static let screenshot = desktop.appending(path: "Screenshot 2026-10-03 at 14.12.png")
    /// A second report.mov, in another folder.
    static let otherReport = desktop.appending(path: "report.mov")

    static let photoSizes: [Int64] = [3_100_000, 2_800_000, 3_400_000, 2_900_000, 3_300_000, 3_100_000]

    static func make() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: downloads, withIntermediateDirectories: true)
        try manager.createDirectory(at: desktop, withIntermediateDirectories: true)
        try sparse(report, 2_400_000_000)
        try sparse(recording, 480_000_000)
        for (photo, size) in zip(photos, photoSizes) { try sparse(photo, size) }
        try sparse(invoice, 212_000)
        try sparse(long, 3_200_000_000)
        try sparse(wedding, 45_000_000_000)
        try sparse(teaser, 140_000_000)
        try sparse(contract, 4_200_000)
        try sparse(screenshot, 1_800_000)
        try sparse(otherReport, 60_000_000)
        // A real folder with real bytes: this one is zipped for real.
        try manager.createDirectory(at: rawFootage.appending(path: "Day 1", directoryHint: .isDirectory), withIntermediateDirectories: true)
        for (name, bytes) in [("A001.mov", 300_000), ("A002.mov", 200_000), ("Day 1/notes.txt", 1_000)] {
            try Data(repeating: 0x41, count: bytes).write(to: rawFootage.appending(path: name))
        }
    }

    static func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    private static func sparse(_ url: URL, _ bytes: Int64) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(bytes))
    }
}

// MARK: A world

/// One model on the Debug stand-ins, with settings and a Recent of its own. The design's timings
/// run at a twenty-fifth of their length and the stand-ins move gigabytes in a blink, so a
/// scenario takes a fraction of a second. `relaunch()` makes a second world on the same settings,
/// as quitting the app and opening it again would.
final class World {
    static let timeScale = 0.04
    static let timings = Timings.design.scaled(by: timeScale)

    let upload = SimulatedUploadService(megabytesPerSecond: 24_000)
    let compress: SimulatedCompressService
    let engine: SimulatedWindowsEngine
    let oldApps: SimulatedOldApps
    let environment = RecordingEnvironment()
    let store: SettingsStore
    let model: AppModel
    private let suite: String
    private let folder: URL
    private let ownsSettings: Bool

    /// `email` nil is a first run, before any sender address. `oldApps` are the old apps running
    /// at launch, `trusted` whether BetterTab has its grant.
    convenience init(email: String? = "name@example.com", trusted: Bool = true, oldApps: Set<Tool> = [],
                     off: Set<Tool> = [], history: [HistoryRecord] = [], start: Bool = true,
                     compressor: (any CompressService)? = nil) {
        let suite = "com.luksanss.Essentials.tests.\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = World.store(suite: suite, folder: folder)
        store.senderEmail = email
        for tool in off { store.setOn(false, for: tool) }
        if !history.isEmpty { store.saveHistory(history) }
        self.init(suite: suite, folder: folder, ownsSettings: true, trusted: trusted, oldApps: oldApps, start: start,
                  compressor: compressor)
    }

    private init(suite: String, folder: URL, ownsSettings: Bool, trusted: Bool, oldApps running: Set<Tool>, start: Bool,
                 compressor: (any CompressService)? = nil) {
        self.suite = suite
        self.folder = folder
        self.ownsSettings = ownsSettings
        store = World.store(suite: suite, folder: folder)
        compress = SimulatedCompressService(megabytesPerSecond: 24_000,
                                            outputRoot: folder.appending(path: "compressed-\(UUID().uuidString)", directoryHint: .isDirectory))
        engine = SimulatedWindowsEngine(isTrusted: trusted)
        oldApps = SimulatedOldApps(running: running)
        upload.connectTime = .milliseconds(10)
        upload.step = .milliseconds(4)
        upload.offlineTime = .milliseconds(60)
        compress.readingTime = .milliseconds(10)
        compress.step = .milliseconds(4)
        oldApps.quitDelay = .milliseconds(10)
        model = AppModel(uploadService: upload, compressService: compressor ?? compress, windowsEngine: engine, oldApps: oldApps,
                         store: store, environment: environment, timings: World.timings)
        if start { model.start() }
    }

    private static func store(suite: String, folder: URL) -> SettingsStore {
        // A suite of its own, removed when the world goes: the real settings are never read.
        SettingsStore(defaults: UserDefaults(suiteName: suite) ?? .standard, historyURL: folder.appending(path: "history.json"))
    }

    /// The same settings and Recent under a new model: the next launch.
    func relaunch(trusted: Bool = true, oldApps: Set<Tool> = [], start: Bool = true) -> World {
        World(suite: suite, folder: folder, ownsSettings: false, trusted: trusted, oldApps: oldApps, start: start)
    }

    var historyURL: URL { folder.appending(path: "history.json") }

    /// Slows the stand-ins so a job lasts about `seconds` for `bytes`, long enough to look at.
    func uploadTakes(_ seconds: Double, for bytes: Int64) {
        upload.bytesPerSecond = Double(bytes) / seconds
    }

    func compressionTakes(_ seconds: Double, for bytes: Int64) {
        compress.bytesPerSecond = Double(bytes) / seconds
    }

    // What the scenarios look at most.

    var jobs: [Job] { model.jobs }
    var panel: PanelContent { model.panelContent }
    var activity: [PanelContent.ActivityRow] { model.panelContent.activity }
    var recent: [PanelContent.RecentRow] { model.panelContent.recent?.rows ?? [] }

    func toolRow(_ tool: Tool) throws -> PanelContent.ToolRow {
        try require(model.panelContent.tools.first { $0.tool == tool }, "the \(tool.name) row")
    }

    /// A file drag that has come near the icon, measured and estimated: what the zone shows then.
    func drag(_ items: [URL], adding: Bool = false) async throws {
        model.beginDrag(items, adding: adding)
        model.openDropZone()
        let needsSizes = !items.contains(where: FileMeasure.isDirectory)
        let needsEstimates = model.compressOn && (model.drag?.isAllMedia ?? false)
        try await until("the drag is measured") {
            (!needsSizes || model.drag?.sizes != nil) && (!needsEstimates || model.drag?.estimates.count == 3)
        }
    }

    func zone() throws -> ZoneContent {
        try require(model.zoneContent, "the zone")
    }

    func finish() async throws {
        try await until("every job is done") { model.jobs.isEmpty }
    }

    /// Removes the settings and everything the stand-ins wrote.
    func tearDown() {
        for job in model.jobs { model.cancelJob(job.id) }
        guard ownsSettings else { return }
        UserDefaults.standard.removePersistentDomain(forName: suite)
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }
}

/// A compressor that misbehaves, to see that the model copes: one whose compressions carry on for
/// a while after they're cancelled, and one that says "cancelled" when nobody cancelled it.
final class OddCompressService: CompressService {
    enum Oddity: Sendable {
        case ignoresCancellation(seconds: Double)
        case saysCancelled
    }

    let oddity: Oddity
    private(set) var sessionCount = 0

    init(_ oddity: Oddity) {
        self.oddity = oddity
    }

    nonisolated func quickInfo(for url: URL) async -> MediaInfo? {
        MediaKind.of(url).map { MediaInfo(url: url, kind: $0, bytes: FileMeasure.fileSize(of: url)) }
    }

    nonisolated func probe(_ url: URL) async -> MediaInfo? {
        await quickInfo(for: url)
    }

    nonisolated func estimatedBytes(for info: MediaInfo, settings: CompressSettings) -> Int64 {
        info.bytes / 10
    }

    func makeSession(for request: CompressRequest) -> CompressSession {
        sessionCount += 1
        return OddCompressSession(oddity)
    }
}

private final class OddCompressSession: CompressSession {
    private let oddity: OddCompressService.Oddity

    init(_ oddity: OddCompressService.Oddity) {
        self.oddity = oddity
    }

    func run(onEvent: @escaping @MainActor (CompressEvent) -> Void) async throws -> CompressResult {
        onEvent(.reading(name: "odd.mov"))
        if case .ignoresCancellation(let seconds) = oddity {
            // A wait that cancelling the task doesn't shorten.
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { continuation.resume() }
            }
        }
        throw CancellationError()
    }
}

/// A scenario: a name and what it checks. It gets no arguments; each makes the worlds it needs.
typealias Scenario = (name: String, run: () async throws -> Void)

/// Runs `body` with a fresh world, and clears the world away afterwards whatever happens.
func withWorld(_ world: World = World(), _ body: (World) async throws -> Void) async throws {
    defer { world.tearDown() }
    try await body(world)
}
