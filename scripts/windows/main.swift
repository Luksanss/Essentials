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
// ⌘§ by hot key, in a password field: the tap sees no keys, only the hot keys arrive.
do {
    let (m, sink) = machine()
    let session = m.windowHotKeyPressed(backwards: false, secure: true)
    check(session != nil && m.isRunningWindows(session: session!), "the hot key opens a session")
    check(events(sink) == ["windowsStarted(backwards: false)"], "the hot key starts forwards")
    check(m.windowHotKeyPressed(backwards: false, secure: true) == session, "a second press stays in the session")
    check(m.windowHotKeyPressed(backwards: true, secure: true) == session, "so does ⌘⇧§")
    m.switcherHotKeyPressed(1)
    check(events(sink) == ["windowStep(1)", "windowStep(-1)", "key(1)"], "§, ⇧§ and S move and pick")
    m.commandReleased(session: session!)
    check(events(sink) == ["windowsEnded(commit: true)"], "⌘ found up opens the highlighted window")
    check(!m.isRunningWindows(session: session!), "and the session is over")
    m.commandReleased(session: session!)
    m.switcherHotKeyPressed(1)
    check(events(sink).isEmpty, "after it, nothing more is said")
    check(m.windowHotKeyPressed(backwards: true, secure: true) != session, "the next press is a new session")
    check(events(sink) == ["windowsStarted(backwards: true)"], "⌘⇧§ starts backwards")
}
// The tap may still see ⌘ go up, before the hot key's own look does. It ends once.
do {
    let (m, sink) = machine()
    let session = m.windowHotKeyPressed(backwards: false, secure: true)!
    _ = sink.take()
    check(m.process(flags([])) == .pass, "⌘ up passes")
    m.commandReleased(session: session)
    check(events(sink) == ["windowsEnded(commit: true)"], "two releases end it once")
}
// The controller ends it (Esc, a pick, one window): the hot key's look at ⌘ finds nothing to end.
do {
    let (m, sink) = machine()
    let session = m.windowHotKeyPressed(backwards: false, secure: true)!
    check(m.endWindows(session: session), "the controller ends it")
    _ = sink.take()
    m.commandReleased(session: session)
    check(events(sink).isEmpty, "a release after a cancel opens nothing")
}
// Everywhere else the tap swallows ⌘§. Should macOS send the hot key too, it's the same press.
do {
    let (m, sink) = machine()
    check(m.process(down(TapKey.section, cmd, aboveTab: true)) == .swallow, "the tap swallows ⌘§")
    check(m.windowHotKeyPressed(backwards: false, secure: false) == nil, "its hot key is ignored")
    check(events(sink) == ["windowsStarted(backwards: false)"], "one press, one start")
    _ = m.process(up(TapKey.section, cmd, aboveTab: true)); _ = m.process(flags([])); _ = sink.take()
    check(m.windowHotKeyPressed(backwards: false, secure: true) != nil, "a password field after it still works")
}
// A press the tap missed though nothing was secure still counts, and the native switcher's § doesn't.
do {
    let (m, sink) = machine()
    check(m.windowHotKeyPressed(backwards: false, secure: false) != nil, "a press past the tap opens a session")
    let (c, cycleSink) = machine()
    _ = c.process(down(TapKey.tab, cmd)); _ = sink.take(); _ = cycleSink.take()
    check(c.windowHotKeyPressed(backwards: false, secure: false) == nil && events(cycleSink).isEmpty, "§ during ⌘⇥ is the native switcher's")
}
// `WindowHotKey` itself: macOS's hot key event reaches it, and ⌘ going up ends the session. It
// registers ⌘§ for a moment, and never the letters, which it takes only with secure input on.
do {
    let heard = Mutex<[String]>([])
    func take() -> [String] {
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        return heard.withLock { h in defer { h = [] }; return h }
    }
    func press(_ id: UInt32, signature: OSType = 0x4553_574E) -> OSStatus {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        var hotKey = EventHotKeyID(signature: signature, id: id)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &hotKey)
        defer { ReleaseEvent(event) }
        return SendEventToEventTarget(event, GetApplicationEventTarget())
    }
    var commandDown = true
    let tap = KeyTap { message in let said = name(message.event); heard.withLock { $0.append(said) } }
    let hotKey = WindowHotKey(tap: tap, isCommandDown: { commandDown }, isSecure: { false })
    check(press(1) != noErr, "before start, nobody takes the event")
    hotKey.start()
    check(press(1) == noErr, "the hot key's event is taken")
    check(take() == ["windowsStarted(backwards: false)"], "it opens the switcher, which stays while ⌘ is down")
    check(press(1) == noErr && press(1001) == noErr, "§ again and S are taken")
    check(take() == ["windowStep(1)", "key(1)"], "they move and pick")
    commandDown = false
    check(take() == ["windowsEnded(commit: true)"], "⌘ up opens the window")
    check(press(2) == noErr && take() == ["windowsStarted(backwards: true)", "windowsEnded(commit: true)"], "a quick ⌘⇧§ starts and ends")
    check(press(1, signature: 0x4142_4344) != noErr && take().isEmpty, "another's hot key isn't taken")
    commandDown = true
    _ = press(1); hotKey.stop(); commandDown = false
    check(take() == ["windowsStarted(backwards: false)"], "stopped, it no longer watches ⌘")
    check(press(1) != noErr, "and takes no more events")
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
