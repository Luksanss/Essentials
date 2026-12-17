# Design brief: Essentials v1

Written on 2026-12-12 for Claude Design, which now lives in Claude (the standalone claude.ai/design
closes on 2026-12-14). New project, no base file. Attach or link the two earlier designs, which
were migrated into Claude as artifacts: **"quickUschovna Prototype Review"** (with
`quickUschovna v1.dc.html`, also in `../quickUschovna/design/prototype/`) and **"Mac Window
Switcher Prototype"** (with `Window Switcher v8.dc.html`). Compress, the new tool, gets its own
brief afterwards (`docs/design-brief-compress-v1.md`); this one designs the app around it.
Everything below the line is the prompt.

---

Make **Essentials v1**: an interactive prototype of a macOS 27 menu-bar app that brings three
small tools into one app with one menu-bar icon. Show it on a mock macOS desktop with a menu bar,
a Finder window holding a few files (a 2.4 GB video, a 480 MB screen recording, six HEIC photos, a
PDF, a folder), and the app's icon in the menu bar. The app has no window and no Dock icon;
everything it shows hangs from that icon, except the two keyboard overlays of the Windows tool.

The UI copy is **English**. The strings below are a starting point; improve them if a shorter one
says the same.

## Why

The maintainer has two menu-bar apps of their own, and wants a third:
- **Send** (today the app "quickUschovna"): drag files towards the menu-bar icon, drop them on
  the zone that opens under it, and a link from Úschovna, the Czech file-transfer service, lands
  on the clipboard. The attached "quickUschovna v1" is its design, built one to one and used
  daily.
- **Windows** (today the app "BetterTab"): ⌘§, the key above Tab, is ⌘⇥ for the front app's
  windows, drawn as tiles with each window's outline on its display and a home-row letter; and
  the native ⌘⇥ switcher shows a small window-count capsule on apps with more than one window.
  The attached "Window Switcher v8" has both (⌘§ is direction 3, the count is direction C).
- **Compress** (new): drop a video or photos on the app, and get a smaller file that fits Discord,
  Instagram or an email, next to the original and on the clipboard. It gets its own detailed
  brief next; here, design its place in the app.

Three apps would mean three icons, three updaters, three Launch at Login switches and three
permission stories. Essentials makes it one. **The bar: no tool may get a step slower than it is
as a standalone app.** Send stays one drop with no confirmation. ⌘§ and the ⌘⇥ count stay exactly
as they are. Both apps exist because the alternatives were bloated, so Essentials is not a
platform: no plugins, no tool store, no dashboard.

## What stays as it is

- **The Windows tool's two overlays,** the ⌘§ switcher and the ⌘⇥ count. Show them for
  reference only; don't redesign them.
