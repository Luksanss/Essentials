// The compressor's test harness: the app's real compression code, compiled with the app's
// concurrency settings by `run-tests.sh`, run on videos and photos it makes itself. Everything it
// writes is under one temporary folder, and nothing here touches the network.
//
// Usage: harness <work folder> [scenario names…]   (no names: all of them)

import AVFoundation
import Foundation
import Synchronization
import UniformTypeIdentifiers

// MARK: Plumbing

struct Failure: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw Failure(description: message()) }
}

func require<T>(_ value: T?, _ what: String = "a value") throws -> T {
    guard let value else { throw Failure(description: "missing \(what)") }
    return value
}

let arguments = CommandLine.arguments.dropFirst()
guard let workPath = arguments.first else {
    print("usage: harness <work folder> [scenario…]")
    exit(2)
}
let selected = Set(arguments.dropFirst())
let work = URL(filePath: workPath, directoryHint: .isDirectory).standardizedFileURL
let fixtures = work.appending(path: "fixtures", directoryHint: .isDirectory)
let cases = work.appending(path: "cases", directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: fixtures, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: cases, withIntermediateDirectories: true)
let clock = ContinuousClock()

/// Remembers every scratch folder the compressor asked for, so the tests can see where unfinished
/// files go and that each folder is gone when its run ends.
nonisolated final class ScratchWatch: Sendable {
    private let folders = Mutex<[URL]>([])

    func make(for parent: URL) -> URL {
        let folder = CompressRun.makeScratch(for: parent)
        folders.withLock { $0.append(folder) }
        return folder
    }

    var latest: URL? { folders.withLock { $0.last } }
    var count: Int { folders.withLock { $0.count } }
    /// The folders that are still there.
    var remaining: [URL] {
        folders.withLock { $0 }.filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }
}

let scratchWatch = ScratchWatch()
let compressor = MediaCompressor(tuning: CompressTuning(makeScratch: scratchWatch.make(for:)))

/// What a run reported, in order.
final class EventLog {
    private(set) var events: [CompressEvent] = []

    func record(_ event: CompressEvent) {
        events.append(event)
    }

    var progress: [Double] { events.compactMap { if case .progress(let value) = $0 { value } else { nil } } }
    var readings: [String] { events.compactMap { if case .reading(let name) = $0 { name } else { nil } } }
}

/// Counts how long the main actor went without running anything: a compression that blocked it
/// would show as a long gap.
final class Heartbeat {
    private(set) var longestGap: Duration = .zero
    private var task: Task<Void, Never>?

    func start() {
        task = Task {
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(5))
                let now = clock.now
                longestGap = max(longestGap, now - last)
                last = now
            }
        }
    }

    func stop() {
        task?.cancel()
    }
}

/// An estimate made before a run, and what the run then made.
struct Estimate {
    let what: String
    let isVideo: Bool
    let isHEVC: Bool
    /// Seconds, for a video.
    let duration: Double?
    let estimated: Int64
    let actual: Int64
    var ratio: Double { Double(actual) / Double(max(estimated, 1)) }

    /// Whether the estimate is held to account. A clip of a second or so is a few keyframes, which
    /// no bitrate describes, and the HEVC encoder takes several seconds to come up to the bitrate
    /// it's given: both come out smaller than estimated, and are only listed.
    var isJudged: Bool { !isVideo || (duration ?? 0) >= (isHEVC ? 10 : 2) }
}

var estimates: [Estimate] = []

nonisolated func megabytes(_ bytes: Int64) -> String {
    String(format: "%.2f MB", Double(bytes) / 1_000_000)
}

nonisolated func videoSettings(_ video: VideoSettings) -> CompressSettings {
    CompressSettings(video: video, photo: PhotoSettings())
}

nonisolated func photoSettings(_ photo: PhotoSettings) -> CompressSettings {
    CompressSettings(video: VideoSettings(), photo: photo)
}

func preset(_ id: String) throws -> CompressPreset {
    try require(CompressPreset.shipped(id), "the \(id) preset")
}

/// A fresh folder for one scenario with copies of the named fixtures in it. On APFS the copies
/// are clones, so even the big clip costs nothing.
func stage(_ folder: String, _ names: [String]) throws -> [URL] {
    let directory = cases.appending(path: folder, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return try names.map { name in
        let copy = directory.appending(path: name)
        try FileManager.default.copyItem(at: fixtures.appending(path: name), to: copy)
        return copy
    }
}

func names(in folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).sorted()
}

func run(_ items: [URL], _ settings: CompressSettings, label: String = CompressPreset.customName, date: Date = Date(),
         keepsWhatFits: Bool = false, converts: Bool = false, log: EventLog = EventLog(), with service: MediaCompressor? = nil) async -> Result<CompressResult, any Error> {
    let session = (service ?? compressor).makeSession(for: CompressRequest(items: items, settings: settings, label: label, date: date,
                                                                           keepsWhatFits: keepsWhatFits, converts: converts))
    do {
        return .success(try await session.run { log.record($0) })
    } catch {
        return .failure(error)
    }
}

/// Converts files as a drop on a format tile does.
func convert(_ items: [URL], to conversion: Conversion, date: Date = Date(), log: EventLog = EventLog()) async -> Result<CompressResult, any Error> {
    await run(items, conversion.settings, label: conversion.name, date: date, converts: true, log: log)
}

/// Converts one file, with the checks every run of one file must pass.
func convertOne(_ url: URL, to conversion: Conversion) async throws -> CompressedFile {
    let before = try Inspect.sha256(url), log = EventLog()
    let result = try await convert([url], to: conversion, log: log).get()
    try expect(result.files.count == 1 && result.folder == nil && result.keptCount == 0, "one file should give one result and no folder: \(result)")
    let file = result.files[0]
    try expect(file.url.deletingLastPathComponent().standardizedFileURL == url.deletingLastPathComponent().standardizedFileURL,
               "the result isn't next to its original: \(file.url.path)")
    try expect(file.bytes == Inspect.fileSize(file.url) && file.bytes > 0, "reported \(file.bytes) bytes, the file has \(Inspect.fileSize(file.url))")
    try expect(try Inspect.sha256(url) == before, "the original changed")
    try expectOrderly(log, names: [url.lastPathComponent])
    return file
}

/// `.reading` for each file in order, progress that never goes back and stays in 0…1, and 1 last.
func expectOrderly(_ log: EventLog, names: [String]) throws {
    try expect(log.readings == names, "read \(log.readings), expected \(names)")
    guard case .reading = log.events.first else { throw Failure(description: "the first event isn't .reading: \(log.events.prefix(2))") }
    var last = 0.0
    for value in log.progress {
        try expect(value >= last, "progress went back from \(last) to \(value)")
        try expect(value >= 0 && value <= 1, "progress \(value) is outside 0…1")
        last = value
    }
    try expect(log.events.last == .progress(1), "the last event is \(String(describing: log.events.last)), not .progress(1)")
}

/// Compresses one file and checks what every single-file run must hold: one result next to the
/// original, sizes reported truthfully, orderly events, and the original byte for byte as it was.
/// The estimate made beforehand is noted for the estimates scenario.
func compressOne(_ url: URL, _ settings: CompressSettings, label: String = CompressPreset.customName,
                 log: EventLog = EventLog()) async throws -> CompressedFile {
    let before = try Inspect.sha256(url)
    let info = try require(await compressor.probe(url), "what probe says about \(url.lastPathComponent)")
    let estimated = compressor.estimatedBytes(for: info, settings: settings)
    let result = try await run([url], settings, label: label, log: log).get()
    try expect(result.files.count == 1 && result.folder == nil, "one file should give one result and no folder: \(result)")
    let file = result.files[0]
    try expect(file.url.deletingLastPathComponent().standardizedFileURL == url.deletingLastPathComponent().standardizedFileURL,
               "the result isn't next to its original: \(file.url.path)")
    try expect(file.bytes == Inspect.fileSize(file.url) && file.bytes > 0, "reported \(file.bytes) bytes, the file has \(Inspect.fileSize(file.url))")
    try expect(file.originalBytes == Inspect.fileSize(url), "reported the original as \(file.originalBytes) bytes")
    try expect(try Inspect.sha256(url) == before, "the original changed")
    try expectOrderly(log, names: [url.lastPathComponent])
    estimates.append(Estimate(
        what: "\(url.lastPathComponent) → \(file.url.lastPathComponent)", isVideo: info.kind == .video,
        isHEVC: settings.video.codec == .hevc, duration: info.duration,
        estimated: estimated, actual: file.bytes))
    return file
}

@discardableResult
func shell(_ tool: String, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
    } catch {
        return -1
    }
    process.waitUntilExit()
    return process.terminationStatus
}

// MARK: Fixtures

let videoFixtures = [
    // Long enough for Discord's 20 MB to bite: quality 3 alone would make it about 23 MB.
    VideoFixture(name: "clip.mov", width: 1920, height: 1080, seconds: 30, bitsPerSecond: 24_000_000),
    VideoFixture(name: "mid.mov", width: 1920, height: 1080, seconds: 10, bitsPerSecond: 24_000_000),
    VideoFixture(name: "short.mov", width: 1920, height: 1080, seconds: 4, bitsPerSecond: 24_000_000),
    VideoFixture(name: "uhd.mov", width: 3840, height: 2160, seconds: 2, codec: .hevc, bitsPerSecond: 50_000_000),
    VideoFixture(name: "portrait.mov", width: 1920, height: 1080, seconds: 3, rotation: 90, bitsPerSecond: 20_000_000),
    VideoFixture(name: "sixty.mov", width: 1920, height: 1080, framesPerSecond: 60, seconds: 3, bitsPerSecond: 40_000_000),
    VideoFixture(name: "silent.mov", width: 1280, height: 720, seconds: 3, audioChannels: 0, bitsPerSecond: 10_000_000),
    VideoFixture(name: "mono.mov", width: 1280, height: 720, seconds: 3, audioChannels: 1, bitsPerSecond: 10_000_000),
    VideoFixture(name: "vfr.mov", width: 1280, height: 720, seconds: 3, audioChannels: 0, hasVariableTiming: true, bitsPerSecond: 8_000_000),
    VideoFixture(name: "hdr.mov", width: 1920, height: 1080, seconds: 2, isHDR: true, bitsPerSecond: 20_000_000),
    VideoFixture(name: "hdr10.mov", width: 1280, height: 720, seconds: 2, isHDR: true, usesPQ: true, bitsPerSecond: 10_000_000),
    VideoFixture(name: "phone.mov", width: 1280, height: 720, seconds: 2, hasSecondAudioTrack: true, isAlternate: true, hasCaptureMetadata: true, bitsPerSecond: 8_000_000),
    VideoFixture(name: "two-tracks.mov", width: 640, height: 360, seconds: 2, hasSecondAudioTrack: true, bitsPerSecond: 3_000_000),
    VideoFixture(name: "odd.mov", width: 641, height: 361, seconds: 1, codec: .proRes422, bitsPerSecond: 0),
    VideoFixture(name: "small.mp4", width: 640, height: 360, seconds: 3, bitsPerSecond: 3_000_000),
    // What already fits Discord, and one of each thing that keeps a video from it.
    VideoFixture(name: "fits.mp4", width: 1920, height: 1080, seconds: 2, bitsPerSecond: 6_000_000),
    VideoFixture(name: "fits-silent.mp4", width: 720, height: 1280, framesPerSecond: 24, seconds: 1, audioChannels: 0, bitsPerSecond: 3_000_000),
    VideoFixture(name: "not-fast.mp4", width: 640, height: 360, framesPerSecond: 60, seconds: 1, bitsPerSecond: 3_000_000),
    VideoFixture(name: "not-1440.mp4", width: 2560, height: 1440, seconds: 1, bitsPerSecond: 8_000_000),
    VideoFixture(name: "not-hevc.mp4", width: 640, height: 360, seconds: 1, codec: .hevc, bitsPerSecond: 2_000_000),
    VideoFixture(name: "not-turned.mp4", width: 640, height: 360, seconds: 1, rotation: 90, bitsPerSecond: 2_000_000),
    VideoFixture(name: "not-two-sounds.mp4", width: 640, height: 360, seconds: 1, hasSecondAudioTrack: true, bitsPerSecond: 2_000_000),
    VideoFixture(name: "not-placeless.mp4", width: 640, height: 360, seconds: 1, hasCaptureMetadata: true, bitsPerSecond: 2_000_000),
    VideoFixture(name: "not-mp4.mov", width: 640, height: 360, seconds: 1, bitsPerSecond: 2_000_000),
    // HEVC at a bitrate that H.264 can't look the same at.
    VideoFixture(name: "slim.mov", width: 1280, height: 720, seconds: 2, codec: .hevc, bitsPerSecond: 2_000_000),
    VideoFixture(name: "blink.mov", width: 1280, height: 720, seconds: 0.2, bitsPerSecond: 8_000_000),
    VideoFixture(name: "still.mov", width: 1280, height: 720, seconds: 0.03, bitsPerSecond: 8_000_000),
]
let photoFixtures = [
    PhotoFixture(name: "phone.jpg", width: 4032, height: 3024),
    PhotoFixture(name: "phone.heic", width: 4032, height: 3024, type: .heic, isWideColor: true),
    PhotoFixture(name: "shot.png", width: 1600, height: 1000, type: .png, orientation: 1, hasLocation: false, hasAlpha: true, noise: 0),
    PhotoFixture(name: "little.jpg", width: 800, height: 600, orientation: 1),
    PhotoFixture(name: "web.jpg", width: 800, height: 600, orientation: 1, hasLocation: false),
    PhotoFixture(name: "scan.tiff", width: 900, height: 700, type: .tiff, orientation: 1),
]

