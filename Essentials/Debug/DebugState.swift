#if DEBUG
import AppKit
import os
import QuickLookUI

/// The app's state as JSON, and pictures of its surfaces: what `DebugControl`'s `state` and `dump`
/// write, so a scripted run can check what the model did and where the windows are.
enum DebugState {
    private static let logger = Logger(subsystem: "com.luksanss.Essentials", category: "debug")

    // MARK: Writing

    /// Writes the state to a file, as JSON with its keys in order.
    static func write(_ control: DebugControl, to url: URL) {
        write(state(of: control), to: url)
    }

    private static func write(_ state: [String: Any], to url: URL) {
        do {
            let data = try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
        } catch {
            let error = error as NSError
            logger.error("Couldn't write the state: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
        }
    }

    /// `state.json`, and a PNG at 2× of every surface that's on screen: `zone.png`, `bubble.png`,
    /// `panel.png`, `custom.png`. Each picture is the whole window, shadow room included. Nothing
    /// in the directory is removed, so a picture left by an earlier dump may still be there;
    /// `state.json` lists the ones this dump wrote, under `pictures`.
    static func dump(_ control: DebugControl, to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var pictures: [String] = []
        for (name, window) in zip(SurfacePresenter.windowNames, control.surfaces.windows) {
            guard window.isVisible, let view = window.contentView, view.bounds.width > 0, view.bounds.height > 0,
                  let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]),
                  (try? png.write(to: directory.appending(path: "\(name).png"))) != nil else { continue }
            pictures.append("\(name).png")
        }
        var state = state(of: control)
        state["pictures"] = pictures
        write(state, to: directory.appending(path: "state.json"))
    }

    // MARK: The state

    /// Everything a scripted run looks at: the model's state, what each surface shows, where the
    /// windows are, and with stand-ins, what was asked of them.
    static func state(of control: DebugControl) -> [String: Any] {
        let model = control.model
        var state: [String: Any] = [:]
        state["tools"] = Dictionary(uniqueKeysWithValues: Tool.allCases.map { tool in
            (tool.rawValue, ["on": model.isOn(tool), "paused": model.isOn(tool) && model.isPaused(tool), "busy": model.isBusy(tool)])
        })
        state["sendOn"] = model.sendOn
        state["accessibilityTrusted"] = model.isAccessibilityTrusted
        state["askingAboutOldApps"] = model.isAskingAboutOldApps
        // Whether there's an address, never the address: a state file may end up anywhere.
        state["senderSet"] = !model.senderEmail.isEmpty
        state["emailError"] = model.emailError ?? NSNull()
        state["icon"] = json(model.iconGlyph)
        state["unseenError"] = model.hasUnseenError
        state["jobs"] = model.jobs.map { job -> [String: Any] in
            let progress = IconPresentation.progress(of: job, speeds: model.speedGuess)
            let isRunning = job.id == model.runningUploadJob?.id || job.id == model.runningCompressJob?.id
            let row = PanelPresentation.activityRow(for: job, isRunning: isRunning, speeds: model.speedGuess)
            return ["id": job.id.uuidString, "kind": json(job.kind), "stage": json(job.stage), "phase": json(job.phase),
                    "label": job.label, "outputLabel": job.outputLabel, "bytes": job.bytes, "uploadBytes": job.uploadBytes,
                    "sent": job.sent, "fraction": progress.fraction, "ring": progress.ring, "running": isRunning,
                    "status": row.status]
        }
        state["bubble"] = model.bubbleContent.map(json) ?? NSNull()
        state["bubbleVisible"] = model.isBubbleVisible
        state["bubbleHovered"] = model.isBubbleHovered
        if let zone = model.zoneContent {
            var content = json(zone) as? [String: Any] ?? [:]
            content["height"] = ZoneLayout.height(of: zone)
            content["over"] = zone.over.map(name(of:)) ?? NSNull()
            content["mainTarget"] = zone.mainTarget.map(name(of:)) ?? NSNull()
            content["frames"] = ZoneLayout.frames(for: zone).map { entry -> [String: Any] in
                ["target": name(of: entry.target), "x": entry.frame.minX, "y": entry.frame.minY,
                 "width": entry.frame.width, "height": entry.frame.height]
            }
            state["zone"] = content
        } else {
            state["zone"] = NSNull()
        }
        state["drag"] = model.drag.map { drag -> [String: Any] in
            ["items": drag.items.map(\.lastPathComponent), "adding": drag.isAdding, "zoneOpen": drag.isZoneOpen,
             "bytes": drag.bytes ?? NSNull(), "estimates": json(drag.estimates),
             "targets": model.targets(for: drag).map(name(of:)),
             "over": model.isDragOverIcon ? "icon" : drag.over.map(name(of:)) ?? "none"]
        } ?? NSNull()
        state["draggingOut"] = model.isDraggingOut
        state["presets"] = model.presets.map { ["id": $0.id, "name": $0.name, "kept": $0.isKept] as [String: Any] }
        var preview: [String: Any] = ["open": model.environment.isPreviewOpen, "files": model.previewedFiles.map(\.path)]
        if FilePreview.shared.isOpen, let panel = QLPreviewPanel.shared() {
            preview["window"] = ["frame": rect(panel.frame), "key": panel.isKeyWindow, "level": panel.level.rawValue,
                                 "items": panel.dataSource?.numberOfPreviewItems(in: panel) ?? 0,
                                 "shows": (panel.currentPreviewItem?.previewItemURL).flatMap { $0 }?.path ?? NSNull()] as [String: Any]
        }
        state["preview"] = preview
        state["panelOpen"] = model.isPanelOpen
        state["panel"] = json(model.panelContent)
        state["custom"] = model.customContent.map(json) ?? NSNull()
        state["customSettings"] = json(model.customSettings)
        state["collected"] = model.collected.map { ["name": $0.url.lastPathComponent, "bytes": $0.bytes] as [String: Any] }
        state["history"] = model.history.map(json)
        state["lastClipboard"] = model.lastClipboard.map(json) ?? NSNull()
        state["lastOpened"] = model.lastOpened ?? NSNull()

        var windows: [String: Any] = [:]
        for (name, window) in zip(SurfacePresenter.windowNames, control.surfaces.windows) {
            windows[name] = ["visible": window.isVisible, "key": window.isKeyWindow, "frame": rect(window.frame),
                             "surface": rect(window.surfaceFrame), "ignoresMouse": window.ignoresMouseEvents]
        }
        state["windows"] = windows
        let catcher = control.dragMonitor.catcher.window
        state["catcher"] = ["visible": catcher.isVisible, "frame": rect(catcher.frame),
                            "ignoresMouse": catcher.ignoresMouseEvents]
        state["statusItem"] = control.statusItem.itemFrame.map(rect) ?? NSNull()
        if let anchor = control.statusItem.surfaceAnchor {
            state["anchor"] = ["left": anchor.left, "top": anchor.top, "screen": rect(anchor.screen)]
        }
        state["approach"] = control.statusItem.dropZoneApproach.map(rect) ?? NSNull()

        if let simulation = control.simulation {
            var stand: [String: Any] = [
                "online": simulation.upload.isOnline, "answering": simulation.upload.isAnswering,
                "uploadSessions": simulation.upload.sessionCount,
                "oldAppsRunning": simulation.oldApps.running.map(\.rawValue).sorted(),
                "quitRequests": simulation.oldApps.quitRequests.map(\.rawValue),
                "engineRunning": simulation.engine.isRunning, "promptsShown": simulation.engine.promptCount,
                "settingsOpened": simulation.engine.settingsOpenedCount,
            ]
            if let compress = simulation.compress { stand["compressSessions"] = compress.sessionCount }
            if let recording = simulation.recording {
                stand["desktop"] = [
                    "copiedLinks": recording.copiedLinks.count, "copiedFiles": recording.copiedFiles.map { $0.map(\.path) },
                    "openedLinks": recording.openedLinks.map(\.absoluteString),
                    "shownInFinder": recording.shownInFinder.map { $0.map(\.path) },
                    "previews": recording.previews.map { $0.map(\.path) }, "ticks": recording.tickCount,
                    "loginItemsOpened": recording.loginItemsOpenedCount, "beeps": recording.beepCount, "quits": recording.quitCount,
                ] as [String: Any]
            }
            state["simulation"] = stand
        }
        return state
    }

    // MARK: Names and shapes

    /// A zone target as the commands spell it: `send`, `add`, `cz:discord`, `czs:discord`, `custom`,
    /// `to:jpg`.
    static func name(of target: DropTarget) -> String {
        switch target {
        case .send: "send"
        case .add: "add"
        case .compress(let presetID): "cz:\(presetID)"
        case .compressThenSend(let presetID): "czs:\(presetID)"
        case .custom: "custom"
        case .convert(let conversion): "to:\(conversion.rawValue)"
        }
    }

    /// The other way round; nil for `none` and anything else that isn't a target.
    static func target(named name: String) -> DropTarget? {
        switch name {
        case "send": return .send
        case "add": return .add
        case "custom": return .custom
        default:
            if name.hasPrefix("czs:") { return .compressThenSend(presetID: String(name.dropFirst(4))) }
            if name.hasPrefix("to:") { return Conversion(rawValue: String(name.dropFirst(3))).map(DropTarget.convert) }
            if name.hasPrefix("cz:") { return .compress(presetID: String(name.dropFirst(3))) }
            return nil
        }
    }

    private static func rect(_ rect: NSRect) -> [String: Any] {
        ["x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height]
    }

    /// Any of the model's values as something `JSONSerialization` takes: structs as objects, enum
    /// cases as their name (with a payload, an object keyed by the name), optionals as the value
    /// or null. Through `Mirror`, so a field added to the content shows up here by itself.
    static func json(_ value: Any) -> Any {
        switch value {
        case let value as String: return value
        case let value as Bool: return value
        case let value as Int: return value
        case let value as Int64: return value
        case let value as Double: return value.isFinite ? value : String(describing: value)
        case let value as CGFloat: return Double(value)
        case let value as UUID: return value.uuidString
        case let value as URL: return value.isFileURL ? value.path : value.absoluteString
        case let value as Date: return ISO8601DateFormatter().string(from: value)
        default: break
        }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            return mirror.children.first.map { json($0.value) } ?? NSNull()
        case .collection, .set:
            return mirror.children.map { json($0.value) }
        case .dictionary:
            var object: [String: Any] = [:]
            for child in mirror.children {
                let pair = Mirror(reflecting: child.value).children.map(\.value)
                if pair.count == 2 { object[String(describing: pair[0])] = json(pair[1]) }
            }
            return object
        case .struct, .class:
            var object: [String: Any] = [:]
            for child in mirror.children { object[child.label ?? "?"] = json(child.value) }
            return object
        case .tuple:
            let children = Array(mirror.children)
            if children.allSatisfy({ $0.label.map { !$0.hasPrefix(".") } ?? false }) {
                var object: [String: Any] = [:]
                for child in children { object[child.label ?? "?"] = json(child.value) }
                return object
            }
            return children.map { json($0.value) }
        case .enum:
            guard let payload = mirror.children.first else { return String(describing: value) }
            return [payload.label ?? "?": json(payload.value)]
        default:
            return String(describing: value)
        }
    }
}
#endif
