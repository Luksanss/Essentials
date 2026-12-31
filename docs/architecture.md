# Essentials: architecture

How Essentials is built. What it does is `docs/spec.md`; the design it implements is
`design/prototype/Essentials-v1.dc.html` (final direction A · Shelf, with Custom…) and its spec
sheet `design/prototype/Essentials-v1-spec.dc.html`. Written 2026-12-16, brought up to what was
built on 2026-12-17 and to version 1.5 on 2026-12-28; the two source apps' own architecture files
(`../quickUschovna/docs/architecture.md`, `../betterTab/docs/architecture.md`) still explain the
parts that came over unchanged.

## One app, three tools

```
                     ┌────────────── AppModel (@Observable, main actor) ──────────────┐
 StatusItemController│ jobs · history · collection · bubble · panel · drag · tools     │
 DragMonitor ───────►│                                                                  │
 FileDrop (icon,zone)│  Presentation: ZoneContent · BubbleContent · PanelContent ·      │──► SwiftUI views (UI/)
 SurfacePresenter ◄──│                CustomContent · the icon's Glyph                  │     draw content, report
                     └──┬───────────────────┬───────────────────────┬──────────────────┘     through SurfaceActions
                        │ UploadService     │ CompressService       │ WindowsEngine
                        ▼                   ▼                       ▼
                 Send/ (Úschovna)     Compress/ (AVFoundation,   Windows/ (BetterTab's key tap,
                 from quickUschovna   ImageIO), new              switcher and counts)
```

- **One target, one model.** The app target is `Essentials` (`com.luksanss.Essentials`,
  `LSUIElement`, not sandboxed, hardened runtime, macOS 27, Swift 6 with
  `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`). Synchronized folders: files added under
  `Essentials/` join the target, so `project.pbxproj` rarely changes. Sparkle 2.10.0 is the only
  package.