let fixturesStarted = clock.now
try await withThrowingTaskGroup(of: Void.self) { group in
    for fixture in videoFixtures {
        group.addTask { _ = try await Fixtures.makeVideo(fixture, in: fixtures) }
    }
    try await group.waitForAll()
}
for fixture in photoFixtures { _ = try Fixtures.makePhoto(fixture, in: fixtures) }
try Data("This is a text file, whatever its name says.\n".utf8).write(to: fixtures.appending(path: "fake.mov"))
try Data("This is a text file, whatever its name says.\n".utf8).write(to: fixtures.appending(path: "fake.jpg"))
try Data("Notes.\n".utf8).write(to: fixtures.appending(path: "notes.txt"))
let fixtureHashes = try Dictionary(uniqueKeysWithValues: names(in: fixtures).map { ($0, try Inspect.sha256(fixtures.appending(path: $0))) })
let fixtureBytes = names(in: fixtures).reduce(Int64(0)) { $0 + Inspect.fileSize(fixtures.appending(path: $1)) }
print("Made \(fixtureHashes.count) fixtures, \(megabytes(fixtureBytes)), in \(clock.now - fixturesStarted)")

// MARK: Scenarios

var scenarios: [(String, () async throws -> Void)] = []

scenarios.append(("the plan's arithmetic", {
    let planner = VideoPlanner.self
    func near(_ a: Double, _ b: Double, _ tolerance: Double = 0.01) -> Bool { abs(a - b) <= abs(b) * tolerance }
    try expect(planner.ladderBitsPerSecond(width: 1920, height: 1080, framesPerSecond: 30, codec: .h264, quality: 3) == 6_000_000, "the ladder's reference moved")
    try expect(near(planner.ladderBitsPerSecond(width: 1920, height: 1080, framesPerSecond: 30, codec: .h264, quality: 1), 2_400_000), "quality 1")
    try expect(near(planner.ladderBitsPerSecond(width: 1920, height: 1080, framesPerSecond: 30, codec: .hevc, quality: 3), 3_600_000), "HEVC")
    try expect(near(planner.ladderBitsPerSecond(width: 1920, height: 1080, framesPerSecond: 60, codec: .h264, quality: 3), 8_485_000), "60 fps")
    try expect(near(planner.ladderBitsPerSecond(width: 3840, height: 2160, framesPerSecond: 30, codec: .h264, quality: 3), 16_970_000), "2160p")

    let uhd = VideoSource(duration: 30, width: 3840, height: 2160, framesPerSecond: 30, audioChannels: 2, videoBitsPerSecond: 50_000_000)
    let tall = VideoSource(duration: 30, width: 2160, height: 3840, framesPerSecond: 30, audioChannels: 2, videoBitsPerSecond: 50_000_000)
    let odd = VideoSource(duration: 30, width: 641, height: 361, framesPerSecond: 30, audioChannels: 2, videoBitsPerSecond: nil)
    try expect(planner.size(of: uhd, shortSide: 1080, codec: .h264) == (1920, 1080), "2160p capped at 1080")
    try expect(planner.size(of: tall, shortSide: 1080, codec: .h264) == (1080, 1920), "a portrait clip's short side is its width")
    try expect(planner.size(of: odd, shortSide: 2160, codec: .h264) == (640, 360), "odd sides should lose a line, and nothing is enlarged")
    try expect(planner.size(of: uhd, shortSide: 480, codec: .h264) == (854, 480), "480p of 16:9 has even sides")
    let huge = VideoSource(duration: 5, width: 7680, height: 4320, framesPerSecond: 30, audioChannels: 0, videoBitsPerSecond: nil)
    let fitted = planner.size(of: huge, shortSide: 4320, codec: .h264)
    try expect(fitted.width <= 4096 && fitted.height <= 2304 && fitted.width % 2 == 0, "8K for H.264 should be scaled to what the encoder takes: \(fitted)")

    let full = VideoSource(duration: 30, width: 1920, height: 1080, framesPerSecond: 30, audioChannels: 2, videoBitsPerSecond: 24_000_000)
    let plain = try planner.plan(for: full, settings: VideoSettings()).get()
    try expect(plain.videoBitsPerSecond == 6_000_000 && plain.audio == AudioPlan(channels: 2, bitsPerSecond: 128_000) && plain.frameRateCap == nil, "\(plain)")
    var thin = full
    thin.videoBitsPerSecond = 3_000_000
    try expect(try planner.plan(for: thin, settings: VideoSettings()).get().videoBitsPerSecond == 2_700_000, "a copy should get nine tenths of a low original bitrate")

    let discord = try planner.plan(for: full, settings: try preset("discord").settings.video).get()
    try expect((discord.width, discord.height) == (1920, 1080) && discord.estimatedBytes <= 19_200_000 && discord.estimatedBytes > 18_000_000, "\(discord)")
    let twoMegabytes = try planner.plan(for: full, settings: VideoSettings(sizeLimit: .megabytes(2))).get()
    try expect(twoMegabytes.height == 540 && twoMegabytes.audio?.bitsPerSecond == 64_000, "2 MB for 30 s should drop to 540p: \(twoMegabytes)")
    guard case .failure(let wontFit) = planner.plan(for: full, settings: VideoSettings(sizeLimit: .megabytes(1))) else {
        throw Failure(description: "30 s in 1 MB should be refused")
    }
    try expect(wontFit.limitBytes == 1_000_000 && wontFit.bestBytes > 1_000_000, "\(wontFit)")
    var twenty = full
    twenty.duration = 20
    try expect(try planner.plan(for: twenty, settings: VideoSettings(sizeLimit: .megabytes(1))).get().height == 360, "20 s in 1 MB is the floor, 360p")
    let tighter = try planner.plan(for: full, settings: try preset("discord").settings.video, budgetScale: 0.8).get()
    try expect(tighter.videoBitsPerSecond < discord.videoBitsPerSecond, "a smaller budget should plan a lower bitrate")

    var fast = full
    fast.framesPerSecond = 60
    let capped = try planner.plan(for: fast, settings: VideoSettings(frameRate: .fps30)).get()
    try expect(capped.frameRateCap == 30 && capped.framesPerSecond == 30, "\(capped)")
    var hair = full
    hair.framesPerSecond = 30.02
    try expect(try planner.plan(for: hair, settings: VideoSettings(frameRate: .fps30)).get().frameRateCap == nil, "30.02 fps shouldn't be thinned for a 30 fps cap")
    try expect(try planner.plan(for: full, settings: VideoSettings(frameRate: .fps60)).get().framesPerSecond == 30, "a cap never raises the frame rate")

    try expect(try planner.plan(for: full, settings: VideoSettings(audio: .remove)).get().audio == nil, "Remove should plan no audio")
    try expect(try planner.plan(for: full, settings: VideoSettings(audio: .mono)).get().audio == AudioPlan(channels: 1, bitsPerSecond: 64_000), "Mono")
    var surround = full
    surround.audioChannels = 6
    try expect(try planner.plan(for: surround, settings: VideoSettings()).get().audio?.channels == 2, "5.1 should come down to stereo")
    var silent = full
    silent.audioChannels = 0
    try expect(try planner.plan(for: silent, settings: VideoSettings()).get().audio == nil, "a silent clip gets no audio track")

    func kept(from rate: Double, cap: Double?) -> Int {
        var gate = FrameGate(framesPerSecond: cap)
        return (0..<600).filter { gate.admits(Double($0) / rate) }.count
    }
    try expect(kept(from: 60, cap: 30) == 300, "60 → 30 keeps every other frame: \(kept(from: 60, cap: 30))")
    try expect(kept(from: 60, cap: 24) == 240, "60 → 24 keeps two in five: \(kept(from: 60, cap: 24))")
    try expect(kept(from: 30, cap: 24) == 480, "30 → 24 keeps four in five: \(kept(from: 30, cap: 24))")
    try expect(kept(from: 30, cap: nil) == 600, "no cap keeps everything")
}))

