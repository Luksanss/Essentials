#if DEBUG
import Foundation

/// A stand-in for Úschovna in Debug builds, so the whole flow can be tried without sending
/// anything: `--simulate [MB/s]` on the command line. It reports progress at that speed and hands
/// back a link that's obviously fake. `--simulate-failure <fraction>` makes the first attempt of
/// every package fail at that point, so Try Again can be tried; `--simulate-offline <fraction>`
/// drops the "network" there for three seconds. quickUschovna's, with the prototype's two
/// conditions added: `isOnline` and `isAnswering` can be switched while it runs (`DebugControl`'s
/// `network` and `service`).
final class SimulatedUploadService: UploadService {
    var bytesPerSecond: Double
    /// The first attempt of every package fails once this share of it has been sent.
    var failAt: Double?
    /// The "network" drops for `offlineTime` once this share of a package has been sent.
    var offlineAt: Double?
    /// The prototype's Network condition: while false, uploads wait and say they're reconnecting.
    var isOnline = true
    /// The prototype's Úschovna condition: while false, an upload fails as soon as it asks.
    var isAnswering = true
    /// How long "Connecting to Úschovna…" lasts, and how often progress is reported. The model's
    /// tests shorten both.
    var connectTime: Duration = .milliseconds(600)
    var step: Duration = .milliseconds(100)
    var offlineTime: Duration = .seconds(3)
    /// The files of every package handed over, in order: one session per package, however often
    /// it's retried.
    private(set) var packages: [[UploadFile]] = []
    var sessionCount: Int { packages.count }

    init(megabytesPerSecond: Double = 300) {
        bytesPerSecond = megabytesPerSecond * 1_000_000
    }

    /// The service `--simulate [MB/s]` asks for, or nil without it.
    convenience init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "--simulate") else { return nil }
        self.init(megabytesPerSecond: arguments.dropFirst(index + 1).first.flatMap(Double.init) ?? 300)
        failAt = Self.value(after: "--simulate-failure", in: arguments)
        offlineAt = Self.value(after: "--simulate-offline", in: arguments)
    }

    static func value(after flag: String, in arguments: [String]) -> Double? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        return arguments.dropFirst(index + 1).first.flatMap(Double.init)
    }

    func makeSession(files: [UploadFile], sender: String) -> UploadSession {
        packages.append(files)
        return SimulatedUploadSession(total: files.reduce(0) { $0 + $1.size }, service: self)
    }
}

/// One simulated package. Like the real session it keeps how far it got, so running it again
/// after a failure resumes from there.
private final class SimulatedUploadSession: UploadSession {
    private let total: Int64
    private let service: SimulatedUploadService
    private var sent: Int64 = 0
    private var hasFailed = false
    private var hasGoneOffline = false

    init(total: Int64, service: SimulatedUploadService) {
        self.total = total
        self.service = service
    }

    /// "Uploads" from where the last run stopped, at the service's speed, and obeys its switches
    /// on the way.
    func run(onEvent: @escaping @MainActor (UploadEvent) -> Void) async throws -> URL {
        onEvent(.connecting(sent: sent))
        try await Task.sleep(for: service.connectTime)
        try await waitForNetwork(onEvent)
        if !service.isAnswering { throw UploadFailure.notAnswering(detail: "Simulated: Úschovna is down") }
        let stepSeconds = Double(service.step.components.attoseconds) / 1e18 + Double(service.step.components.seconds)
        while sent < total {
            try await Task.sleep(for: service.step)
            try await waitForNetwork(onEvent)
            if !service.isAnswering { throw UploadFailure.notAnswering(detail: "Simulated: Úschovna is down") }
            sent = min(total, sent + Int64(service.bytesPerSecond * stepSeconds))
            let fraction = Double(sent) / Double(max(total, 1))
            if let failAt = service.failAt, !hasFailed, fraction >= failAt {
                hasFailed = true
                throw UploadFailure.notAnswering(detail: "Simulated failure")
            }
            if let offlineAt = service.offlineAt, !hasGoneOffline, fraction >= offlineAt {
                hasGoneOffline = true
                onEvent(.waitingForNetwork(sent: sent))
                try await Task.sleep(for: service.offlineTime)
                onEvent(.connecting(sent: sent))
                try await Task.sleep(for: service.connectTime)
            }
            onEvent(.progress(sent: sent))
        }
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<16).compactMap { _ in alphabet.randomElement() })
        guard let link = URL(string: "https://www.uschovna.cz/zasilka/SIMULATED-\(code)/") else {
            throw UploadFailure.notAnswering(detail: "Simulated link")
        }
        return link
    }

    /// While the "network" is off: says so, waits for it, and connects again, as the real session
    /// does.
    private func waitForNetwork(_ onEvent: @escaping @MainActor (UploadEvent) -> Void) async throws {
        guard !service.isOnline else { return }
        onEvent(.waitingForNetwork(sent: sent))
        while !service.isOnline { try await Task.sleep(for: service.step) }
        onEvent(.connecting(sent: sent))
        try await Task.sleep(for: service.connectTime)
    }
}
#endif
