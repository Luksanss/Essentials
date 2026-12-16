import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Synchronization

// Checks of the parts of BetterTab's engine that need no grant, no keys and no windows:
// the tap's state machine, the ⌘§ switcher's model and the self-test's options and plan.

var failures = 0
var checks = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("FAIL (line \(line)): \(what)") }
}

nonisolated final class Sink: Sendable {
    let messages = Mutex<[TapMessage]>([])
    func take() -> [TapMessage] { messages.withLock { m in defer { m = [] }; return m } }
}
func name(_ event: TapEvent) -> String {
    switch event {
    case .cycleStarted: "cycleStarted"
    case .cycleEnded: "cycleEnded"
    case .key(let code): "key(\(code))"
    case .windowsStarted(let backwards): "windowsStarted(backwards: \(backwards))"
    case .windowStep(let delta): "windowStep(\(delta))"
    case .windowsEnded(let commit): "windowsEnded(commit: \(commit))"
    }
}
func machine() -> (TapMachine, Sink) {
    let sink = Sink()
    return (TapMachine { message in sink.messages.withLock { $0.append(message) } }, sink)
}
let cmd = CGEventFlags.maskCommand
func flags(_ f: CGEventFlags) -> TapInput { TapInput(kind: .flagsChanged, keycode: 55, aboveTab: false, flags: f, autorepeat: false) }
func down(_ code: Int64, _ f: CGEventFlags, aboveTab: Bool = false, autorepeat: Bool = false) -> TapInput {
    TapInput(kind: .keyDown, keycode: code, aboveTab: aboveTab, flags: f, autorepeat: autorepeat)
}
func up(_ code: Int64, _ f: CGEventFlags, aboveTab: Bool = false) -> TapInput {
    TapInput(kind: .keyUp, keycode: code, aboveTab: aboveTab, flags: f, autorepeat: false)
}
func events(_ sink: Sink) -> [String] { sink.take().map { name($0.event) } }