scenarios.append(("what's known before the drop, and after", {
    let files = try stage("info", ["portrait.mov", "silent.mov", "phone.jpg", "notes.txt", "fake.mov"])
    let portrait = try require(await compressor.quickInfo(for: files[0]))
    try expect(portrait.kind == .video && portrait.bytes == Inspect.fileSize(files[0]), "quickInfo: \(portrait)")
    // The temporary folder isn't indexed, so Spotlight has nothing; if it ever does, it must be right.
    if let duration = portrait.duration { try expect(abs(duration - 3) < 0.2, "Spotlight's duration is \(duration)") }
    let photo = try require(await compressor.quickInfo(for: files[2]))
    try expect(photo.kind == .image && photo.bytes == Inspect.fileSize(files[2]) && photo.duration == nil, "quickInfo: \(photo)")
    try expect(await compressor.quickInfo(for: files[3]) == nil, "a text file isn't the Compressor's")
    try expect(await compressor.quickInfo(for: files[0].deletingLastPathComponent()) == nil, "a folder isn't either")
    try expect(await compressor.quickInfo(for: files[0].deletingLastPathComponent().appending(path: "gone.mov")) == nil, "nor a file that isn't there")

    // A file nobody may read still has a kind and a size: quickInfo never opens it. Probing it fails.
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: files[1].path(percentEncoded: false))
    let locked = await compressor.quickInfo(for: files[1])
    let lockedProbe = await compressor.probe(files[1])
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: files[1].path(percentEncoded: false))
    try expect(locked?.kind == .video && locked?.bytes == Inspect.fileSize(files[1]), "quickInfo of an unreadable file: \(String(describing: locked))")
    try expect(lockedProbe == nil, "probe read a file it has no right to")

    let read = try require(await compressor.probe(files[0]))
    try expect(read.pixelWidth == 1080 && read.pixelHeight == 1920, "probe should give the displayed size: \(read)")
    try expect(abs((read.duration ?? 0) - 3) < 0.05 && abs((read.framesPerSecond ?? 0) - 30) < 0.5 && read.hasAudio == true, "probe: \(read)")
    let silent = try require(await compressor.probe(files[1]))
    try expect(silent.hasAudio == false && silent.pixelWidth == 1280, "probe: \(silent)")
    let photoRead = try require(await compressor.probe(files[2]))
    try expect(photoRead.pixelWidth == 3024 && photoRead.pixelHeight == 4032 && photoRead.duration == nil, "probe should turn the photo: \(photoRead)")
    try expect(await compressor.probe(files[4]) == nil, "probe made something of a text file")

    // With only a size, a size limit is the estimate, capped by the file itself.
    let discord = try preset("discord").settings
    let guess = compressor.estimatedBytes(for: MediaInfo(url: files[0], kind: .video, bytes: 2_400_000_000), settings: discord)
    try expect(guess == Int64(20_000_000 * VideoPlanner.limitMargin), "2.4 GB onto Discord should say the limit's target: \(guess)")
    let small = compressor.estimatedBytes(for: MediaInfo(url: files[0], kind: .video, bytes: 3_000_000), settings: discord)
    try expect(small == 3_000_000, "a 3 MB file onto Discord can't be estimated bigger than itself: \(small)")
    let custom = compressor.estimatedBytes(for: MediaInfo(url: files[0], kind: .video, bytes: 2_400_000_000), settings: CompressSettings())
    try expect(custom > 100_000_000 && custom < 1_200_000_000, "2.4 GB with the default settings: \(custom)")
    // A video that can't fit says so: its estimate is over the limit.
    let long = MediaInfo(url: files[0], kind: .video, bytes: 2_400_000_000, duration: 1200, pixelWidth: 1920, pixelHeight: 1080, hasAudio: true)
    try expect(compressor.estimatedBytes(for: long, settings: discord) > 20_000_000, "20 minutes onto Discord should estimate over the limit")
    // Settings change the estimate the way they change the file.
    let known = MediaInfo(url: files[0], kind: .video, bytes: 480_000_000, duration: 90, pixelWidth: 1920, pixelHeight: 1080, framesPerSecond: 30, hasAudio: true)
    func estimate(_ video: VideoSettings) -> Int64 { compressor.estimatedBytes(for: known, settings: videoSettings(video)) }
    try expect(estimate(VideoSettings(quality: 1)) < estimate(VideoSettings(quality: 3)) && estimate(VideoSettings(quality: 3)) < estimate(VideoSettings(quality: 5)), "quality should order the estimates")
    try expect(estimate(VideoSettings(codec: .hevc)) < estimate(VideoSettings()), "HEVC should estimate smaller")
    try expect(estimate(VideoSettings(resolution: .p720)) < estimate(VideoSettings()), "720p should estimate smaller")
    try expect(estimate(VideoSettings(audio: .remove)) < estimate(VideoSettings()), "no audio should estimate smaller")
    try expect(estimate(VideoSettings(sizeLimit: .megabytes(10))) <= 10_000_000, "a size limit caps the estimate")
    let picture = MediaInfo(url: files[2], kind: .image, bytes: 3_100_000, pixelWidth: 3024, pixelHeight: 4032)
    func photoEstimate(_ photo: PhotoSettings) -> Int64 { compressor.estimatedBytes(for: picture, settings: photoSettings(photo)) }
    try expect(photoEstimate(PhotoSettings()) > 300_000 && photoEstimate(PhotoSettings()) < 1_500_000, "a phone photo at 2048 px: \(photoEstimate(PhotoSettings()))")
    try expect(photoEstimate(PhotoSettings(format: .heic)) < photoEstimate(PhotoSettings()), "HEIC should estimate smaller")
    try expect(photoEstimate(PhotoSettings(format: .png)) > photoEstimate(PhotoSettings()), "PNG should estimate bigger")
    try expect(photoEstimate(PhotoSettings(longestSide: .original, quality: 5)) <= 3_100_000, "a JPEG is never estimated bigger than its original")
    try expect(compressor.estimatedBytes(for: MediaInfo(url: files[2], kind: .image, bytes: 3_100_000), settings: CompressSettings()) < 3_100_000, "with only a size, a photo still shrinks")
}))

scenarios.append(("Discord on a video: the size limit is met", {
    let clip = try stage("discord-video", ["clip.mov"])[0]
    let discord = try preset("discord")
    let log = EventLog()
    let heartbeat = Heartbeat()
    heartbeat.start()
    let file = try await compressOne(clip, discord.settings, label: discord.name, log: log)
    heartbeat.stop()
    try expect(file.url.lastPathComponent == "clip (Discord).mp4", "named \(file.url.lastPathComponent)")
    try expect(file.bytes <= 20_000_000, "\(megabytes(file.bytes)) is over Discord's 20 MB")
    try expect(file.bytes > 16_000_000, "\(megabytes(file.bytes)) wastes the 20 MB there is")
    let facts = try await Inspect.video(file.url)
    try expect(facts.videoCodec == "avc1" && facts.width == 1920 && facts.height == 1080 && facts.isUpright, "\(facts)")
    try expect(abs(facts.framesPerSecond - 30) < 0.5 && abs(facts.seconds - 30) < 0.2, "\(facts)")
    try expect(facts.audioCodec == "aac " && facts.audioChannels == 2 && facts.audioTracks == 1, "\(facts)")
    try expect(facts.isFastStart, "the MP4's index isn't at the front")
    try expect(facts.transferFunction == "ITU_R_709_2", "the colour isn't Rec. 709: \(facts.transferFunction)")
    try expect(log.progress.count >= 5, "only \(log.progress.count) progress reports for a long clip")
    // An encode on the main actor would hold it for the seconds the encode takes.
    try expect(heartbeat.longestGap < .seconds(1), "the main actor was held for \(heartbeat.longestGap)")
    try expect(names(in: clip.deletingLastPathComponent()) == ["clip (Discord).mp4", "clip.mov"], "\(names(in: clip.deletingLastPathComponent()))")
}))

scenarios.append(("Instagram and Email on videos", {
    let files = try stage("presets-video", ["uhd.mov", "short.mov"])
    let instagram = try preset("instagram"), email = try preset("email")
    let insta = try await compressOne(files[0], instagram.settings, label: instagram.name)
    try expect(insta.url.lastPathComponent == "uhd (Instagram).mp4", insta.url.lastPathComponent)
    var facts = try await Inspect.video(insta.url)
    try expect(facts.videoCodec == "avc1" && facts.width == 1920 && facts.height == 1080, "4K onto Instagram should be 1080p H.264: \(facts)")
    // Quality 4 at 1080p and 30 fps is 9 Mbit/s.
    try expect(facts.videoBitsPerSecond > 7_500_000 && facts.videoBitsPerSecond < 10_500_000, "Instagram's bitrate is \(Int(facts.videoBitsPerSecond))")
    let mail = try await compressOne(files[1], email.settings, label: email.name)
    try expect(mail.url.lastPathComponent == "short (Email).mp4" && mail.bytes <= 15_000_000, "\(mail)")
    facts = try await Inspect.video(mail.url)
    try expect(facts.videoCodec == "avc1" && facts.height == 1080 && facts.audioChannels == 2, "\(facts)")
    try expect(mail.bytes < mail.originalBytes, "Email made the clip bigger")
    // A 15 MB limit that bites: the best quality alone would be about 50 MB for 30 s.
    let clip = try stage("email-limit", ["clip.mov"])[0]
    var tight = email.settings
    tight.video.quality = 5
    let limited = try await compressOne(clip, tight, label: email.name)
    try expect(limited.bytes <= 15_000_000 && limited.bytes > 12_000_000, "\(megabytes(limited.bytes)) for a 15 MB limit")
}))

scenarios.append(("presets on photos", {
    let files = try stage("presets-photo", ["phone.heic", "phone.jpg"])
    let source = Inspect.corners(try Inspect.picture(files[0]), side: 64)
    // Instagram caps the width instead of the longest side: 1080 × 1440.
    for (id, longest) in [("discord", 4032), ("instagram", 1440), ("email", 2048)] {
        let chosen = try preset(id)
        let file = try await compressOne(files[0], chosen.settings, label: chosen.name)
        try expect(file.url.lastPathComponent == "phone (\(chosen.name)).jpg", file.url.lastPathComponent)
        let facts = try Inspect.photo(file.url)
        // The fixture is stored on its side: upright, it's 3024 × 4032.
        try expect(facts.type == "public.jpeg" && facts.height == longest && facts.width == longest * 3 / 4 && facts.orientation == 1, "\(id): \(facts)")
        try expect(!facts.hasLocation && facts.city == nil, "\(id) kept the location")
        try expect(facts.captureDate == Fixtures.captureDate && facts.cameraModel == "Synthetic Camera", "\(id) lost the capture date or the camera: \(facts)")
        try expect(facts.profileName == "Display P3", "\(id) lost the colour profile: \(String(describing: facts.profileName))")
        if let limit = chosen.settings.photo.sizeLimit.bytes { try expect(file.bytes <= limit, "\(id): \(file.bytes) bytes") }
        let corners = Inspect.corners(try Inspect.picture(file.url), side: 64)
        try expect(zip(source, corners).allSatisfy { abs($0 - $1) < 12 }, "\(id) turned the picture: \(corners) against \(source)")
    }
    // A width cap on every shape: only the width counts, and nothing is enlarged.
    let instagram = try preset("instagram").settings.photo
    for (width, height, expected) in [(3024, 4032, (1080, 1440)), (4032, 3024, (1080, 810)), (4000, 5000, (1080, 1350)), (2999, 4032, (1080, 1452)),
                                      (1290, 2796, (1080, 2341)), (1080, 1920, (1080, 1920)), (800, 6000, (800, 6000)), (1, 1, (1, 1))] {
        let size = PhotoCompressor.outputSize(width: width, height: height, settings: instagram)
        try expect(size == expected, "\(width) × \(height) onto Instagram: \(size), not \(expected)")
    }
    var both = instagram
    both.longestSide = .px720
    try expect(PhotoCompressor.outputSize(width: 3024, height: 4032, settings: both) == (540, 720), "the tighter of the two caps wins")
    let portrait = MediaInfo(url: files[0], kind: .image, bytes: 9_000_000, pixelWidth: 3024, pixelHeight: 4032)
    let landscape = MediaInfo(url: files[0], kind: .image, bytes: 9_000_000, pixelWidth: 4032, pixelHeight: 3024)
    let settings = try preset("instagram").settings
    try expect(compressor.estimatedBytes(for: portrait, settings: settings) > compressor.estimatedBytes(for: landscape, settings: settings),
               "an upright photo keeps more pixels, so it's estimated bigger")
    let email = try preset("email")
    let jpeg = try await compressOne(files[1], email.settings, label: email.name)
    try expect(jpeg.url.lastPathComponent == "phone (Email) 2.jpg", "the HEIC's result has the name, so the JPEG's gets a 2: \(jpeg.url.lastPathComponent)")
    try expect(jpeg.bytes < jpeg.originalBytes, "Email made the JPEG bigger")
}))

