# Essentials: product

One macOS menu-bar app that holds the maintainer's small everyday tools: **Send** (quickUschovna),
**Windows** (BetterTab) and a new one, **Compress**. Written 2026-12-12, before the design and
before any code. The names Send, Windows and Compress are working names; the design may rename
them.

## The problem

Two of the tools exist today as separate apps, each with its own repository, menu-bar icon,
updater, Launch at Login, release pipeline and permission story:
- **quickUschovna** (`../quickUschovna`, v1.0.54): drag files towards the menu-bar icon, drop
  them on the zone that opens under it, and an [Úschovna](https://www.uschovna.cz) link lands on
  the clipboard.
- **BetterTab** (`../betterTab`, v1.0.97): ⌘§ (the key above Tab) is ⌘⇥ for the front app's
  windows, and the native ⌘⇥ switcher shows a window count on apps with more than one window.

A third is wanted: a quick way to make a video (or photos) small enough for Discord, Instagram or
an email. The maintainer, 2026-12-12: record a video, it doesn't fit on Instagram or Discord, so
drag it onto the app and it gets compressed by the parameters picked. A third standalone app would
mean a third icon, a third updater and a third release pipeline. Instead, all three go into one
app.

## The bar

**No tool gets a step slower than its standalone app is today.** Send is still one drop and the
link is on the clipboard; ⌘§ and the ⌘⇥ counts behave exactly as BetterTab's do. Compress has to
meet the same bar from the start: in the common case one drop, no dialog.

Both source apps exist because the alternatives were bloated (BetterTab: "DockDoor does this too,
but it's bloated"; quickUschovna: "fewer steps than the website"). Putting three tools in one app
must not undo that. Essentials is not a platform: no plugins, no tool store, no dashboard.

## What carries over

- **Send** carries over as specified in `../quickUschovna/docs/spec.md`: the drop zone, the
  bubble, the panel, ⌥-drop collecting, the Finder Quick Action, resuming after a dropped
  network. Its prototype, "quickUschovna v1", is the starting point for the visual language of the
  whole app: 300 pt surfaces hanging from the menu-bar icon.
- **Windows** carries over as specified in `../betterTab/docs/spec.md`: ⌘§'s switcher (design v6,
  direction 3) and the ⌘⇥ window count (design v8, direction C). Both are built and liked; the
  design doesn't touch them. BetterTab's only other UI is its menu (active or not, version, Launch
  at Login, Check for Updates…, Quit), which the shared panel replaces.
- **Shared, once instead of per tool:** the menu-bar icon, the panel, Launch at Login, Check for
  Updates… (Sparkle, only on request) and Quit.

## What's new: Compress

Drop a video or photos on the app, pick how small (or don't, when the default is right), and get a
new file that fits, next to the original and on the clipboard, ready to paste into Discord. The
detail is `docs/design-brief-compress-v1.md`. Its shape so far:
- **Presets** carry the parameters: a target size ("under 10 MB" for Discord) or a quality, a
  resolution and frame-rate cap, the codec, audio, and for photos the format, size and whether
  location data stays.
- **Local only.** It runs on the Mac's own encoders through AVFoundation, VideoToolbox and
  ImageIO. Nothing is uploaded, and no ffmpeg (its licence and size, and the hardware encoders
  are faster on Apple silicon); to be confirmed when it's built.
- **The original is never touched.**
- **It meets Send:** a video that can't fit a target without looking terrible is better sent as an
  Úschovna link, so Compress can hand it over.

## Open questions for the design

The briefs (`docs/design-brief-essentials-v1.md`, `docs/design-brief-compress-v1.md`) ask Claude
Design to answer these; the maintainer picks:
1. **One drop zone, several destinations.** Today the zone means "send". With Compress it can also
   mean "compress, with this preset" or "compress, then send". How the drop picks one without an
   extra click is the central design problem.
2. **One icon for every tool's activity**: an upload and a compression at once, and BetterTab's
   "needs Accessibility" state.
3. **Switching a tool off.** Someone who only wants ⌘§ shouldn't get a drop zone, and someone who
   only sends files shouldn't be asked for Accessibility.
4. **The old apps.** Essentials replaces quickUschovna and BetterTab. Running BetterTab alongside
   would take ⌘§ twice, and quickUschovna would open a second drop zone. The first launch has to
   deal with that.

## Open questions for the build

Not for the design, decided when implementation starts:
- **How the code comes over:** copied from the two repositories at a named commit, or imported with
  history (`git subtree` or a merge of unrelated histories into subfolders), which keeps `git
  blame`.
- **Settings migration:** quickUschovna's sender address and link history, and Launch at Login,
  read once from the old apps' preferences.
- **The Accessibility grant** belongs to the bundle ID and the signing certificate, so Essentials
  (a new bundle ID) is granted once more, even though BetterTab was.
- **The old repositories:** frozen with a pointer to Essentials, or kept releasing.
