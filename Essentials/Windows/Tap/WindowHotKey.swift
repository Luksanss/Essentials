import Carbon.HIToolbox
import CoreGraphics
import os

/// ⌘§ where the key tap is deaf. While a password field has the keyboard, its app turns on macOS's
/// secure input and no event tap gets key presses, but a registered hot key still arrives. So ⌘§
/// and ⌘⇧§ are registered as well, as a fallback: anywhere else the tap swallows the press first
/// and this hears nothing.
///
/// A hot key says only that it was pressed. So while a session it opened runs, this also watches
/// for ⌘ going up, and with secure input on it registers the switcher's own keys, which would
/// otherwise go to the app (⌘S, ⌘H). Main actor only.
///
/// § only: on ANSI keyboards ⌘` in a password field stays macOS's own "Move focus to next window".
final class WindowHotKey {
    private enum ID {
        static let forwards: UInt32 = 1
        static let backwards: UInt32 = 2
        /// The switcher's keys: this plus the key code.
        static let keys: UInt32 = 1000
    }

    /// "ESWN", so another hot key in the process is never taken for one of these.
    private static let signature: OSType = 0x4553_574E
    /// How often ⌘ is looked at, only while a session opened from here is running.
    private static let watchInterval: Duration = .milliseconds(15)
    private static let sessionKeys: [UInt16] = KeyLabels.keyCodes + [
        UInt16(kVK_Escape), UInt16(kVK_Return), UInt16(kVK_LeftArrow), UInt16(kVK_RightArrow),
        UInt16(kVK_UpArrow), UInt16(kVK_DownArrow),
    ]

    private let tap: KeyTap
    private let isCommandDown: () -> Bool
    private let isSecure: () -> Bool
    private var handler: EventHandlerRef?
    private var openers: [EventHotKeyRef] = []
    private var keys: [EventHotKeyRef] = []
    /// The session being watched, and what watches it.
    private var watch: (session: UInt64, task: Task<Void, Never>)?

    private var isStarted = false
    /// True while the native ⌘⇥ switcher is up: § then goes to it, as every key does.
    var isPaused = false {
        didSet { if isPaused != oldValue { registerOpeners() } }
    }

    /// The tests pass their own ⌘ and secure input.
    init(
        tap: KeyTap,
        isCommandDown: @escaping () -> Bool = { CGEventSource.flagsState(.hidSystemState).contains(.maskCommand) },
        isSecure: @escaping () -> Bool = { IsSecureEventInputEnabled() }
    ) {
        self.tap = tap
        self.isCommandDown = isCommandDown
        self.isSecure = isSecure
    }

    /// With the tap: ⌘§ is on exactly while the tap runs.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        installHandler()
        registerOpeners()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        registerOpeners()
        endWatch()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    // MARK: Presses

    /// `secure`: secure input was on, so the tap can't have seen this press.
    func pressed(_ id: UInt32, secure: Bool) {
        switch id {
        case ID.forwards, ID.backwards:
            guard let session = tap.windowHotKeyPressed(backwards: id == ID.backwards, secure: secure) else { return }
            startWatch(session, takingKeys: secure)
        case ID.keys...:
            tap.switcherHotKeyPressed(UInt16(truncatingIfNeeded: id - ID.keys))
        default:
            break
        }
    }

    /// Looks at ⌘ until it's up, which opens the highlighted window, or until the session has
    /// ended some other way.
    private func startWatch(_ session: UInt64, takingKeys: Bool) {
        guard watch?.session != session else { return }
        endWatch()
        if takingKeys { keys = Self.sessionKeys.compactMap { Self.register($0, cmdKey, id: ID.keys + UInt32($0)) } }
        watch = (session, Task { [weak self] in
            while let self, !Task.isCancelled, tap.isRunningWindows(session: session) {
                if !isCommandDown() {
                    tap.commandReleased(session: session)
                    break
                }
                try? await Task.sleep(for: Self.watchInterval)
            }
            // Cancelled means another session or `stop()` has cleaned up already.
            if !Task.isCancelled { self?.endWatch() }
        })
    }

    private func endWatch() {
        watch?.task.cancel()
        watch = nil
        keys.forEach { UnregisterEventHotKey($0) }
        keys = []
    }

    // MARK: Carbon

    private func registerOpeners() {
        openers.forEach { UnregisterEventHotKey($0) }
        openers = []
        guard isStarted, !isPaused else { return }
        let section = UInt16(kVK_ISO_Section)
        openers = [
            Self.register(section, cmdKey, id: ID.forwards),
            Self.register(section, cmdKey | shiftKey, id: ID.backwards),
        ].compactMap(\.self)
    }

    private static func register(_ keyCode: UInt16, _ modifiers: Int, id: UInt32) -> EventHotKeyRef? {
        var hotKey: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: signature, id: id),
            GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr {
            TapLog.logger.error("Hot key \(id, privacy: .public) wasn't registered: error \(status, privacy: .public)")
        }
        return hotKey
    }

    private func installHandler() {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                var id = EventHotKeyID()
                guard let context,
                      GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr
                else { return OSStatus(eventNotHandledErr) }
                // Carbon delivers hot keys on the main thread.
                let (signature, number) = (id.signature, id.id)
                let address = UInt(bitPattern: context)
                return MainActor.assumeIsolated {
                    guard signature == WindowHotKey.signature, let context = UnsafeRawPointer(bitPattern: address)
                    else { return OSStatus(eventNotHandledErr) }
                    let hotKey = Unmanaged<WindowHotKey>.fromOpaque(context).takeUnretainedValue()
                    hotKey.pressed(number, secure: hotKey.isSecure())
                    return noErr
                }
            }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr {
            TapLog.logger.error("No hot key handler: error \(status, privacy: .public)")
        }
    }
}