scenarios.append(("a video that already fits is left alone", {
    let discord = try preset("discord").settings
    let fitting = ["fits.mp4", "fits-silent.mp4"]
    let others = ["not-fast.mp4", "not-1440.mp4", "not-hevc.mp4", "not-turned.mp4", "not-two-sounds.mp4", "not-placeless.mp4", "not-mp4.mov"]
    let files = try stage("fits", fitting + others)
    let folder = files[0].deletingLastPathComponent()
    func fits(_ url: URL, _ settings: VideoSettings = discord.video, bytes: Int64? = nil) async -> Bool {
        await AlreadyFits.check(url, bytes: bytes ?? Inspect.fileSize(url), settings: settings)
    }
    for url in files {
        try expect(await fits(url) == fitting.contains(url.lastPathComponent), "\(url.lastPathComponent) was judged wrong")
    }
    // The fixture does say where it was shot, so it's the place that kept it out.
    try expect(try await Inspect.video(files[7]).hasLocation, "the fixture has no location")

    // Files that only look the part: QuickTime under an MP4's name, one cut short, one that isn't
    // a video, and the older ways to write a place, down to a stray box at the end.
    func altered(_ name: String, _ change: (inout Data) -> Void) throws -> URL {
        var data = try Data(contentsOf: files[0])
        change(&data)
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }
    func box(_ type: [UInt8], _ content: String) -> Data {
        let body = Data(content.utf8)
        return Data([0, 0, UInt8((body.count + 8) >> 8), UInt8((body.count + 8) & 0xFF)] + type) + body
    }
    let renamed = folder.appending(path: "renamed.mp4")
    try FileManager.default.copyItem(at: files[8], to: renamed)
    try expect(!(await fits(renamed)), "a QuickTime movie called .mp4 passed for one")
    try expect(!(await fits(try altered("short.mp4") { $0.removeLast(1000) })), "a file cut short passed")
    try expect(!(await fits(try altered("text.mp4") { $0 = Data("Not a video, whatever its name says.".utf8) })), "a text file passed")
    try expect(!(await fits(try altered("empty.mp4") { $0 = Data() })), "an empty file passed")
    try expect(!(await fits(try altered("xyz.mp4") { $0 += box([0xA9, 0x78, 0x79, 0x7A], "+48.8584+002.2945/") })) , "a ©xyz box passed")
    try expect(!(await fits(try altered("xmp.mp4") { $0 += box(Array("uuid".utf8), "<exif:GPSLatitude>48,51.5N</exif:GPSLatitude>") })), "GPS in XMP passed")
    try expect(await fits(try altered("free.mp4") { $0 += box(Array("free".utf8), "nothing to see") }), "a harmless box kept it out")

    // The settings have their say too.
    try expect(await fits(files[0], bytes: 20_000_000), "exactly the limit is still within it")
    try expect(!(await fits(files[0], bytes: 20_000_001)), "a byte over the limit passed")
    for (what, change) in [("no size limit", { $0.sizeLimit = .none }), ("HEVC", { $0.codec = .hevc }), ("mono", { $0.audio = .mono }), ("no sound", { $0.audio = .remove }),
                           ("a lower quality", { $0.quality = 2 }), ("720p", { $0.resolution = .p720 }), ("24 fps", { $0.frameRate = .fps24 })] as [(String, (inout VideoSettings) -> Void)] {
        var settings = discord.video
        change(&settings)
        try expect(!(await fits(files[0], settings)), "\(what) should have it compressed")
    }
    var free = discord.video
    free.resolution = .original
    free.frameRate = .original
    for url in files[2...3] { try expect(await fits(url, free), "without caps, \(url.lastPathComponent) fits as it is") }

    // A run: the original is the result, and nothing is made.
    let before = names(in: folder), hash = try Inspect.sha256(files[0])
    var log = EventLog()
    var result = try await run([files[0]], discord, label: "Discord", keepsWhatFits: true, log: log).get()
    try expect(result == CompressResult(files: [CompressedFile(url: files[0], bytes: Inspect.fileSize(files[0]), originalBytes: Inspect.fileSize(files[0]), isOriginal: true)], folder: nil), "\(result)")
    try expect(result.keptCount == 1 && log.events == [.progress(1)], "\(log.events)")
    try expect(names(in: folder) == before, "a run with nothing to do made \(names(in: folder))")
    // Custom… compresses it all the same, and so does a preset that has no size limit.
    result = try await run([files[0]], discord, label: "Custom").get()
    try expect(result.keptCount == 0 && result.files[0].url.lastPathComponent == "fits (Custom).mp4", "\(result)")
    result = try await run([files[0]], try preset("instagram").settings, label: "Instagram", keepsWhatFits: true).get()
    try expect(result.keptCount == 0 && result.files[0].url.lastPathComponent == "fits (Instagram).mp4", "\(result)")

    // Among others: the originals stay where they are, one made file lands next to its own
    // original, and two get a folder. In the order they were dropped.
    log = EventLog()
    result = try await run([files[0], files[4], files[1]], discord, label: "Discord", keepsWhatFits: true, log: log).get()
    try expect(result.files.map(\.url.lastPathComponent) == ["fits.mp4", "not-hevc (Discord).mp4", "fits-silent.mp4"], "\(result)")
    try expect(result.folder == nil && result.files.map(\.isOriginal) == [true, false, true], "\(result)")
    try expectOrderly(log, names: ["not-hevc.mp4"])
    let date = Date()
    result = try await run([files[4], files[0], files[8]], discord, label: "Discord", date: date, keepsWhatFits: true).get()
    let dated = try require(result.folder, "a folder for two results")
    try expect(names(in: dated) == ["not-hevc (Discord).mp4", "not-mp4 (Discord).mp4"], "the folder has \(names(in: dated))")
    try expect(result.files[1].url == files[0] && result.files[1].isOriginal, "\(result)")

    // A run that fails takes back what it made, and never an original.
    let broken = folder.appending(path: "broken.mov")
    try Data("Not a video.".utf8).write(to: broken)
    let settled = names(in: folder)
    let failure = await run([files[0], files[4], files[1], broken], discord, label: "Discord", keepsWhatFits: true)
    guard case .failure(CompressFailure.unreadable(name: "broken.mov")) = failure else { throw Failure(description: "expected .unreadable, got \(failure)") }
    try expect(names(in: folder) == settled, "after the failure the folder has \(names(in: folder)), not \(settled)")
    try expect(try Inspect.sha256(files[0]) == hash, "the original changed")
}))

scenarios.append(("Custom: codecs and resolutions", {
    let files = try stage("custom-video", ["short.mov", "uhd.mov", "small.mp4"])
    var file = try await compressOne(files[0], videoSettings(VideoSettings(resolution: .p720, codec: .hevc)))
    try expect(file.url.lastPathComponent == "short (Custom).mp4", file.url.lastPathComponent)
    var facts = try await Inspect.video(file.url)
    try expect(facts.videoCodec == "hvc1" && facts.width == 1280 && facts.height == 720, "HEVC 720p: \(facts)")
    let hevcBytes = file.bytes
    file = try await compressOne(files[0], videoSettings(VideoSettings(resolution: .p720, codec: .h264)))
    try expect(Double(hevcBytes) < Double(file.bytes) * 0.75, "HEVC (\(hevcBytes)) isn't clearly smaller than H.264 (\(file.bytes))")
    file = try await compressOne(files[0], videoSettings(VideoSettings(resolution: .p480, quality: 1)))
    facts = try await Inspect.video(file.url)
    try expect(facts.width == 854 && facts.height == 480, "480p: \(facts)")
    let smaller = file.bytes
    file = try await compressOne(files[0], videoSettings(VideoSettings(resolution: .p480, quality: 5)))
    try expect(file.bytes > smaller * 3, "quality 5 (\(file.bytes)) should be several times quality 1 (\(smaller))")

    file = try await compressOne(files[1], videoSettings(VideoSettings(resolution: .original, codec: .hevc)))
    facts = try await Inspect.video(file.url)
    try expect(facts.videoCodec == "hvc1" && facts.width == 3840 && facts.height == 2160, "Original of 4K: \(facts)")
    file = try await compressOne(files[1], videoSettings(VideoSettings(resolution: .p2160, codec: .h264)))
    facts = try await Inspect.video(file.url)
    try expect(facts.videoCodec == "avc1" && facts.width == 3840 && facts.height == 2160, "2160p H.264: \(facts)")

    // HEVC on a clip long enough for the encoder to settle, for the estimates.
    let mid = try stage("custom-video-hevc", ["mid.mov"])[0]
    file = try await compressOne(mid, videoSettings(VideoSettings(codec: .hevc)))
    try expect(try await Inspect.video(file.url).videoCodec == "hvc1", "HEVC")
    file = try await compressOne(mid, videoSettings(VideoSettings(resolution: .p720, codec: .hevc, audio: .mono)))
    try expect(try await Inspect.video(file.url).height == 720, "HEVC 720p")

    // Never enlarged: a 360p clip stays 360p whatever the cap.
    for resolution in [VideoSettings.Resolution.p2160, .p1080, .original] {
        file = try await compressOne(files[2], videoSettings(VideoSettings(resolution: resolution)))
        facts = try await Inspect.video(file.url)
        try expect(facts.width == 640 && facts.height == 360, "a 640 × 360 clip at \(resolution.label) came out \(facts.width) × \(facts.height)")
        try expect(file.bytes <= file.originalBytes, "the copy of a small clip is bigger than the clip: \(file)")
    }
}))

scenarios.append(("Custom: frame rates", {
    let files = try stage("frame-rates", ["sixty.mov", "short.mov"])
    for (setting, expected) in [(VideoSettings.FrameRate.original, 60.0), (.fps60, 60), (.fps30, 30), (.fps24, 24)] {
        let file = try await compressOne(files[0], videoSettings(VideoSettings(frameRate: setting)))
        let times = try await Inspect.frameTimes(file.url)
        let rate = Double(times.count) / 3
        try expect(abs(rate - expected) < 0.7, "60 fps at \(setting.label) came out at \(rate) fps")
        try expect(abs(try await Inspect.video(file.url).seconds - 3) < 0.1, "the clip's length changed")
    }
    // Never raised: 30 fps stays 30 under a 60 fps cap.
    let file = try await compressOne(files[1], videoSettings(VideoSettings(frameRate: .fps60)))
    let times = try await Inspect.frameTimes(file.url)
    try expect(times.count == 120, "a 30 fps clip under a 60 fps cap has \(times.count) frames in 4 s")
}))

scenarios.append(("Custom: audio", {
    let files = try stage("audio", ["short.mov", "silent.mov", "mono.mov"])
    var facts = try await Inspect.video(try await compressOne(files[0], videoSettings(VideoSettings(audio: .keep))).url)
    try expect(facts.audioCodec == "aac " && facts.audioChannels == 2 && facts.audioSampleRate == 48_000, "Keep: \(facts)")
    try expect(facts.audioBitsPerSecond > 90_000 && facts.audioBitsPerSecond < 150_000, "stereo AAC at \(Int(facts.audioBitsPerSecond)) bit/s")
    facts = try await Inspect.video(try await compressOne(files[0], videoSettings(VideoSettings(audio: .mono))).url)
    try expect(facts.audioChannels == 1 && facts.audioTracks == 1, "Mono: \(facts)")
    facts = try await Inspect.video(try await compressOne(files[0], videoSettings(VideoSettings(audio: .remove))).url)
    try expect(facts.audioTracks == 0 && facts.videoCodec == "avc1", "Remove: \(facts)")
    facts = try await Inspect.video(try await compressOne(files[1], videoSettings(VideoSettings(audio: .keep))).url)
    try expect(facts.audioTracks == 0, "a silent clip grew an audio track: \(facts)")
    facts = try await Inspect.video(try await compressOne(files[2], videoSettings(VideoSettings(audio: .keep))).url)
    try expect(facts.audioChannels == 1, "a mono clip kept as \(facts.audioChannels) channels")
}))