- **The tools sit behind three contracts,** so the model never sees HTTP, AVFoundation or the key
  tap, and Debug builds can swap any of them for a stand-in:
  `UploadService` (`Send/UploadService.swift`, quickUschovna's), `CompressService`
  (`Compress/CompressTypes.swift`) and `WindowsEngine` (`Windows/WindowsEngine.swift`).
- **The views are a function of content.** The model turns its state into plain values
  (`Model/Content.swift`: `ZoneContent`, `BubbleContent`, `PanelContent`, `CustomContent`, and a
  `Glyph` for the icon), with every string as the spec sheet's § Every string has it. The views in
  `UI/` draw those values and report what the user did through the `SurfaceActions` protocol,
  which `AppModel` implements. So the wording is tested without a view, and every surface can be
  rendered to a PNG without the model (`--render-gallery`).
- **The model is one class in pieces.** `Model/AppModel.swift` holds the state; the actions are
  extensions, one per subject (`+Sending`, `+Compressing`, `+Presets`, `+Jobs`, `+Drag`, `+Bubble`,
  `+Panel`, `+Tools`, `+History`). `Model/Presentation/` turns state into content with pure functions. What
  the model needs of the Mac (the clipboard, Finder, the browser, Quick Look, the trackpad's tick,
  quitting, Launch at Login, `pluginkit`) is behind `AppEnvironment`, and the old apps behind `OldAppsWatching`, so the
  scenarios run with stand-ins and touch nothing.

## Where things are

| Folder | What | From |
|---|---|---|
| `Essentials/App/` | `AppDelegate`, `Updater`, `LaunchAtLogin`, `SettingsStore`, the old apps, migration, what Finder hands over | new, on quickUschovna's |
| `Essentials/Model/` | `AppModel`, jobs, records, `Content.swift`, `Presentation/`, formats | quickUschovna's `AppModel`, rewritten after the prototype's state machine |
| `Essentials/Send/` | The Úschovna client, zipping, measuring | quickUschovna, unchanged |
| `Essentials/Compress/` | `CompressTypes.swift` (the contract and the presets), the video and photo compressors, estimates, `AlreadyFits.swift` | new |
| `Essentials/Windows/` | BetterTab's engine behind `WindowsEngine` | BetterTab, unchanged apart from its shell |
| `Essentials/Surfaces/` | The status item, the surface windows, drag monitoring, drops, Quick Look (`FilePreview`) | quickUschovna, extended for several targets |
| `Essentials/UI/` | Glyphs, chrome, controls, the four surfaces' views, thumbnails, the QR code, dragging files out (`FileDragSource`) | quickUschovna's language, per the spec sheet |
| `Essentials/Debug/` | Debug control, the design gallery, BetterTab's self-test | both |
| `SendAction/`, `CompressAction/` | The two Finder Quick Actions (app extensions) | quickUschovna's `QuickAction/` |
| `scripts/` | Tests that run without Xcode's test runner, debug control | both |

## Jobs

The prototype's `mkJob`: one drop is one `Job`, of kind **send** (upload as one package),
**compress** (compress each file) or **chain** (compress, then send the results as one package).
A job is in stage *compress* or *upload*; a chain moves from the first to the second. Two workers
run side by side, one per stage: the first job in each stage is the running one and the rest wait,
so an upload and a compression overlap but two uploads never do. Sessions (`UploadSession`,
`CompressSession`) are kept per job, so Try Again resumes an upload where it stopped.

A drop isn't a job at once: its files are measured first, off the main actor. In that gap it's an
`ArrivingDrop`, which already counts as its tool's work, so the tool can't be switched off and
Quit asks first. A chain is quickUschovna's work from the start, and when its compression is done
it joins the end of the upload queue.

**Quitting** (`AppDelegate.applicationShouldTerminate`) cancels every job and answers
`.terminateLater`, then lets the app go when the cancelled work has cleared up or after 3 s,
whichever is first. The 3 s is a run-loop timer, not a task: while AppKit waits for the answer it
runs the run loop but doesn't serve the main queue, so a task alone would never get its turn.

The icon shows one ring: the running job with the most time left, with ↑ or the compress mark in
its centre. A chain is one ring across both steps, split by estimated time.

## The drop zone

`DragMonitor` follows file drags with global mouse monitors (no permission needed) and opens the
zone when one comes within 80 pt (`AppModel.drag`). The zone is one window; which target a drag is
over comes from the drag's location and `ZoneLayout.target(at:in:)`, the same geometry the view
lays out with, so the two can't disagree. What the zone offers is the prototype's `targets()`:
sending unless quickUschovna is off or paused; the presets and Custom… only when every dragged
item is a video or an image (`MediaKind.of`, by file type alone) and Compressor is on; with ⌥ held
only adding.

**A drag from the Dock can't be followed like that.** Finder and other apps put the files on the
system's drag pasteboard, and its change count says a drag has started. The Dock gives each drag a
pasteboard of its own (`CFPasteboardUnique-…`), so a file pulled out of the Downloads stack changes
nothing anyone can see, though its mouse events still come. So when the mouse goes down on one of
the Dock's windows and moves, an invisible window (`DragCatcher`) waits over the area where the
zone opens. The drag comes onto it, it reads the files from the drag itself, and it leaves; from
there `DragMonitor` follows the drag as any other. It's out only while that button is held,
because it would swallow clicks. The icon does the same for any drag that reaches it unnoticed.

**Before the drop, nothing is opened.** The files aren't the app's to read until they're dropped:
in Desktop, Documents or Downloads, opening one would raise macOS's permission prompt in the
middle of the drag. So the zone's estimates come from `CompressService.quickInfo`, which uses the
file's size and what Spotlight already knows; a size limit gives "about 18.8 MB" without knowing
more. "Won’t fit" needs the video's length, so without Spotlight's the tile keeps quiet
(`CompressEstimate`). After the drop (Custom…), `probe` reads the file for exact numbers.

**The zone's window takes the drop, not its view** (`Surfaces/FileDrop.swift` is the window's
dragging destination); `DropZoneView` must never register for drops itself. A drop that arrives
after its drag was written off has its target worked out afresh from the files, and one with no
target is ignored: it must never fall back to "the icon's first target", which would send a file
that was let go on a tile.

**The app's own drags aren't for it.** Files dragged out of the bubble or Recent (`FileDragView`,
an `NSDraggingSource` that only allows a copy) pass through the same drag pasteboard and over the
same icon. `AppModel.isDraggingOut` is on from the start of such a drag to its end; while it is,
`DragMonitor` follows nothing and the zone doesn't open, and the bubble doesn't go.

**The zone's height depends on the number of presets and on what's dragged**
(`ZoneLayout.height(of:smallTiles:hasFormats:)`). The area a drag has to reach
(`StatusItemController.dropZoneApproach`) follows the presets alone. It doesn't know the files yet,
and the formats' row, 36 pt, lies inside the 80 pt around it.

**Surfaces wait for the status item.** At launch the item's window starts at `{0,0,48,0}` and
slides into the menu bar over about 100 ms, so a bubble due at launch would land in the screen's
corner. `SurfacePresenter` shows nothing until the item has a place, and moves what's out when the
item moves.

## Compressor

- **Local only:** AVFoundation with the hardware encoders for video, ImageIO for photos. No
  ffmpeg, no network.