// ⌘⇥: everything passes; the cycle starts and ends.
do {
    let (m, sink) = machine()
    check(m.process(flags(cmd)) == .pass, "⌘ down passes")
    check(m.process(down(TapKey.tab, cmd)) == .pass, "⌘⇥ passes")
    check(events(sink) == ["cycleStarted"], "⌘⇥ starts a cycle")
    check(m.process(up(TapKey.tab, cmd)) == .pass, "Tab up passes")
    check(m.process(down(TapKey.tab, cmd)) == .pass, "a second Tab passes")
    check(events(sink).isEmpty, "a second Tab says nothing")
    check(m.process(flags([])) == .pass, "⌘ up passes")
    check(events(sink) == ["cycleEnded"], "⌘ up ends the cycle")
}
// ⌘⇥ then Esc: native cancel, passed.
do {
    let (m, sink) = machine()
    _ = m.process(flags(cmd)); _ = m.process(down(TapKey.tab, cmd)); _ = sink.take()
    check(m.process(down(TapKey.escape, cmd)) == .pass, "Esc while cycling passes")
    check(events(sink) == ["cycleEnded"], "Esc ends the cycle")
}
// ⌃⌘⇥ and ⌥⌘⇥ aren't ours.
do {
    let (m, sink) = machine()
    check(m.process(down(TapKey.tab, [cmd, .maskControl])) == .pass, "⌃⌘⇥ passes")
    check(m.process(down(TapKey.section, [cmd, .maskAlternate], aboveTab: true)) == .pass, "⌥⌘§ passes")
    check(events(sink).isEmpty, "⌃⌘⇥ and ⌥⌘§ start nothing")
}
// § without ⌘ is the app's.
do {
    let (m, sink) = machine()
    check(m.process(down(TapKey.section, [], aboveTab: true)) == .pass, "§ alone passes")
    check(m.process(down(TapKey.grave, cmd, aboveTab: false)) == .pass, "⌘` on an ISO keyboard passes")
    check(events(sink).isEmpty, "§ alone starts nothing")
}
// ⌘§: § is swallowed, down and up; § again steps; a letter is a key; ⌘'s release passes and commits.
do {
    let (m, sink) = machine()
    check(m.process(flags(cmd)) == .pass, "⌘ down passes")
    check(m.process(down(TapKey.section, cmd, aboveTab: true)) == .swallow, "⌘§ is swallowed")
    let started = sink.take()
    check(started.map { name($0.event) } == ["windowsStarted(backwards: false)"], "⌘§ starts Windows")
    check(m.process(up(TapKey.section, cmd, aboveTab: true)) == .swallow, "§ up is swallowed")
    check(m.process(down(TapKey.section, cmd, aboveTab: true)) == .swallow, "§ again is swallowed")
    check(m.process(down(TapKey.section, cmd, aboveTab: true, autorepeat: true)) == .swallow, "§ held is swallowed")
    check(m.process(down(TapKey.section, [cmd, .maskShift], aboveTab: true)) == .swallow, "⇧§ is swallowed")
    check(events(sink) == ["windowStep(1)", "windowStep(1)", "windowStep(-1)"], "§ steps forwards, ⇧§ back")
    check(m.process(down(0, cmd)) == .swallow, "a letter is swallowed")
    check(m.process(down(0, cmd, autorepeat: true)) == .swallow, "a held letter is swallowed")
    check(m.process(down(TapKey.downArrow, cmd, autorepeat: true)) == .swallow, "a held arrow is swallowed")
    check(events(sink) == ["key(0)", "key(125)"], "a letter counts once, an arrow repeats")
    check(m.process(up(0, cmd)) == .swallow, "the letter's up is swallowed")
    check(m.process(flags([])) == .pass, "⌘ up passes")
    let ended = sink.take()
    check(ended.map { name($0.event) } == ["windowsEnded(commit: true)"], "⌘ up commits")
    check((ended.first?.generation ?? 0) > (started.first?.generation ?? 0), "the generation goes up")
    check(!m.endWindows(session: started[0].generation), "the session can't be ended twice")
}
// ⌘⇧§ starts backwards.
do {
    let (m, sink) = machine()
    check(m.process(down(TapKey.grave, [cmd, .maskShift], aboveTab: true)) == .swallow, "⌘⇧` on ANSI is swallowed")
    check(events(sink) == ["windowsStarted(backwards: true)"], "⌘⇧§ starts backwards")
}
// The controller ends the session (one window, a pick, Esc): later ⌘-shortcuts pass.
do {
    let (m, sink) = machine()
    _ = m.process(flags(cmd)); _ = m.process(down(TapKey.section, cmd, aboveTab: true))
    let session = sink.take()[0].generation
    check(m.endWindows(session: session), "the controller ends the session")
    check(m.process(down(8, cmd)) == .pass, "⌘C passes after the session")
    check(m.process(down(TapKey.section, cmd, aboveTab: true, autorepeat: true)) == .swallow, "§ still held doesn't reach the app")
    check(m.process(up(TapKey.section, cmd, aboveTab: true)) == .swallow, "nor does its up")
    check(m.process(flags([])) == .pass, "⌘ up passes")
    check(events(sink).isEmpty, "nothing more is said")
}
// ⌘⇥ from Windows moves to Cycling.
do {
    let (m, sink) = machine()
    _ = m.process(flags(cmd)); _ = m.process(down(TapKey.section, cmd, aboveTab: true)); _ = sink.take()
    check(m.process(down(TapKey.tab, cmd)) == .pass, "⌘⇥ during Windows passes")
    check(events(sink) == ["cycleStarted"], "and starts a cycle")
}
// stop(): what BetterTabEngine.stop() relies on. Windows is cancelled, not committed; a cycle ends.
do {
    let (m, sink) = machine()
    _ = m.process(flags(cmd)); _ = m.process(down(TapKey.section, cmd, aboveTab: true)); _ = sink.take()
    m.end(reason: .stopped)
    check(events(sink) == ["windowsEnded(commit: false)"], "stopping cancels Windows")
    m.end(reason: .stopped)
    check(events(sink).isEmpty, "stopping twice says nothing")
    _ = m.process(down(TapKey.tab, cmd)); _ = sink.take()
    m.end(reason: .stopped)
    check(events(sink) == ["cycleEnded"], "stopping ends a cycle")
    let (idle, idleSink) = machine()
    idle.end(reason: .stopped)
    check(events(idleSink).isEmpty, "stopping while idle says nothing")
}
// ⌘ is never swallowed, whatever came before: 20 000 random steps.
do {
    var generator = SystemRandomNumberGenerator()
    let (m, _) = machine()
    let codes: [Int64] = [TapKey.tab, TapKey.escape, TapKey.section, TapKey.grave, 0, 1, 8, TapKey.downArrow, 36]
    let masks: [CGEventFlags] = [[], cmd, [cmd, .maskShift], [cmd, .maskControl], [cmd, .maskAlternate], .maskShift]
    var swallowedFlags = 0, swallowedWithoutCommandInIdle = 0, swallowed = 0
    for step in 0..<20_000 {
        let f = masks.randomElement(using: &generator)!
        let code = codes.randomElement(using: &generator)!
        let aboveTab = code == TapKey.section || (code == TapKey.grave && Bool.random(using: &generator))
        switch Int.random(in: 0..<10, using: &generator) {
        case 0..<3:
            if m.process(flags(f)) == .swallow { swallowedFlags += 1 }
        case 3..<7:
            if m.process(down(code, f, aboveTab: aboveTab, autorepeat: Bool.random(using: &generator))) == .swallow { swallowed += 1 }
        default:
            if m.process(up(code, f, aboveTab: aboveTab)) == .swallow { swallowed += 1 }
        }
        if step % 97 == 0 { m.end(reason: .stopped) }
        if step % 389 == 0 { m.tapWasDisabled() }
        _ = swallowedWithoutCommandInIdle
    }
    check(swallowedFlags == 0, "a flagsChanged (⌘) was swallowed \(swallowedFlags) times")
    check(swallowed > 0, "the random run swallowed nothing, so it tested nothing")
}