scenarios.append(("which sound is kept, and which metadata", {
    let files = try stage("tracks", ["phone.mov", "two-tracks.mov", "short.mov"])
    let source = try await Inspect.video(files[0])
    try expect(source.audioTracks == 2 && source.hasLocation && source.creationDate != nil, "the fixture isn't what the test needs: \(source)")
    let plain = try await Inspect.loudness(files[2])

    // An alternate track (the spatial mix beside an iPhone clip's stereo) doesn't play, so it
    // isn't mixed in: the copy is as loud as the track that plays.
    var file = try await compressOne(files[0], videoSettings(VideoSettings()))
    var facts = try await Inspect.video(file.url)
    var loudness = try await Inspect.loudness(file.url)
    try expect(facts.audioTracks == 1 && facts.audioChannels == 2, "\(facts)")
    try expect(abs(loudness - plain) < plain * 0.25, "the alternate track was mixed in: loudness \(loudness) against \(plain)")
    // When it was shot stays; where it was shot goes.
    try expect(facts.creationDate == source.creationDate, "the capture date is \(String(describing: facts.creationDate)), was \(String(describing: source.creationDate))")
    try expect(!facts.hasLocation, "the copy still says where it was shot")
    let bytes = try Data(contentsOf: file.url)
    try expect(bytes.range(of: Data("+48.8584".utf8)) == nil, "the place is still somewhere in the file")

    // Two tracks that play together are both in the copy, as one.
    file = try await compressOne(files[1], videoSettings(VideoSettings()))
    facts = try await Inspect.video(file.url)
    loudness = try await Inspect.loudness(file.url)
    try expect(facts.audioTracks == 1, "\(facts)")
    try expect(loudness > plain * 1.5, "the second track is missing from the mix: loudness \(loudness) against \(plain)")
    // A file without that metadata still has the date in its header, and the copy takes it over
    // rather than saying it was shot when it was compressed.
    let headerDate = try require(try await Inspect.video(files[2]).creationDate, "the fixture's own date")
    let copied = try await Inspect.video(try await compressOne(files[2], videoSettings(VideoSettings())).url).creationDate
    try expect(copied.map { abs($0.timeIntervalSince(headerDate)) < 1 } ?? false, "the copy is dated \(String(describing: copied)), the original \(headerDate)")
}))

scenarios.append(("a size limit lowers the resolution, then refuses", {
    let files = try stage("limits", ["mid.mov", "clip.mov"])
    // 10 s in 1 MB is about 750 kbit/s: too thin for 1080p, enough for 720p.
    var file = try await compressOne(files[0], videoSettings(VideoSettings(sizeLimit: .megabytes(1))))
    var facts = try await Inspect.video(file.url)
    try expect(file.bytes <= 1_000_000 && file.bytes > 750_000, "\(file.bytes) bytes for a 1 MB limit")
    try expect(facts.height == 720 && facts.width == 1280, "10 s in 1 MB should be 720p: \(facts.width) × \(facts.height)")
    // 30 s in 2 MB: 540p.
    file = try await compressOne(files[1], videoSettings(VideoSettings(sizeLimit: .megabytes(2))))
    facts = try await Inspect.video(file.url)
    try expect(file.bytes <= 2_000_000 && file.bytes > 1_500_000, "\(file.bytes) bytes for a 2 MB limit")
    try expect(facts.height == 540 && facts.audioChannels == 2, "30 s in 2 MB should be 540p: \(facts.width) × \(facts.height)")
    // The limit also holds without audio, and in HEVC.
    file = try await compressOne(files[0], videoSettings(VideoSettings(sizeLimit: .megabytes(1), codec: .hevc, audio: .remove)))
    try expect(file.bytes <= 1_000_000, "\(file.bytes) bytes of HEVC for a 1 MB limit")

    // An encode that comes out over the limit is done again, lower. The hardware encoder keeps to
    // its bitrate too well to show that, so the first try is made to aim a quarter too high.
    let overshooting = MediaCompressor(tuning: CompressTuning(makeScratch: scratchWatch.make(for:), firstBudgetScale: 1.25))
    let retryLog = EventLog()
    let retried = try await run([files[0]], videoSettings(VideoSettings(sizeLimit: .megabytes(1))), label: "Retry", log: retryLog, with: overshooting).get()
    try expect(retried.files[0].bytes <= 1_000_000 && retried.files[0].bytes > 750_000, "the second try gave \(retried.files[0].bytes) bytes for a 1 MB limit")
    try expect(retried.files[0].bytes == Inspect.fileSize(retried.files[0].url), "the second try's size is misreported")
    try expectOrderly(retryLog, names: ["mid.mov"])
    // The first try fills the bar to 97 % of the file; the second only has the sliver after it.
    try expect(retryLog.progress.filter { $0 > 0.97 && $0 < 1 }.count >= 1, "the second try reported no progress of its own: \(retryLog.progress.suffix(5))")
    try expect(scratchWatch.remaining.isEmpty, "the first try's file is still in the scratch folder")
    try FileManager.default.removeItem(at: retried.files[0].url)

    // 30 s in 1 MB is under the floor: refused before anything is encoded, and nothing is left.
    let log = EventLog()
    let result = await run([files[1]], videoSettings(VideoSettings(sizeLimit: .megabytes(1))), log: log)
    guard case .failure(CompressFailure.wontFit(let name, let limit, let best)) = result else {
        throw Failure(description: "expected .wontFit, got \(result)")
    }
    try expect(name == "clip.mov" && limit == 1_000_000 && best > limit, "wontFit(\(name), \(limit), \(best))")
    try expect(log.events == [.reading(name: "clip.mov")], "it encoded before seeing that 30 s can't fit 1 MB: \(log.events)")
    try expect(names(in: files[0].deletingLastPathComponent()) == ["clip (Custom).mp4", "clip.mov", "mid (Custom) 2.mp4", "mid (Custom).mp4", "mid.mov"],
               "after the refusal: \(names(in: files[0].deletingLastPathComponent()))")
}))

scenarios.append(("portrait stays portrait", {
    let clip = try stage("portrait", ["portrait.mov"])[0]
    let source = Inspect.corners(try await Inspect.frame(clip, at: 1), side: 64)
    var file = try await compressOne(clip, videoSettings(VideoSettings()))
    var facts = try await Inspect.video(file.url)
    try expect(facts.width == 1080 && facts.height == 1920 && facts.isUpright, "a portrait 1080p clip came out \(facts.width) × \(facts.height), upright: \(facts.isUpright)")
    var corners = Inspect.corners(try await Inspect.frame(file.url, at: 1), side: 64)
    try expect(zip(source, corners).allSatisfy { abs($0 - $1) < 16 }, "the picture was turned: \(corners) against \(source)")
    file = try await compressOne(clip, videoSettings(VideoSettings(resolution: .p720, codec: .hevc)))
    facts = try await Inspect.video(file.url)
    try expect(facts.width == 720 && facts.height == 1280, "720p of a portrait clip caps its width: \(facts.width) × \(facts.height)")
    corners = Inspect.corners(try await Inspect.frame(file.url, at: 1), side: 64)
    try expect(zip(source, corners).allSatisfy { abs($0 - $1) < 16 }, "the 720p picture was turned: \(corners) against \(source)")
}))

scenarios.append(("HDR: tone mapped for H.264, kept for HEVC", {
    let clip = try stage("hdr", ["hdr.mov"])[0]
    let source = try await Inspect.frame(clip, at: 1)
    var file = try await compressOne(clip, videoSettings(VideoSettings()))
    var facts = try await Inspect.video(file.url)
    try expect(facts.videoCodec == "avc1" && facts.transferFunction == "ITU_R_709_2" && facts.colorPrimaries == "ITU_R_709_2" && facts.bitsPerComponent == 8,
               "HDR as H.264 should be 8-bit Rec. 709: \(facts)")
    // Tone mapped, not reinterpreted: a player shows about the same picture.
    let mapped = try await Inspect.frame(file.url, at: 1)
    let difference = zip(source, mapped).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(source.count)
    try expect(difference < 25, "the SDR copy looks different from the HDR original: mean difference \(difference)")
    file = try await compressOne(clip, videoSettings(VideoSettings(codec: .hevc)))
    facts = try await Inspect.video(file.url)
    try expect(facts.videoCodec == "hvc1" && facts.transferFunction == "ITU_R_2100_HLG" && facts.bitsPerComponent == 10, "HDR as HEVC should stay 10-bit HLG: \(facts)")

    // The same for HDR10's curve.
    let hdr10 = try stage("hdr10", ["hdr10.mov"])[0]
    try expect(try await Inspect.video(hdr10).transferFunction == "SMPTE_ST_2084_PQ", "the fixture isn't PQ")
    facts = try await Inspect.video(try await compressOne(hdr10, videoSettings(VideoSettings())).url)
    try expect(facts.transferFunction == "ITU_R_709_2" && facts.bitsPerComponent == 8, "PQ as H.264 should be 8-bit Rec. 709: \(facts)")
    facts = try await Inspect.video(try await compressOne(hdr10, videoSettings(VideoSettings(codec: .hevc))).url)
    try expect(facts.transferFunction == "SMPTE_ST_2084_PQ" && facts.bitsPerComponent == 10, "PQ as HEVC should stay 10-bit PQ: \(facts)")
}))

scenarios.append(("odd sizes, variable timing and very short clips", {
    let files = try stage("edges", ["odd.mov", "vfr.mov", "blink.mov", "still.mov"])
    var facts = try await Inspect.video(try await compressOne(files[0], videoSettings(VideoSettings(resolution: .original))).url)
    try expect(facts.width == 640 && facts.height == 360, "641 × 361 should come out even: \(facts.width) × \(facts.height)")

    let file = try await compressOne(files[1], videoSettings(VideoSettings()))
    let before = try await Inspect.frameTimes(files[1]), after = try await Inspect.frameTimes(file.url)
    try expect(before.count == after.count, "\(before.count) frames went in, \(after.count) came out")
    let drift = zip(before, after).map { abs(($0 - before[0]) - ($1 - after[0])) }.max() ?? 0
    try expect(drift < 0.002, "the frames' times moved by up to \(drift) s")
    let gaps = zip(after.dropFirst(), after).map { $0 - $1 }
    try expect((gaps.max() ?? 0) > (gaps.min() ?? 0) * 1.5, "the variable timing was evened out")

    facts = try await Inspect.video(try await compressOne(files[2], videoSettings(VideoSettings())).url)
    try expect(facts.videoCodec == "avc1" && facts.seconds > 0.1 && facts.seconds < 0.4, "a 0.2 s clip: \(facts)")
    facts = try await Inspect.video(try await compressOne(files[3], try preset("discord").settings, label: "Discord").url)
    try expect(facts.videoCodec == "avc1" && facts.width == 1280, "a one-frame clip: \(facts)")
}))

