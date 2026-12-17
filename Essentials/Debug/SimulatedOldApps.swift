#if DEBUG
import Foundation

/// A stand-in for the old quickUschovna and BetterTab apps in Debug builds (`--simulate`). The real
/// ones may well be running on the Mac a simulated run happens on, and must be neither counted nor
/// quit by it; here they "run" only when `DebugControl`'s `oldapps` command says so, and "quit" a
/// moment after they're asked to.
final class SimulatedOldApps: OldAppsWatching {
    private(set) var running: Set<Tool>
    var onChange: (() -> Void)?
    /// How long an old app takes to go once asked.
    var quitDelay: Duration = .milliseconds(300)
    /// Every tool whose old app has been asked to quit, in order.
    private(set) var quitRequests: [Tool] = []

    init(running: Set<Tool> = []) {
        self.running = running
    }

    func quit(_ tool: Tool) {
        quitRequests.append(tool)
        Task {
            try? await Task.sleep(for: quitDelay)
            self.setRunning(tool, false)
        }
    }

    /// An old app starts (true) or quits (false).
    func setRunning(_ tool: Tool, _ isRunning: Bool) {
        guard running.contains(tool) != isRunning else { return }
        if isRunning { running.insert(tool) } else { running.remove(tool) }
        onChange?()
    }
}
#endif