- **Send's behaviour** from quickUschovna v1: one drop is one package with one link; folders are
  zipped; the first send asks for the sender email in the bubble; over 30 GB is refused; a dropped
  network resumes; ⌥ held while dropping collects files from several folders into one package
  ("Ready to send", with Send and Clear); the bubble ("Link copied", what was sent, "Expires
  Oct 18"); the Finder Quick Action "Send with Úschovna".
- **The visual language** of quickUschovna v1: 300 pt surfaces hanging from the icon, radius 14,
  the HUD material, hairline separators, entrances of 120 ms. Change it only where three tools
  need something it can't do, and say what changed and why.

## What to design

### The menu-bar icon

One monochrome template glyph, about 16–18 pt, for Essentials as a whole: it can't be Send's
parcel any more. Suggest a motif. **Don't use Úschovna's logo, its colours or anything like
them**: Send is unofficial. Design its states, now from any tool:
- idle;
- a file drag over it or the drop zone (a drop target);
- working, with progress at that size (Send's ring today): an upload, a compression, or both at
  once. Say how two jobs show: one combined ring, the busier one, or something else;
- reconnecting (an upload waiting for the network);
- done, for the 2–3 seconds a bubble is out;
- needs a look (an error), until the bubble is seen or the panel opens;
- the Windows tool lacks the Accessibility permission, so ⌘§ does nothing. Today BetterTab's own
  icon shows that. Decide whether it belongs on the icon at all, or only in the panel.

### The drop zone, now with more than one destination

**This is the central problem.** Today a file drag near the icon opens a 300 × 88 pt zone under
it ("Drop here to send"), and the drop sends. With Compress, a drop can mean:
- send it with Úschovna;
- compress it, with a preset ("Discord", "Instagram", "Email"…; the Compress brief details
  them);
- compress it, then send the result with Úschovna.

The drop must pick its destination by where it lands, without a click after it, and the default
path (whatever the maintainer does most) must stay one drop. Keep today's rules: the zone opens
only for file drags that come within about 80 pt of it, not for every drag on the screen; it fades
in; it says what's being dragged and its size. What it offers can depend on what's dragged:
Compress only takes videos and images, so a folder or a PDF only gets Send. ⌥-drop collecting has
to keep working, or be redesigned if it clashes with your answer; say which.

**Design three directions,** each complete, behind a prototype toggle, and recommend one. For
example: a zone split into a few labelled targets; a zone with Send plus a row of preset chips; one
zone where a modifier key or the drop's position on it chooses. Show each with a video, with
photos, and with a folder.

### The panel

A click on the icon opens one panel, in the same family as Send's panel today, as compact as a
menu. It holds:
- **Activity,** across tools: what's uploading or compressing, with a bar, status and time left,
  the queued jobs under it, and cancel on each. "Ready to send" (the ⌥ collection) as today.
- **Recent:** Send's links from the last 14 days (click copies again, ↗ opens), and Compress's
  results (click puts the file on the clipboard again, a secondary action shows it in Finder).
  Decide whether that's one list or one per tool.
- **Tools:** each tool with an on/off switch and a one-line status. Send: the sender email,
  editable in place, as today. Windows: "⌘§ is on" or "Needs Accessibility", with a way to System
  Settings. Compress: its presets (the Compress brief designs editing them).
- **Launch at Login, Check for Updates…, Quit Essentials.** Quitting while something is running
  asks first.

A tool switched off disappears from the drop zone and the panel's activity, and Windows switched
off stops needing Accessibility. Show the app with only one tool on: what's left of the zone and
the panel then.

If the panel gets too long for a menu-sized surface, propose a structure (sections, a disclosure,
a second level). A separate settings window is allowed only if you show why the panel can't hold
it.

### The first launch

Essentials replaces two apps that are installed and running. No onboarding screens and no tour,
but three things have to happen:
- **The old apps.** If quickUschovna or BetterTab is running, both would act on the same drags
  and the same ⌘§. Design how Essentials says so once and offers to quit them (and to keep them
  from launching at login).
- **Accessibility** for Windows: asked once, only while Windows is on. Today BetterTab asks at
  launch through the system prompt.
- **Send's settings** (the sender email, Recent) are taken over from quickUschovna silently; no
  UI unless something is missing. Show that the first send still asks for the email when there is
  none.

### The Finder Quick Actions

"Send with Úschovna" stays. Compress adds one or more ("Compress", or one per preset). Design
their labels and icons in Finder's Quick Actions menu, and say how many there should be.

### The app icon

Essentials' app icon, for Finder, Launchpad and System Settings, in the macOS 27 style, related to
the menu-bar glyph.

### For everything

- light and dark mode, the system accent colour, system materials and system fonts;
- animations of at most 150 ms, or none;
- everything hangs from the icon, on the display whose menu bar holds it;
- sizes, durations and dates in the system's locale; the mock uses English ones ("2.4 GB",
  "Oct 18").

## Scenarios

A scenario picker, as in a prototype. Real drags from Finder can't happen, so the mock Finder's
files are draggable chips, and the speeds are prototype controls.

1. **First launch,** with quickUschovna and BetterTab still running and Accessibility not granted.
2. **One video** dragged near the icon: the zone, each destination, then the result.
3. **A folder** dragged: only Send.
4. **Six photos** dragged: Compress's photo targets.
5. **Compress, then send:** a 480 MB screen recording that's then uploaded as one link.
6. **An upload and a compression at once:** the icon and the panel.
7. **The panel with history:** five links (one expiring tomorrow) and three compressed files.
8. **Windows without Accessibility,** in the icon (if you show it there) and the panel.
9. **Only one tool on,** each of the three in turn.
10. **⌥-drop collecting** files from two folders, then Send.
11. **The ⌘§ switcher and the ⌘⇥ count,** unchanged, for reference.
12. **A very long file name** in the zone, the bubble and the panel.

## What to deliver

- `Essentials v1.dc.html`: the prototype, with the scenario picker and the three drop-zone
  directions behind a toggle, and which one you recommend and why.
- A short spec sheet: sizes, radii, spacing and colours for light and dark, and every string, so
  it can be built one to one in SwiftUI.

## Don't add

- a main window, a Dock icon, onboarding screens or a tour;
- one menu-bar icon per tool: that's what Essentials replaces;
- plugins, a tool store, a dashboard or usage statistics;
- changes to the ⌘§ switcher or the ⌘⇥ count;
- recipients, messages or accounts for Send; Úschovna's logo or colours;
- settings beyond those listed: the sender email, the tool switches, Compress's presets, Launch at
  Login;
- automatic update checks, analytics, or anything about the user sent anywhere (Send goes only to
  Úschovna, and Compress never goes online).