scenarios.append(("Custom: photo formats, sizes and quality", {
    let files = try stage("photo-formats", ["phone.jpg", "shot.png", "little.jpg", "phone.heic"])
    var sizes: [Int64] = []
    for quality in [1, 3, 5] {
        let file = try await compressOne(files[0], photoSettings(PhotoSettings(quality: quality)))
        let facts = try Inspect.photo(file.url)
        try expect(facts.type == "public.jpeg" && facts.width == 1536 && facts.height == 2048, "JPEG at 2048 px: \(facts)")
        sizes.append(file.bytes)
    }
    try expect(sizes[0] < sizes[1] && sizes[1] < sizes[2], "quality 1, 3 and 5 gave \(sizes)")

    var file = try await compressOne(files[0], photoSettings(PhotoSettings(format: .heic)))
    var facts = try Inspect.photo(file.url)
    try expect(file.url.pathExtension == "heic" && facts.type == "public.heic" && facts.height == 2048 && facts.orientation == 1, "HEIC: \(facts)")
    try expect(file.bytes < sizes[1], "HEIC (\(file.bytes)) isn't smaller than JPEG (\(sizes[1])) at the same quality")
    file = try await compressOne(files[0], photoSettings(PhotoSettings(longestSide: .px720, format: .png)))
    facts = try Inspect.photo(file.url)
    try expect(file.url.pathExtension == "png" && facts.type == "public.png" && facts.height == 720 && facts.width == 540 && !facts.hasAlpha, "PNG: \(facts)")
    try expect(facts.captureDate == Fixtures.captureDate, "the PNG lost the capture date")
    file = try await compressOne(files[0], photoSettings(PhotoSettings(longestSide: .original, quality: 5)))
    facts = try Inspect.photo(file.url)
    try expect(facts.width == 3024 && facts.height == 4032, "Original: \(facts)")
    try expect(file.bytes <= file.originalBytes, "a JPEG of a JPEG at the same size grew: \(file)")
    file = try await compressOne(files[0], photoSettings(PhotoSettings(longestSide: .px4096)))
    try expect(try Inspect.photo(file.url).height == 4032, "4096 px must not enlarge a 4032 px photo")

    // Transparency: JPEG has none, so it goes on white; PNG keeps it.
    file = try await compressOne(files[1], photoSettings(PhotoSettings(format: .jpeg)))
    let flattened = try Inspect.picture(file.url)
    try expect(flattened[64 * 19 + 32] > 240, "the transparent hole should be white in a JPEG, it's \(flattened[64 * 19 + 32])")
    file = try await compressOne(files[1], photoSettings(PhotoSettings(longestSide: .px1080, format: .png)))
    facts = try Inspect.photo(file.url)
    try expect(facts.hasAlpha && facts.width == 1080 && facts.height == 675, "PNG of a PNG: \(facts)")

    // Never enlarged.
    for side in PhotoSettings.LongestSide.choices where (side.pixels ?? 9999) > 800 {
        file = try await compressOne(files[2], photoSettings(PhotoSettings(longestSide: side)))
        facts = try Inspect.photo(file.url)
        try expect(facts.width == 800 && facts.height == 600, "an 800 × 600 photo at \(side.label) came out \(facts.width) × \(facts.height)")
    }
    file = try await compressOne(files[3], photoSettings(PhotoSettings(longestSide: .original, format: .heic, quality: 5)))
    try expect(file.bytes <= file.originalBytes, "a HEIC of a HEIC at the same size grew: \(file)")
}))

scenarios.append(("location: gone unless it's kept", {
    let files = try stage("location", ["phone.jpg", "phone.heic"])
    for source in files {
        try expect(try Inspect.photo(source).hasLocation, "the fixture has no location to lose")
        for format in PhotoSettings.Format.allCases {
            var file = try await compressOne(source, photoSettings(PhotoSettings(format: format, keepLocation: false)))
            var facts = try Inspect.photo(file.url)
            try expect(!facts.hasLocation && facts.city == nil, "\(source.lastPathComponent) as \(format.label) still says where it was taken")
            try expect(facts.captureDate == Fixtures.captureDate, "\(format.label) lost the capture date")
            // The place isn't hiding anywhere else in the file either.
            let bytes = try Data(contentsOf: file.url)
            try expect(bytes.range(of: Data("Paris".utf8)) == nil, "\(format.label) still has the city's name in it")
            file = try await compressOne(source, photoSettings(PhotoSettings(format: format, keepLocation: true)))
            facts = try Inspect.photo(file.url)
            try expect(facts.hasLocation, "\(source.lastPathComponent) as \(format.label) lost its location though it was to be kept")
        }
    }
}))

scenarios.append(("converting photos", {
    let files = try stage("convert-photos", ["phone.heic", "phone.jpg", "shot.png", "scan.tiff", "web.jpg", "little.jpg"])
    let folder = files[0].deletingLastPathComponent()

    // HEIC to JPG: the whole picture, upright, in its own colours, with its date and without its place.
    var file = try await convertOne(files[0], to: .jpg)
    var facts = try Inspect.photo(file.url)
    try expect(file.url.lastPathComponent == "phone 2.jpg", "there was a phone.jpg already, so this one gets a 2: \(file.url.lastPathComponent)")
    try expect(facts.type == "public.jpeg" && facts.width == 3024 && facts.height == 4032 && facts.orientation == 1, "HEIC to JPG: \(facts)")
    try expect(facts.captureDate == Fixtures.captureDate && !facts.hasLocation && facts.city == nil && facts.profileName == "Display P3", "HEIC to JPG: \(facts)")
    let source = Inspect.corners(try Inspect.picture(files[0]), side: 64), corners = Inspect.corners(try Inspect.picture(file.url), side: 64)
    try expect(zip(source, corners).allSatisfy { abs($0 - $1) < 8 }, "the JPG looks different: \(corners) against \(source)")

    // JPG to HEIC comes out smaller, which is what it's for.
    file = try await convertOne(files[1], to: .heic)
    facts = try Inspect.photo(file.url)
    try expect(file.url.lastPathComponent == "phone 2.heic" && facts.type == "public.heic" && facts.height == 4032 && !facts.hasLocation, "JPG to HEIC: \(facts)")
    try expect(file.bytes < file.originalBytes, "the HEIC is bigger than its JPG: \(file)")

    // PNG loses nothing: every pixel of a scan is as it was.
    file = try await convertOne(files[3], to: .png)
    facts = try Inspect.photo(file.url)
    try expect(file.url.lastPathComponent == "scan.png" && facts.type == "public.png" && !facts.hasLocation, "TIFF to PNG: \(facts)")
    try expect(try Inspect.pixels(file.url) == Inspect.pixels(files[3]), "the PNG's pixels aren't the scan's")
    // Transparency goes on white in a JPG and stays in a HEIC.
    file = try await convertOne(files[2], to: .jpg)
    try expect(try Inspect.picture(file.url)[64 * 19 + 32] > 240 && file.url.lastPathComponent == "shot.jpg", "PNG to JPG: \(file)")
    try expect(try Inspect.photo(try await convertOne(files[2], to: .heic).url).hasAlpha, "PNG to HEIC lost its transparency")

    // Among others: a JPG that's fine stays where it is; one that says where it was taken, and a
    // HEIC that's only called .jpg, are made again.
    let mislabelled = folder.appending(path: "mislabelled.jpg")
    try FileManager.default.copyItem(at: files[0], to: mislabelled)
    let settings = Conversion.jpg.settings
    try expect(await AlreadyFits.isConverted(files[4], settings: settings), "web.jpg is a JPG")
    for url in [files[0], files[2], files[5], mislabelled] {
        try expect(await !AlreadyFits.isConverted(url, settings: settings), "\(url.lastPathComponent) was taken for a finished JPG")
    }
    let before = try [files[0], files[4], files[5], mislabelled].map(Inspect.sha256)
    let result = try await convert([files[0], files[4], files[5], mislabelled], to: .jpg).get()
    let dated = try require(result.folder, "a folder for three results")
    try expect(names(in: dated) == ["little.jpg", "mislabelled.jpg", "phone.jpg"], "the folder has \(names(in: dated))")
    try expect(result.files.map(\.isOriginal) == [false, true, false, false] && result.files[1].url == files[4], "\(result)")
    for name in names(in: dated) {
        facts = try Inspect.photo(dated.appending(path: name))
        try expect(facts.type == "public.jpeg" && !facts.hasLocation && facts.city == nil, "\(name): \(facts)")
    }
    try expect(try [files[0], files[4], files[5], mislabelled].map(Inspect.sha256) == before, "an original changed")
    // One to make goes next to its original, however many were fine.
    let one = try await convert([files[4], files[2]], to: .jpg).get()
    try expect(one.folder == nil && one.files.map(\.url.lastPathComponent) == ["web.jpg", "shot 2.jpg"], "\(one)")
}))

scenarios.append(("notes among a video's frames", {
    // A part's length, then what it is: 6 for notes, 5 for the picture. In a note: type, size, bytes.
    func frame(_ parts: [UInt8]...) -> Data { Data(parts.flatMap { [0, 0, 0, UInt8($0.count)] + $0 }) }
    let picture: [UInt8] = [0x65, 1, 2, 3], place = [UInt8]("50.08 14.42 here".utf8)
    let x264: [UInt8] = [0xDC, 0x45, 0xE9, 0xBD, 0xE6, 0xD9, 0x48, 0xB7, 0x96, 0x2C, 0xD8, 0x20, 0xD9, 0x23, 0xEE, 0xEF]
    func has(_ data: Data) -> Bool { PictureNotes.areIn(data, lengthBytes: 4) }
    try expect(!has(frame(picture)) && !has(frame([9, 0xF0], picture)), "a frame without notes has some")
    try expect(!has(frame([6, 1, 2, 0xAA, 0xBB, 0x80], picture)), "a note about timing was taken for a camera's")
    try expect(has(frame([6, 5, 16] + place + [0x80], picture)), "a camera's note was missed")
    try expect(has(frame([9, 0xF0], [6, 1, 1, 0xAA, 5, 16] + place + [0x80], picture)), "a camera's note after another was missed")
    try expect(has(frame([6, 1, 4, 0, 0, 3, 1, 7, 5, 16] + place + [0x80], picture)), "a camera's note after a 3 that's only padding was missed")
    try expect(!has(frame([6, 5, 18] + x264 + [0x41, 0x42, 0x80], picture)), "x264's signature was taken for a camera's note")
    try expect(has(frame([6, 5, 200] + place)) && has(frame([6, 5, 16] + place + [0x80]).dropLast(5)) && has(Data([0, 0, 0, 0, 0])), "what can't be read was let through")
}))