- **Never touches the original.** A result is a new file next to it, named
  "{name} ({preset}).mp4"; several results go into a new folder beside the last original, named
  from the time of the drop (`OutputNaming`). Writing there is the first time the app needs the
  folder itself, so macOS asks once per protected folder (Desktop, Documents, Downloads).
- **A size limit wins:** the bitrate is worked out from the duration, the resolution drops when the
  bitrate would be too thin for it, and a result that still comes out over the limit is encoded
  again lower, three encodes at most. If even the floor (360 lines) doesn't fit, the job fails
  with `CompressFailure.wontFit` before or after trying, and nothing is left behind. It aims at
  94 % of the limit (`VideoPlanner.limitMargin`): the hardware encoders overshoot by a few per
  cent, and the margin saves most second encodes.
- **Written elsewhere, then moved.** A copy is encoded in a temporary folder on the same volume
  (`.itemReplacementDirectory`) and moved next to the original only when it's whole, so a
  cancelled or failed run, or a quit, leaves nothing there.
- **AVFoundation's async reader and writer APIs,** which macOS 27 has in place of the deprecated
  ones. H.264 results are always 8-bit Rec. 709 (HDR is tone-mapped); HEVC keeps HDR.
- **The result goes on the clipboard as files,** so ⌘V pastes them into Discord or a mail.
- **A video that already fits isn't encoded** (`AlreadyFits`). AVFoundation says what's in the
  tracks, and `MP4Outline` reads the file's own boxes for what it doesn't say: that it's whole,
  that it isn't a QuickTime file under an .mp4 name, and that nothing outside the picture and
  sound names a place. The place is looked for as bytes, because there are several ways to write
  one. The result then *is* the original (`CompressedFile.isOriginal`), so whatever clears up
  after a cancel or a failure must only touch what the run made.
- **Converting is a compression with settings of its own** (`Conversion`, `CompressRequest.converts`):
  the same queue, temporary folder and naming, without a label. `Conversion.offered(for:)` goes by
  file names only, because it's asked during the drag. After the drop `AlreadyFits.isConverted`
  reads the file.
  - A video that can stay as it is goes through `VideoCompressor.copy`: an `AVMutableComposition`
    of the picture and at most one AAC track, exported with the passthrough preset. Nothing else
    goes in, so a camera's location track and metadata stay behind. The result is read back
    (`MP4Outline.isPlainAndPlaceless`, its length, size and sound), and if anything is off, it's
    encoded instead.
  - A picture that isn't encoded again takes along what a camera wrote among its frames. Some dash
    cams put the position there, so `PictureNotes` reads the first 300 frames' SEI messages and
    anything in them but Apple's or x264's own signature means encoding. `AlreadyFits` asks the
    same before it leaves an MP4 alone.
  - An encoded one gets more bits than a preset would give it: `VideoPlanner` holds a copy under its
    original's bitrate, which is right for a smaller file but too little for HEVC turned into H.264.
- **Presets** are the three in `CompressPreset.shipped` and up to three `KeptPreset`s. Settings
  keep the order by ID and the kept ones whole, so a shipped one's settings always come
  from the build; one that's missing from what was saved is put back.

## Quick Look

`FilePreview` drives the system's `QLPreviewPanel`. The panel's window keeps the keyboard, so the
preview comes to the front without it (`orderFrontRegardless`) and Space and Esc stay with
`SurfacePresenter`, which closes the preview before the panel. Quick Look asks the key window's
responders who fills it; `SurfaceWindow` answers. What it shows can be another process's view, so
a click on it may come in as a click in another app: `FilePreview.covers` keeps that from closing
the panel.

## BetterTab

BetterTab's engine came over whole: the key tap, the switcher watcher, the window index, the count
overlay, ⌘§'s switcher and the focuser (`../betterTab/docs/architecture.md`). Its shell didn't:
the menu, the status icon, its updater and Launch at Login are the shared ones now.
`BetterTabEngine` starts and stops all of it; while the tool is off, or the old BetterTab app
still runs, there's no tap, no polling and no need for Accessibility. The grant belongs to
Essentials' bundle ID and certificate, so it's asked for once more.

**⌘§ is also a registered hot key** (`Windows/Tap/WindowHotKey.swift`), which BetterTab didn't
have. While a password field has the keyboard, its app turns on secure input
(`EnableSecureEventInput`) and no event tap gets key presses; a hot key still should. It's only a
fallback: anywhere else the tap swallows ⌘§ first and no hot key comes. A hot key doesn't say when
⌘ goes up, so during a session it opened, and only then, `WindowHotKey` looks at ⌘ every 15 ms, and
with secure input on it also takes the switcher's own keys (A–L, arrows, Return, Esc). It lets go
of ⌘§ while the native ⌘⇥ switcher is up. The log says "⌘§ by hot key, past the tap" when it was
used. It reads no typing: macOS reports only the registered combinations.

