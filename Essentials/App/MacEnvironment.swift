import AppKit
import ServiceManagement
import os

/// The Mac around the app, for real: the clipboard, the browser, Finder, Launch at Login, Finder's
/// Quick Actions and quitting. The model reaches all of it through `AppEnvironment`.
final class MacEnvironment: AppEnvironment {
    private let pasteboard: NSPasteboard
    /// Whether the app's switches reach macOS's own settings: a tool's switch showing or hiding
    /// its Finder Quick Action, and Launch at Login registering the login item. Off for a
    /// simulated run, which shares its bundle identifier with the installed app and mustn't
    /// change what Finder offers or what opens at login; there Launch at Login is only a switch.
    private let changesSystemSettings: Bool
    /// Launch at Login as a simulated run shows it.
    private var pretendLaunchAtLogin = true
    /// Quick Look. Nil in the model's tests, which use this class for its clipboard alone.
    private let preview: (any FilePreviewing)?

    init(pasteboard: NSPasteboard = .general, changesSystemSettings: Bool = true, preview: (any FilePreviewing)? = nil) {
        self.pasteboard = pasteboard
        self.preview = preview
        self.changesSystemSettings = changesSystemSettings
    }

    func copy(link: URL) {
        pasteboard.clearContents()
        pasteboard.setString(link.absoluteString, forType: .string)
    }

    /// As Finder's own Copy does it: one file URL per file, which Discord, Mail and Finder all
    /// paste as the files themselves.
    func copy(files: [URL]) {
        pasteboard.clearContents()
        pasteboard.writeObjects(files.map { $0 as NSURL })
    }

    func open(_ link: URL) {
        NSWorkspace.shared.open(link)
    }

    func showInFinder(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func openPreview(of urls: [URL]) {
        preview?.open(urls)
    }

    func closePreview() {
        preview?.close()
    }

    var isPreviewOpen: Bool { preview?.isOpen ?? false }

    /// Only on a trackpad that can, with a finger on it, which there is during a drag.
    func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    var isLaunchAtLoginOn: Bool { changesSystemSettings ? LaunchAtLogin.isEnabled : pretendLaunchAtLogin }

    func toggleLaunchAtLogin() {
        if changesSystemSettings {
            LaunchAtLogin.toggle()
        } else {
            pretendLaunchAtLogin.toggle()
        }
    }

    func setFinderAction(of tool: Tool, visible: Bool) {
        guard changesSystemSettings else { return }
        FinderActions.setVisible(visible, for: tool)
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func beep() {
        NSSound.beep()
    }

    func quit() {
        NSApp.terminate(nil)
    }
}

/// Quick Look, as far as the environment is concerned (`FilePreview`).
protocol FilePreviewing: AnyObject {
    func open(_ urls: [URL])
    func close()
    var isOpen: Bool { get }
}

/// Finder's two Quick Actions, which follow their tools: with quickUschovna off, Send with Úschovna
/// leaves Finder's menu, and with the Compressor off, Compress with Essentials does (spec sheet
/// § Finder Quick Actions). PlugInKit is what keeps that choice; `pluginkit -e ignore` is the same
/// switch as unticking the action under Quick Actions › Customize…, and `use` ticks it again. Only
/// ever run when the user turns a tool's switch, never at launch.
enum FinderActions {
    private nonisolated static let logger = Logger(subsystem: "com.luksanss.Essentials", category: "finderActions")

    /// The extension's bundle identifier, or nil for a tool that has no Quick Action.
    static func identifier(for tool: Tool) -> String? {
        switch tool {
        case .send: "com.luksanss.Essentials.SendAction"
        case .compress: "com.luksanss.Essentials.CompressAction"
        case .windows: nil
        }
    }

    /// The last switch still being carried out, if any.
    private static var running: Task<Void, Never>?

    /// One switch after another: two started side by side would finish in either order, and a
    /// quick off-and-on could leave the action hidden with its tool on.
    static func setVisible(_ visible: Bool, for tool: Tool) {
        guard let identifier = identifier(for: tool) else { return }
        let previous = running
        running = Task {
            await previous?.value
            await run(["-e", visible ? "use" : "ignore", "-i", identifier])
        }
    }

    /// Off the main actor: the tool takes a moment. A failure is only logged; the worst it means
    /// is an action in Finder's menu that does nothing while its tool is off.
    @concurrent
    private nonisolated static func run(_ arguments: [String]) async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus != 0 {
                logger.error("pluginkit \(arguments.joined(separator: " "), privacy: .public) ended with \(process.terminationStatus, privacy: .public)")
            }
        } catch {
            let error = error as NSError
            logger.error("pluginkit couldn't run: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }
}