scenarios.append(("converting videos", {
    let files = try stage("convert-videos", ["mid.mov", "portrait.mov", "phone.mov", "vfr.mov", "two-tracks.mov", "hdr.mov", "slim.mov", "odd.mov", "fits.mp4",
                                             "not-placeless.mp4", "silent.mov", "clip.mov"])
    let folder = files[0].deletingLastPathComponent()

    // H.264 in a MOV is only rewrapped: the very same picture and sound, in no time.
    var file = try await convertOne(files[0], to: .mp4)
    var facts = try await Inspect.video(file.url), source = try await Inspect.video(files[0])
    try expect(file.url.lastPathComponent == "mid.mp4" && facts.videoCodec == "avc1" && facts.audioCodec == "aac " && facts.isFastStart, "MOV to MP4: \(facts)")
    try expect(abs(file.bytes - file.originalBytes) < file.originalBytes / 50 && abs(facts.seconds - source.seconds) < 0.01, "a rewrapped video changed: \(facts)")
    try expect(try await Inspect.streams(file.url) == Inspect.streams(files[0]), "the picture or the sound was encoded again")
    try expect(try await Inspect.frameTimes(file.url) == Inspect.frameTimes(files[0]), "the frames' times moved")
    try expect(MP4Outline.isPlainAndPlaceless(file.url), "it isn't a plain MP4")

    // A clip that was filmed upright still plays upright, and one with uneven frames keeps them.
    file = try await convertOne(files[1], to: .mp4)
    facts = try await Inspect.video(file.url)
    try expect(facts.displayWidth == 1080 && facts.displayHeight == 1920, "portrait: \(facts)")
    let turned = try await Inspect.frame(file.url, at: 1)
    try expect(turned == (try await Inspect.frame(files[1], at: 1)), "the portrait clip looks different")
    file = try await convertOne(files[3], to: .mp4)
    let before = try await Inspect.frameTimes(files[3]), after = try await Inspect.frameTimes(file.url)
    try expect(before.count == after.count && zip(before, after).allSatisfy { abs($0 - $1) < 0.001 }, "the uneven frames moved")
    try expect(try await Inspect.video(try await convertOne(files[10], to: .mp4).url).audioTracks == 0, "a silent clip got a sound")

    // A phone's: when it was shot stays, where doesn't, and neither does the second sound.
    file = try await convertOne(files[2], to: .mp4)
    facts = try await Inspect.video(file.url)
    source = try await Inspect.video(files[2])
    try expect(source.hasLocation && source.audioTracks == 2, "the fixture isn't a phone's: \(source)")
    try expect(!facts.hasLocation && facts.audioTracks == 1 && facts.creationDate == source.creationDate && facts.creationDate != nil, "a phone's clip: \(facts)")
    file = try await convertOne(files[9], to: .mp4)
    try expect(file.url.lastPathComponent == "not-placeless 2.mp4" && MP4Outline.isPlainAndPlaceless(file.url), "an MP4 with a place: \(file)")

    // What an MP4 that plays everywhere can't hold is encoded, at its full size.
    for (index, size) in [(4, (640, 360)), (5, (1920, 1080)), (6, (1280, 720)), (7, (640, 360))] {
        facts = try await Inspect.video(try await convertOne(files[index], to: .mp4).url)
        try expect(facts.videoCodec == "avc1" && facts.transferFunction == "ITU_R_709_2" && facts.width == size.0 && facts.height == size.1 && facts.audioTracks == 1,
                   "\(files[index].lastPathComponent): \(facts)")
        // HEVC at 2 Mbit/s needs more than that as H.264.
        if index == 6 { try expect(facts.videoBitsPerSecond > 2_500_000, "slim.mov got \(facts.videoBitsPerSecond) bit/s") }
    }

    // With photos: each becomes what it should, and what's an MP4 already stays.
    let photo = try stage("convert-both", ["phone.heic"])[0]
    let result = try await convert([photo, files[8], files[2]], to: .jpgAndMP4).get()
    let dated = try require(result.folder, "a folder for two results")
    try expect(names(in: dated) == ["phone.jpg", "phone.mp4"] && result.files[1].isOriginal && result.files[1].url == files[8], "\(result)")

    // Cancelled while it's rewrapped: nothing is left, and the original is whole.
    let settled = names(in: folder), hash = try Inspect.sha256(files[11]), log = EventLog()
    let task = Task { await convert([files[11]], to: .mp4, log: log) }
    while log.readings.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
    task.cancel()
    let cancelled = await task.value
    guard case .failure(let error) = cancelled, error is CancellationError else { throw Failure(description: "expected CancellationError, got \(cancelled)") }
    try expect(names(in: folder) == settled && scratchWatch.remaining.isEmpty, "a cancelled conversion left \(names(in: folder))")
    try expect(try Inspect.sha256(files[11]) == hash, "the original changed")
}))

scenarios.append(("a photo's size limit", {
    let files = try stage("photo-limit", ["phone.jpg"])
    var settings = PhotoSettings(longestSide: .original, format: .jpeg, quality: 5, sizeLimit: .megabytes(1))
    let unlimited = try await compressOne(files[0], photoSettings(PhotoSettings(longestSide: .original, format: .jpeg, quality: 5)))
    try expect(unlimited.bytes > 1_000_000, "the fixture is too light to test a 1 MB limit: \(unlimited.bytes)")
    let file = try await compressOne(files[0], photoSettings(settings))
    try expect(file.bytes <= 1_000_000, "\(file.bytes) bytes for a 1 MB limit")
    try expect(try Inspect.photo(file.url).height >= 1024, "the photo was shrunk further than a 1 MB limit needs")
    settings.format = .png
    settings.longestSide = .px2048
    let png = try await compressOne(files[0], photoSettings(settings))
    try expect(png.bytes <= 1_000_000 && (try Inspect.photo(png.url).height) < 2048, "a PNG only fits by getting smaller: \(png)")
    let before = names(in: files[0].deletingLastPathComponent())
    settings.sizeLimit = .megabytes(0)
    let result = await run(files, photoSettings(settings))
    guard case .failure(CompressFailure.wontFit("phone.jpg", 0, let best)) = result, best > 0 else {
        throw Failure(description: "expected .wontFit, got \(result)")
    }
    try expect(names(in: files[0].deletingLastPathComponent()) == before, "a refused photo left something behind")
}))

scenarios.append(("the same file twice", {
    let clip = try stage("twice", ["small.mp4"])[0]
    let discord = try preset("discord")
    var found: [String] = []
    for _ in 0..<3 { found.append(try await compressOne(clip, discord.settings, label: discord.name).url.lastPathComponent) }
    try expect(found == ["small (Discord).mp4", "small (Discord) 2.mp4", "small (Discord) 3.mp4"], "\(found)")
    // A session runs once.
    let session = compressor.makeSession(for: CompressRequest(items: [clip], settings: discord.settings, label: "Once", date: Date()))
    _ = try await session.run { _ in }
    do {
        _ = try await session.run { _ in }
        throw Failure(description: "a session ran twice")
    } catch CompressFailure.failed {
    }
    try expect(names(in: clip.deletingLastPathComponent()).count == 5, "\(names(in: clip.deletingLastPathComponent()))")
    // Names with accents and with characters a URL has other plans for come through as they are.
    let folder = cases.appending(path: "twice/Natáčení #2 (léto) 100%?", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let awkward = folder.appending(path: "Záběr č. 7 #final 50%.v2.mp4")
    try FileManager.default.copyItem(at: clip, to: awkward)
    let named = try await compressOne(awkward, discord.settings, label: discord.name)
    try expect(named.url.lastPathComponent == "Záběr č. 7 #final 50%.v2 (Discord).mp4", named.url.lastPathComponent)
    try expect(names(in: folder) == ["Záběr č. 7 #final 50%.v2 (Discord).mp4", "Záběr č. 7 #final 50%.v2.mp4"], "\(names(in: folder))")
    // Nothing to do is done.
    let empty = try await run([], discord.settings).get()
    try expect(empty.files.isEmpty && empty.folder == nil, "\(empty)")
}))

scenarios.append(("several files go into a dated folder", {
    let first = try stage("several/a", ["short.mov", "phone.heic"])
    let second = try stage("several/b", ["phone.jpg", "small.mp4"])
    // Two originals with one name, from different folders.
    let third = try stage("several/c", ["short.mov"])
    let items = [first[0], second[0], first[1], third[0], second[1]]
    let hashes = try items.map { try Inspect.sha256($0) }
    let date = try require(Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 4, hour: 9, minute: 41, second: 30)))
    let email = try preset("email")
    let log = EventLog()
    let result = try await run(items, email.settings, label: email.name, date: date, log: log).get()

    let folder = try require(result.folder, "the folder")
    // Beside the last of the originals, named from the time of the drop.
    try expect(folder.lastPathComponent == "04.10.2026:09.41", "the folder is called \(folder.lastPathComponent)")
    try expect(folder.deletingLastPathComponent().standardizedFileURL == second[1].deletingLastPathComponent().standardizedFileURL, "the folder is at \(folder.path)")
    try expect(result.files.map(\.url.lastPathComponent) == ["short (Email).mp4", "phone (Email).jpg", "phone (Email) 2.jpg", "short (Email) 2.mp4", "small (Email).mp4"],
               "\(result.files.map(\.url.lastPathComponent))")
    try expect(names(in: folder) == result.files.map(\.url.lastPathComponent).sorted(), "the folder holds \(names(in: folder))")
    for (file, item) in zip(result.files, items) {
        try expect(file.bytes == Inspect.fileSize(file.url) && file.originalBytes == Inspect.fileSize(item), "\(file)")
        try expect(file.url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL, "\(file.url.path) isn't in the folder")
    }
    try expect(result.bytes == result.files.reduce(0) { $0 + $1.bytes } && result.originalBytes > result.bytes, "\(result)")
    try expectOrderly(log, names: items.map(\.lastPathComponent))
    try expect(try items.map { try Inspect.sha256($0) } == hashes, "an original changed")
    try expect(names(in: first[0].deletingLastPathComponent()) == ["phone.heic", "short.mov"], "something was put next to the first originals")
    try expect((try await Inspect.video(result.files[0].url)).height == 1080 && (try Inspect.photo(result.files[1].url)).height == 2048, "the results aren't Email's")

    // The same minute again: the folder's name is taken.
    let again = try await run([second[0], second[1]], email.settings, label: email.name, date: date).get()
    try expect(again.folder?.lastPathComponent == "04.10.2026:09.41 2", "the second folder is called \(again.folder?.lastPathComponent ?? "nothing")")
    let third2 = try await run([second[0], second[1]], email.settings, label: email.name, date: date).get()
    try expect(third2.folder?.lastPathComponent == "04.10.2026:09.41 3", "the third folder is called \(third2.folder?.lastPathComponent ?? "nothing")")
    try expect(names(in: second[0].deletingLastPathComponent()) == ["04.10.2026:09.41", "04.10.2026:09.41 2", "04.10.2026:09.41 3", "phone.jpg", "small.mp4"],
               "\(names(in: second[0].deletingLastPathComponent()))")
}))

scenarios.append(("a failure takes back what the run had made", {
    let files = try stage("take-back", ["phone.jpg", "little.jpg", "clip.mov", "fake.mov", "notes.txt"])
    let folder = files[0].deletingLastPathComponent()
    let before = names(in: folder)
    // Two photos are done and in their folder when the video turns out not to fit.
    var result = await run([files[0], files[1], files[2]], videoSettings(VideoSettings(sizeLimit: .megabytes(1))))
    guard case .failure(CompressFailure.wontFit("clip.mov", 1_000_000, _)) = result else { throw Failure(description: "expected .wontFit, got \(result)") }
    try expect(names(in: folder) == before, "the folder or the photos stayed: \(names(in: folder))")
    // The same with a file that isn't what it says.
    let log = EventLog()
    result = await run([files[0], files[3], files[1]], CompressSettings(), log: log)
    guard case .failure(CompressFailure.unreadable("fake.mov")) = result else { throw Failure(description: "expected .unreadable, got \(result)") }
    try expect(log.readings == ["phone.jpg", "fake.mov"], "it went on after the unreadable file: \(log.readings)")
    try expect(names(in: folder) == before, "after an unreadable file: \(names(in: folder))")
    // And with one that was never a video or a photo.
    result = await run([files[1], files[4]], CompressSettings())
    guard case .failure(CompressFailure.unreadable("notes.txt")) = result else { throw Failure(description: "expected .unreadable, got \(result)") }
    try expect(names(in: folder) == before, "after a text file: \(names(in: folder))")
}))