## Finder Quick Actions

Two app extensions, each a headless `com.apple.services` action:
- **Send with Úschovna** (`SendAction/`) opens the selection with the app through Launch Services,
  as quickUschovna's did: `application(_:open:)` with file URLs means *send*, and nothing else
  does.
- **Compress with Essentials** (`CompressAction/`) opens `essentials://compress?p=<path>&p=…`.
  It's a different channel on purpose: if both arrived as opened files, a lost hint could turn a
  compression into an upload from the user's address. The URL scheme can only ever compress with
  the first preset, which makes a copy next to the original and goes nowhere; there is no URL that
  sends. The app reads the link back with `URLComponents` (`App/FinderLink.swift`) and treats the
  paths as untrusted: only those that exist and are videos or images are compressed.

Both arrive in `application(_:open:)` (`App/FinderHandover.swift`), on a cold launch before
`applicationDidFinishLaunching`, so the work waits one turn of the main queue. While a tool is off
its action is hidden with `pluginkit -e ignore`, and shown again with `-e use`. More, with what
was tried: `docs/quick-actions.md`.

**Every build registers its extensions.** macOS registers the two actions of every
`Essentials.app` it sees, DerivedData copies included, and Finder runs whichever it elects. A
second checkout or a worktree with an older `CompressAction` is therefore live in Finder; remove
such builds, or `lsregister -u` them, before trusting the menu.

## First launch

`OldApps` looks for `com.luksanss.quickUschovna` and `com.luksanss.BetterTab` among the running
apps. While one runs, its tool is *paused* (it leaves the drops or ⌘§ to the old app) and the
bubble offers to quit it. quickUschovna's sender address and links are read once from its
preferences and `~/Library/Application Support/quickUschovna/history.json`.

## Updates

quickUschovna's and BetterTab's updater: Sparkle, only when Check for Updates… is chosen, EdDSA
checked before anything is unpacked, Release builds only. It waits for running jobs before it
relaunches. Essentials has its own key pair: the public half is `SUPublicEDKey` in
`Essentials/Info.plist`, and the private one stays with the maintainer (`docs/releasing.md`
§ Updates). How a release is built, signed and published is in the same document.

## Testing without a mouse, Úschovna or a grant

Each script builds the app's own sources with the app's Swift settings into a harness; none needs
Xcode's test runner, and none sends anything.

- `scripts/uschovna/run-tests.sh`: the Úschovna client against a local mock, as in quickUschovna.
- `scripts/model/run-tests.sh`: the model's logic and wording on stand-ins, 62 scenarios, about
  15 s.
- `scripts/compress/run-tests.sh`: the real compressors on videos and photos the harness makes
  itself, 29 scenarios, about a minute.
- `scripts/windows/run-tests.sh`: BetterTab's tap machine, ⌘§'s hot key and the switcher model, which
  need no grant.
- `--render-gallery <dir> [--check-interactions]` (Debug): every surface and icon state as PNGs
  with an `index.html`, and clicks played on the real views.
- `--simulate` (Debug): stand-ins for Úschovna, the Compressor (unless `--real-compress`),
  BetterTab's engine and the old apps, with settings of their own; `Debug/Simulation.swift` lists
  the arguments. A simulated run never calls `pluginkit` and never registers a login item.
- `scripts/debug-control.swift` drives a running simulated copy (`Debug/DebugControl.swift` lists
  the commands; `--pid` addresses one copy). It's only listened to with `--simulate` or
  `--debug-control`, so a dev build in everyday use never obeys a command meant for a simulated
  one. `state` and `dump` write the model's state as JSON and a PNG of every surface that's out.
- `scripts/model/live-check.py`: plays the design's scenarios on a simulated copy and checks the
  real windows, their geometry, drops, the keyboard and Quit. It puts real windows under the menu
  bar for about two minutes and takes the keyboard for a few seconds. `drag_from_the_dock` hands
  the catcher and the icon files on a pasteboard of their own, through their dragging calls.
- BetterTab's self-test (`--self-test`) presses keys system-wide and needs the Accessibility
  grant, so only the maintainer can run it.

**A Debug build without `--simulate` is the real app:** the real Úschovna, the maintainer's
sender address (brought over from quickUschovna), the real key tap. Agents never start one.