// The ⌘§ switcher's model.
do {
    func item(_ title: String) -> WindowSwitcherItem {
        WindowSwitcherItem(title: title, isMinimized: false, windowFrame: .null, displayFrame: .zero)
    }
    var model = WindowSwitcherModel(windows: [item("a"), item(" "), item("c")])
    check(model.tiles.map(\.title) == ["a", "Untitled", "c"], "an empty title is Untitled")
    model.setHighlight(1)
    model.step(by: 1); model.step(by: 1)
    check(model.highlight == 0, "the highlight wraps forwards")
    model.step(by: -1)
    check(model.highlight == 2, "and backwards")
    check(model.handle(keyCode: UInt16(kVK_Return)) == .pick(2), "Return picks the highlighted window")
    check(model.handle(keyCode: UInt16(kVK_Escape)) == .cancel, "Esc cancels")
    check(model.handle(keyCode: UInt16(kVK_ANSI_S)) == .pick(1), "S picks the second tile")
    check(model.handle(keyCode: UInt16(kVK_ANSI_F)) == nil, "a letter without a tile does nothing")
    check(model.handle(keyCode: UInt16(kVK_DownArrow)) == .moveHighlight && model.highlight == 0, "an arrow moves the highlight")
    let many = WindowSwitcherModel(windows: (0..<12).map { item("\($0)") })
    check(many.tiles.count == 9 && many.overflowCount == 3, "nine tiles, the rest are +N more")
}

// The self-test's options, plan and report (DEBUG).
do {
    check(SelfTestOptions(arguments: ["Essentials"]) == nil, "no --self-test, no self-test")
    let bare = SelfTestOptions(arguments: ["Essentials", "--self-test"])
    check(bare?.reportPath == "~/Library/Logs/Essentials/bettertab-self-test.json", "the default report path is Essentials'")
    let given = SelfTestOptions(arguments: ["Essentials", "--self-test", "/tmp/r.json", "--pause", "99"])
    check(given?.reportPath == "/tmp/r.json" && given?.pauseSeconds == 10 && given?.quitWhenDone == true, "a path and a capped pause")
    check(given?.reportURL(relativeTo: "/x").path == "/tmp/r.json", "an absolute path stays")
    check(SelfTestOptions(reportPath: "r.json").reportURL(relativeTo: "/x").path == "/x/r.json", "a relative path is taken from the directory")
    check(SelfTestPlan.tabs(from: 3, to: 1, count: 5) == 3, "tabs wrap")
    check(SelfTestPlan.expectedStackEdgeCount(windows: 1) == nil && SelfTestPlan.expectedStackEdgeCount(windows: 12) == 12, "counts from two up, no ceiling")
    let targets = SelfTestPlan.pickTargets([
        SelfTestCandidate(pid: 1, bundleID: "a", windows: 3), SelfTestCandidate(pid: 2, bundleID: "b", windows: 5),
        SelfTestCandidate(pid: 3, bundleID: "c", windows: 1),
    ], origin: 1)
    check(targets.home == 1 && targets.multi == 2 && targets.single == 3 && targets.notes.isEmpty, "targets: origin is home")
    var report = SelfTestReport(macOS: "x", startedAt: "y", options: .init(pauseSeconds: 0, trigger: "t"))
    report.add(SelfTestScenarioResult(name: "s", pass: true, skipped: false, detail: "", ms: nil, durationMs: 1))
    report.add(SelfTestScenarioResult(name: "t", pass: false, skipped: true, detail: "", ms: nil, durationMs: 1))
    check(SelfTestReport.overall(report.summary) == "pass" && report.summary.skipped == 1, "the report's summary")
    check((try? report.encoded()) != nil, "the report encodes")
}

print(failures == 0 ? "PASS: \(checks) checks" : "FAILED: \(failures) of \(checks) checks")
exit(failures == 0 ? 0 : 1)