scenarios.append(("files that can't be read", {
    let files = try stage("unreadable", ["fake.mov", "fake.jpg", "notes.txt"])
    let folder = files[0].deletingLastPathComponent()
    let before = names(in: folder)
    for file in files + [folder.appending(path: "gone.mov"), folder.appending(path: "gone.png")] {
        let result = await run([file], try preset("discord").settings, label: "Discord")
        guard case .failure(CompressFailure.unreadable(let name)) = result, name == file.lastPathComponent else {
            throw Failure(description: "\(file.lastPathComponent): expected .unreadable, got \(result)")
        }
    }
    try expect(names(in: folder) == before, "\(names(in: folder))")

    // A video that opens but breaks off halfway: the encode stops when the frames do.
    let whole = try await compressOne(try stage("unreadable/cut", ["mid.mov"])[0], videoSettings(VideoSettings(resolution: .p720)))
    let cut = whole.url.deletingLastPathComponent().appending(path: "cut.mp4")
    try Data(contentsOf: whole.url).prefix(Int(whole.bytes) / 2).write(to: cut)
    let result = await run([cut], CompressSettings())
    guard case .failure(CompressFailure.unreadable("cut.mp4")) = result else {
        throw Failure(description: "half a video: expected .unreadable, got \(result)")
    }
    try expect(names(in: cut.deletingLastPathComponent()) == ["cut.mp4", "mid (Custom).mp4", "mid.mov"], "\(names(in: cut.deletingLastPathComponent()))")
    try expect(scratchWatch.remaining.isEmpty, "the broken encode left its scratch folder")
}))

scenarios.append(("cancelled midway", {
    let files = try stage("cancel", ["clip.mov", "short.mov"])
    let folder = files[0].deletingLastPathComponent()
    let hash = try Inspect.sha256(files[0])

    var log = EventLog()
    var task = Task { await run([files[0]], videoSettings(VideoSettings(resolution: .original, quality: 5)), log: log) }
    var waited = clock.now
    while (log.progress.last ?? 0) < 0.15 {
        try expect(clock.now - waited < .seconds(30), "the encode never got going")
        try await Task.sleep(for: .milliseconds(5))
    }
    // The unfinished file is in the run's scratch folder, not next to the original.
    let scratch = try require(scratchWatch.latest, "the scratch folder")
    try expect(names(in: scratch).contains { $0.hasSuffix(".mp4") }, "the scratch folder holds \(names(in: scratch))")
    try expect(scratchWatch.remaining == [scratch], "\(scratchWatch.remaining.count) scratch folders exist during one run")
    try expect(names(in: folder) == ["clip.mov", "short.mov"], "something is next to the original while it's encoded: \(names(in: folder))")
    var cancelled = clock.now
    task.cancel()
    var result = await task.value
    guard case .failure(let error) = result, error is CancellationError else { throw Failure(description: "expected CancellationError, got \(result)") }
    try expect(clock.now - cancelled < .seconds(2), "cancelling took \(clock.now - cancelled)")
    print("      cancelled at \(Int((log.progress.last ?? 0) * 100)) %, stopped \(clock.now - cancelled) later")
    try expect((log.progress.last ?? 0) < 0.9, "it was cancelled at \(log.progress.last ?? 0), which isn't midway")
    try expect(names(in: folder) == ["clip.mov", "short.mov"], "a cancelled run left \(names(in: folder))")
    try expect(scratchWatch.remaining.isEmpty, "a cancelled run left its scratch folder")
    try expect(try Inspect.sha256(files[0]) == hash, "the original changed")

    // Cancelled during the second file: the first one's result and the folder go too.
    log = EventLog()
    let date = Date()
    task = Task { await run([files[1], files[0]], CompressSettings(), date: date, log: log) }
    waited = clock.now
    while !(log.readings.count == 2 && (log.progress.last ?? 0) > 0.3) {
        try expect(clock.now - waited < .seconds(30), "the second file never started")
        try await Task.sleep(for: .milliseconds(5))
    }
    let made = folder.appending(path: OutputNaming.folderName(for: date))
    try expect(names(in: made) == ["short (Custom).mp4"], "the first result wasn't in its folder yet: \(names(in: made))")
    cancelled = clock.now
    task.cancel()
    result = await task.value
    guard case .failure(let second) = result, second is CancellationError else { throw Failure(description: "expected CancellationError, got \(result)") }
    try expect(clock.now - cancelled < .seconds(2), "cancelling took \(clock.now - cancelled)")
    try expect(names(in: folder) == ["clip.mov", "short.mov"], "a cancelled run left \(names(in: folder))")
    try expect(scratchWatch.remaining.isEmpty, "a cancelled run left its scratch folder")

    // Cancelled before it starts.
    task = Task { await run([files[1]], CompressSettings()) }
    task.cancel()
    result = await task.value
    guard case .failure(let third) = result, third is CancellationError else { throw Failure(description: "expected CancellationError, got \(result)") }
    try expect(names(in: folder) == ["clip.mov", "short.mov"], "\(names(in: folder))")
}))

scenarios.append(("a folder that can't be written to", {
    let files = try stage("locked", ["short.mov", "little.jpg"])
    let folder = files[0].deletingLastPathComponent()
    let path = folder.path(percentEncoded: false)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
    for items in [[files[0]], [files[1]], files] {
        let log = EventLog()
        let result = await run(items, CompressSettings(), log: log)
        guard case .failure(CompressFailure.notAllowed(folder: "locked")) = result else { throw Failure(description: "expected .notAllowed, got \(result)") }
        try expect(log.events.isEmpty, "it started on the files before noticing the folder is read-only: \(log.events)")
    }
    try expect(names(in: folder) == ["little.jpg", "short.mov"], "\(names(in: folder))")

    // Locked while the encode runs: the move into place is refused, and nothing is left.
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
    let log = EventLog()
    let task = Task { await run([files[0]], CompressSettings(), log: log) }
    let waited = clock.now
    while log.progress.isEmpty {
        try expect(clock.now - waited < .seconds(30), "the encode never got going")
        try await Task.sleep(for: .milliseconds(2))
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: path)
    let result = await task.value
    guard case .failure(CompressFailure.notAllowed(folder: "locked")) = result else { throw Failure(description: "expected .notAllowed at the move, got \(result)") }
    try expect(names(in: folder) == ["little.jpg", "short.mov"], "\(names(in: folder))")
}))

scenarios.append(("a full disk", {
    // A 24 MB disk image stands in for a full disk. Without hdiutil the scenario is skipped.
    let image = work.appending(path: "full.dmg"), volume = work.appending(path: "full-volume", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)
    guard shell("/usr/bin/hdiutil", ["create", "-size", "24m", "-fs", "HFS+", "-volname", "CompressFull", image.path(percentEncoded: false)]) == 0,
          shell("/usr/bin/hdiutil", ["attach", image.path(percentEncoded: false), "-nobrowse", "-mountpoint", volume.path(percentEncoded: false)]) == 0
    else {
        print("      (skipped: no disk image could be made)")
        return
    }
    defer { shell("/usr/bin/hdiutil", ["detach", volume.path(percentEncoded: false), "-force"]) }
    let folder = volume.appending(path: "media", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let photo = folder.appending(path: "phone.jpg"), clip = folder.appending(path: "silent.mov")
    try FileManager.default.copyItem(at: fixtures.appending(path: "phone.jpg"), to: photo)
    try FileManager.default.copyItem(at: fixtures.appending(path: "silent.mov"), to: clip)

    // First with room: the result is made on that volume and lands next to its original.
    let fits = try await compressOne(photo, photoSettings(PhotoSettings()))
    try expect(fits.url.deletingLastPathComponent().lastPathComponent == "media", fits.url.path)
    // Its unfinished file was on that volume too, so putting it in place was a rename.
    let scratch = try require(scratchWatch.latest, "the scratch folder").path(percentEncoded: false)
    try expect(scratch.contains("/full-volume/"), "the unfinished file was kept on another volume: \(scratch)")
    try FileManager.default.removeItem(at: fits.url)

    // Fill the disk but for a little, then ask for more than is left.
    let free = Int64((try volume.resourceValues(forKeys: [.volumeAvailableCapacityKey])).volumeAvailableCapacity ?? 0)
    let filler = folder.appending(path: "filler.bin")
    try Data(count: Int(max(0, free - 300_000))).write(to: filler)
    let before = names(in: folder)
    var result = await run([clip], videoSettings(VideoSettings(resolution: .original, quality: 5)))
    guard case .failure(CompressFailure.noSpace) = result else { throw Failure(description: "video: expected .noSpace, got \(result)") }
    try expect(names(in: folder) == before, "a full disk left \(names(in: folder))")
    result = await run([photo], photoSettings(PhotoSettings(longestSide: .original, format: .png)))
    guard case .failure(CompressFailure.noSpace) = result else { throw Failure(description: "photo: expected .noSpace, got \(result)") }
    try expect(names(in: folder) == before, "a full disk left \(names(in: folder))")
    result = await run([photo, clip], CompressSettings(video: VideoSettings(resolution: .original, quality: 5), photo: PhotoSettings(longestSide: .px720)))
    guard case .failure(CompressFailure.noSpace) = result else { throw Failure(description: "both: expected .noSpace, got \(result)") }
    try expect(names(in: folder) == before, "a full disk left \(names(in: folder))")
}))

scenarios.append(("estimates against what came out", {
    try expect(!estimates.isEmpty, "run the other scenarios too: this one judges their estimates")
    var problems: [String] = []
    for estimate in estimates {
        // A judged video should land within 15 %. Photos depend on what's in them, so only the
        // wild are faults.
        let range = estimate.isVideo ? 0.85...1.15 : 0.33...3.0
        let isOff = estimate.isJudged && !range.contains(estimate.ratio)
        print(String(format: "      %@ %5.2f  %10lld → %10lld  ", isOff ? "✗" : (estimate.isJudged ? " " : "·"), estimate.ratio, estimate.estimated, estimate.actual) + estimate.what)
        if isOff { problems.append("\(estimate.what): \(estimate.ratio)") }
    }
    let videos = estimates.filter { $0.isVideo && $0.isJudged }.map(\.ratio)
    let unjudged = estimates.filter { $0.isVideo && !$0.isJudged }.map(\.ratio)
    let photos = estimates.filter { !$0.isVideo }.map(\.ratio)
    func summary(_ ratios: [Double]) -> String {
        guard let low = ratios.min(), let high = ratios.max() else { return "none" }
        return String(format: "%d runs, actual ÷ estimate %.2f…%.2f, mean %.2f", ratios.count, low, high, ratios.reduce(0, +) / Double(ratios.count))
    }
    print("      videos (H.264 of 2 s and more, HEVC of 10 s and more): \(summary(videos))")
    print("      shorter videos, listed only (·): \(summary(unjudged))")
    print("      photos: \(summary(photos))")
    try expect(problems.isEmpty, "estimates far from the result: \(problems)")
}))

scenarios.append(("nothing was touched or left behind", {
    for (name, hash) in fixtureHashes {
        try expect(try Inspect.sha256(fixtures.appending(path: name)) == hash, "the fixture \(name) changed")
    }
    try expect(scratchWatch.count > 0, "no run asked for a scratch folder")
    try expect(scratchWatch.remaining.isEmpty, "scratch folders were left: \(scratchWatch.remaining.map(\.path))")
}))

// MARK: Run

var failed: [String] = []
let started = clock.now
for (name, scenario) in scenarios where selected.isEmpty || selected.contains(name) {
    let scenarioStarted = clock.now
    do {
        try await scenario()
        print("PASS  \(name)  (\(clock.now - scenarioStarted))")
    } catch {
        failed.append(name)
        print("FAIL  \(name): \(error)")
    }
}
print(failed.isEmpty ? "\nAll scenarios passed in \(clock.now - started)." : "\n\(failed.count) failed: \(failed.joined(separator: ", "))")
exit(failed.isEmpty ? 0 : 1)
