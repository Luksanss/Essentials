# Handoff

Written 2026-12-31 with `v1.5.1`, the fifth release. The app was built on 2026-12-16 and 17 from
Claude Design's "Essentials v1" (direction A · Shelf, with Custom…) and the maintainer has used the
released app since. `v1.5.1` adds what they asked for on 2026-12-31, converting to another format
("HEIC to JPG and so on"): a row of formats at the bottom of the zone (`docs/spec.md` § Converting).
The handoff before it, for `v1.5.0`, is `docs/archive/handoffs/2026-12-31.md`.

**The brief.** One macOS menu-bar app, Essentials, replaces quickUschovna (`../quickUschovna`,
v1.0.54) and BetterTab (`../betterTab`, v1.0.97), and adds a third tool, the Compressor: drop a
video or photos and get a smaller copy that fits Discord, Instagram or an email. Why:
`docs/product.md`. What it does: `docs/spec.md`. How it's built: `docs/architecture.md`.

**Convention.** The current handoff lives at this path and is rewritten in place by every
`/handoff-update`. It's archived only **at a release**, when `dev` is merged into `main` because
the maintainer says a version works. At that point it's copied to
`docs/archive/handoffs/<ISO date>.md` in the same commit, with a topical suffix such as `-ci` (not
a number) if that date is taken. If the merge goes through a GitHub pull request, the archive
can't be in the merge commit, so the next `/handoff-update` on `dev` writes it. This file is then
started fresh. Never leave the live handoff under `docs/archive/handoffs/`; readers are told to
treat that directory as historical only.

This document records what is **not** obvious from the code or `git log`: decisions and the
reasoning behind them, findings that were expensive to learn, and the next action. There's no
ticket tracker; the next action below is the backlog.

## Working copy state

- **`main`** is at `2b82bb3`, the merge of pull request 5 that `v1.5.1` was released from. The
  repository is public, at `github.com/Luksanss/Essentials`.
- **`dev`** has the same code as `main` and is pushed to `origin/dev`. There are no other branches
  and no worktrees.
- **Builds** are in `build/DerivedData.noindex` (Debug and Release), signed with the maintainer's
  Apple Development certificate. macOS has registered both builds' Quick Actions, so **Finder's
  menu already has "Send with Úschovna" and "Compress with Essentials" from them**; the first
  launches the real app and sends.
- **The maintainer runs the released app from `/Applications`,** so building in
  `build/DerivedData.noindex` doesn't touch it. On 2026-12-17 they ran the Release build from that
  folder first, and its first launch registered that path as the login item; whether the login
  item points at `/Applications` now hasn't been checked.
- **The source apps** are untouched and were running the whole time: quickUschovna's `dev` is at
  `09576dc` (v1.0.54), BetterTab's at `c42bcbf` (v1.0.97).

## What was checked, and how

All on 2026-12-31 for `v1.5.1`, on `dev`, by the commands in `CLAUDE.md` § Branches, commits and
handoffs:
- Debug and Release build with no warnings of ours; `scripts/uschovna` 25 scenarios,
  `scripts/model` 62, `scripts/compress` 29, `scripts/windows` 98 checks.
- `--render-gallery … --check-interactions`: 91 checks. The new states were looked at in light and
  dark.
- `scripts/model/live-check.py`: 397 checks on a simulated copy with the real windows, among them
  the new row under the drag and a drop on it. An earlier run failed 4 because the maintainer was
  typing at the time (§ Findings).
- Real conversions through the whole app (`--simulate --real-compress`) on files ffmpeg made, which
  aren't in the test suite: an x264 MOV and one with a longer, switched-off second sound came out
  with the very same picture; one with a position written among its frames was encoded and lost it,
  as a MOV, as an MP4 and for Discord. Every original was byte-identical afterwards.
- A second reader went through the change before the release. It found six faults, all fixed or
  written down: a photo with a place could lose quality when it was only converted, the zone
  promised one file where several could come, a bar could stick, a rewrap spoiled the guess for the
  next job's time, a position in the picture's own stream would have gone along, and a video over
  4096 × 2304 isn't full size (`docs/spec.md` says so).

After the release: the run's every step passed, `v1.5.1` is the latest release with its two notes,
and the appcast offers 1.5.1 as build 53. Whether Sparkle updated the maintainer's copy to it isn't
known yet.

What was checked for the releases before is in the archived handoffs. Not repeated since: the
release scripts by hand.

**Never run by an agent, on purpose:** a Debug or Release build without `--simulate` (it's the real
app, with the real Úschovna and the maintainer's address), and any real upload.

## Next action

1. **What in `v1.5.1` only a hand can check:** a real HEIC and a real MOV from an iPhone onto the
   new tiles, and whether the bottom row is easy to hit in a real drag.
   **And still from `v1.5.0`:**
   - the tick, felt on the trackpad during a real drag from Finder. macOS may keep quiet for an app
     that isn't the active one; nobody has felt it yet;
   - dragging a file from the bubble, and from a row in Recent, into Discord, Finder and a mail:
     that it lands, and that Essentials' own zone stays closed;
   - Send as Link on a real video that won't fit (a real upload from the maintainer's address);
   - a file of 15 to 20 MB into Discord on a free account, and one of about 14 MB into iCloud Mail;
   - a QR code with a phone;
   - Space on a row of Recent, and a click inside Quick Look, which must not close the panel.
2. **Still open from before:** ⌘§ with the cursor in a password field (a quick tap, and held with a
   letter; if it works, the log has "⌘§ by hot key, past the tap"). And, never reported back on:
   ⌥ during a drag, the zone on a second display and over a full-screen app, BetterTab's
   `--self-test`, both Quick Actions from Finder's menu and that switching a tool off hides its
   action, macOS's folder prompt, real iPhone footage (HDR, slow motion, a long 4K clip), and
   Launch at Login from `/Applications`.
3. **One last release of each old app** that unregisters its login item when it finds Essentials,
   so "Quitting also stops them opening at login" becomes true. Today Quit Both opens System
   Settings › Login Items instead.
4. **The Compressor's own design** (`docs/design-brief-compress-v1.md`) never came. Keeping,
   ordering and deleting presets is built without it, and so is where a fourth tile goes; a
   preset can't be edited in place.
5. **What's left of the ideas of 2026-12-28,** not picked: noticing a file that was sent already,
   offering a finished screen recording, and App Intents.

## Decisions already settled

- **One app with one menu-bar icon, replacing quickUschovna and BetterTab** (the maintainer,
  2026-12-12): three standalone apps would mean three icons, updaters, Launch at Login switches
  and release pipelines.
- **The Compressor is a tool inside Essentials, not a separate app** (same day).
- **Design before code** (same day); the design was picked on 2026-12-16: direction **A · Shelf,
  with Custom…**, the tools named **quickUschovna**, **Compressor** and **BetterTab**.
- **Branch policy as quickUschovna's** (the maintainer, 2026-12-12): work on `dev`; agents push
  `dev` and open the `dev` → `main` pull request at a release; only the maintainer merges. On
  2026-12-26 they had the agent merge pull request 2 and start its release run, on 2026-12-28
  merge pull request 3 and the one for `v1.5.0`, and on 2026-12-31 the one for `v1.5.1`, each for
  that release only.
- **⌘§ is a hot key as well as a tap** (the maintainer, 2026-12-28), as a fallback for password
  fields only. The tap stays first because a hot key gives neither the ⌘ release nor repeats.
- **A fourth preset shares Custom…'s row** (2026-12-28; the maintainer asked for the place to be
  worked out before building it, the choice is the agent's). The first three keep their big tiles
  and the zone its height, so nothing moves for someone with three. Six is the most: a seventh
  would need a third row, and every row makes a drop slower to aim.
- **Shipped presets can be moved, not changed or deleted,** so a new version can follow a
  service's new limit, as `v1.5.0` did with three of them.
- **Formats are a row at the bottom of the zone** (2026-12-31; the maintainer asked for converting,
  the place is the agent's choice), so the tiles people already aim at didn't move. Only formats
  that would change something are offered, and an MP4 gets no row. No "then send" there: small
  tiles with a strip would be too small to hit.
- **A conversion is full size and high quality, and its result has no "(JPG)" in its name:** the
  extension says it. HEIC is saved one quality step lower than JPG, because the top step takes
  twice the bytes and HEIC is chosen to be small.
- **Send as Link uploads only on that click,** and sends the originals alone. The bubble waits, so
  a 5 s timeout can't take the choice away.
- **A video is left alone only when nothing about it could be a problem** (`AlreadyFits`); in doubt
  it's encoded. The check for a place reads bytes, so a chance match costs an encode and never
  sends a location along.
- **Versions count releases from 1.5 on** (the maintainer named `v1.5.0`): `1.5.2` is next
  (`docs/releasing.md` § Versions). The build number is still the commit count.
- **BetterTab's two overlays aren't redesigned;** its engine came over whole, its menu didn't.
- **Compress with Essentials hands over a link, Send with Úschovna hands over files**
  (2026-12-16). Opened files mean *send*, a real upload; if a compression came the same way with a
  hint beside it, a lost hint would upload. No link can send.
- **No ffmpeg.** AVFoundation's hardware encoders and ImageIO only: nothing to bundle, license or
  update, and it's fast (a 40 s 1080p clip in about 10 s).
- **The Compressor aims at 94 % of a size limit,** so the zone says "about 18.8 MB" for Discord's
  20: the encoders overshoot by a few per cent, and the margin saves a second encode.
- **The folder for several results keeps the design's name** `dd.mm.yyyy:hh.mm`, although Finder
  shows the colon as a slash.
- **The release pipeline is the source apps', and where they differed the stricter one**
  (2026-12-17; the mix is the agent's call). Xcode signs first with the identity and the app is
  signed again without get-task-allow, as in BetterTab; the extensions are signed again inside
  out with their own entitlements, as in quickUschovna. Every stop of either script is kept:
  nothing unexpected nested in the app, sandboxed extensions, the hardened runtime, no
  get-task-allow in any Mach-O, an unchanged designated requirement. One was added: the app, the
  extensions and Sparkle's framework must come from one team, because quickUschovna's script made
  that true by signing the framework itself and this one leaves it to Xcode.
- **Releases aren't notarized,** like the other two apps' (the maintainer's "free route" of
  2026-09-29, `../betterTab/docs/handoff.md`): an Apple Development certificate can't be
  notarized, so the first launch needs Open Anyway.
- **Essentials gets its own Sparkle key,** under the keychain account `Essentials`, as
  quickUschovna got its own: a leak or a loss then affects one app.
- **The disk image's background is the other two apps' layout with the cube in it,** drawn by an
  agent (`design/dmg/`), not by the designer. The cube's sides use the dark icon's full teal and
  indigo, since the light icon's pale ones fade into a light page.
- **Where the app differs from the prototype** is listed in `docs/spec.md` under "*Differs from*"
  and marked the same way in the code; each is a case where the prototype would have sent, lost or
  hidden something.

## Findings worth keeping

The source apps' findings carry over with their code: `../quickUschovna/docs/handoff.md`,
`../betterTab/docs/handoff.md` and both `docs/archive/handoffs/`. Essentials' own:

- **Every build's Quick Actions are live in Finder.** macOS registers the extensions of every
  `Essentials.app` it sees, DerivedData and worktree copies included. During the build a worktree
  still had a placeholder Compress action that opened files with the app, which means *send*: one
  click in Finder would have uploaded. Before trusting Finder's menu, list them
  (`pluginkit -m -A -D -v -i com.luksanss.Essentials.CompressAction`) and remove or
  `lsregister -u` every copy that isn't `dev`'s.
- **A release build has the dev builds' designated requirements.** Built with
  `scripts/build-release.sh` and the Mac's identity, the app's and both extensions'
  `codesign -d -r-` matched the Release build's in `build/DerivedData.noindex` exactly, so an
  Accessibility grant given to a dev build holds for a release and the other way round.
- **Xcode signs the sandboxed extensions without a provisioning profile** when told to sign by
  hand (`CODE_SIGN_STYLE=Manual`, an identity, the team, an empty
  `PROVISIONING_PROFILE_SPECIFIER`), which is what the release build does.
- **A local release build is one more live copy in Finder:** `pluginkit` listed its two actions as
  `1.0.27` beside the dev builds' within seconds. `lsregister -u` on the app, then deleting
  `build/release-DerivedData.noindex`, took them out again.
- **Agent worktrees are cut from `main`, not `dev`,** so an agent has to fast-forward to `dev`
  first. During the build their work came back by cherry-pick, which keeps `dev` linear.
- **The Accessibility grant follows the bundle ID and the signing certificate.** Sign every build,
  Debug included, with the Apple Development certificate (Team `5KDU5HYH35`) or the grant is lost
  on each rebuild. Automatic signing took the three new bundle IDs without any change in the
  developer account.
- **⌘§ goes silent while an app has secure input on, and nothing logs it.** That a password field did
  it here is the likely cause, not a seen one. On 2026-12-28 the maintainer reported it dead in an
  incognito window, and the unified log showed this much: every
  ⌘§ the tap got had switched windows (`log show --info`, category `windows-switch`; WindowServer
  logs "current space changed" beside it), two of them from that very window, and during the 18 s
  and 16 s they were stuck there the tap got none. In the first stretch Chrome had asked for Touch
  ID to fill a password. Chrome imports `EnableSecureEventInput`. So incognito itself isn't it.
- **A camera can write its position into the picture itself.** H.264 has room for notes among the
  frames (SEI messages with user data), and some dash cams are said to put the GPS there; no
  container metadata shows it and a rewrap keeps it. `v1.5.0` would have left such an MP4 alone as
  "already fits". Apple's encoder and x264 write notes there too, each with a signature of its own,
  about their settings.
- **macOS can't write WebP** (ImageIO reads it), so it's a format to convert from only.
- **Someone typing at the Mac while `live-check.py` runs types into it.** Its name-a-preset scenario
  then fails with their letters in the name; run that one again.
- **Spotlight knows a screen recording by `kMDItemIsScreenRecording == 1`.** On macOS 27.3
  `kMDItemIsScreenCapture` is empty for one.
- **macOS lets ⌘§ be registered as a hot key** beside a running copy of the app whose tap has it.
- **Nothing may be opened before a drop.** In Desktop, Documents or Downloads, opening a dragged
  file raises macOS's permission prompt in the middle of the drag. The zone's estimates therefore
  come from the file's size and Spotlight's metadata only.
- **A drag from the Dock never touches the system's drag pasteboard.** The Dock writes the files to
  a one-off `CFPasteboardUnique-…`, so watching `NSPasteboard(name: .drag)`'s change count, as
  quickUschovna does too, misses every drag out of a Dock stack. Measured on macOS 27: the count
  stood still through whole drags from the Downloads stack, while global mouse monitors got every
  down, move and up. Until 2026-12-26 such a drag opened no zone even on the icon, and a drop
  there went to the first target: it sent.
- **An empty transparent window lets a drag fall through** unless `ignoresMouseEvents` has been set
  to `false` outright; the default isn't enough. With it set, the window server finds the window
  though nothing is drawn. Finding whose window is under the pointer (`CGWindowListCopyWindowInfo`,
  the owner's pid) needs no permission.
- **The status item isn't in the menu bar at launch.** Its window starts at `{0,0,48,0}` and
  slides in over about 100 ms; a surface shown before that lands in the screen's corner.
- **While AppKit waits for `.terminateLater`'s answer, the main queue isn't served** if Quit came
  from a block on it; only the run loop runs. The 3 s deadline is a run-loop timer for that
  reason. The first version, a task, never fired.
- **Finder shows a colon in a file name as a slash,** and can't show a colon at all.
- **A test that makes a `UserDefaults` suite per scenario leaves a plist per scenario** in
  `~/Library/Preferences`. The model's scenarios keep their settings in memory instead
  (`SettingsStore` takes a small protocol).
- **Quick Look says what it shows only a tenth of a second after it opens,** so a test has to wait
  for it. It opens in front of the panel without taking the keyboard, if it's ordered front and not
  made key.
- **A drag the app starts itself changes the drag pasteboard like any other,** and the app's own
  mouse monitors see no mouse-down for it. Without `AppModel.isDraggingOut` its own zone would open
  for a file being dragged out of its bubble.
- **Discord's limit for free accounts is 20 MB since August 2026** by its File Attachments FAQ; an
  older Account Caps page still says 10.
- **Debug control listens only with `--simulate` or `--debug-control`.** It obeys any process on
  the Mac, so an everyday dev build must not hear a command meant for a simulated one.
- **Return in a text field leaves its text selected,** so the next typing replaces it: after
  "That doesn’t look like an email address", typing starts the address over.
- **macOS 27 deprecates AVFoundation's old reader and writer calls;** the Compressor uses the
  async ones. HEVC from the hardware encoder overshoots its bitrate more than H.264.
- **A low bitrate decides the picture size from thresholds tuned on camera footage,** so a screen
  recording under a tight limit can come out smaller than it needed to.

## Known gaps

- Nothing in § Next action 1 and 2 is confirmed.
- A drag from another app that keeps its files on a pasteboard of its own opens the zone only once
  it's on the icon: the catcher waits for the Dock's alone.
- In a password field, ⌘⇥ pressed while ⌘§'s switcher is open doesn't close it, because no tap sees
  the Tab: letting go of ⌘ then opens a window and switches app. ANSI keyboards have no hot key.
- No CI for the checks; they run locally.
- The first launch of a release needs Open Anyway: nothing is notarized.
- A preset can't be edited in place. Photo copies lose HDR gain maps, maker notes and XMP.
- BetterTab's "Can’t find the ⌘⇥ switcher" state is only logged; the design has no place for it.
- Converting shows no time or size before the drop, and a video over 4096 × 2304 that has to be
  encoded comes out smaller although the tile says "full size".
- A small video that isn't already what the preset makes (a .mov, HEVC, one with a location) is
  still encoded and can come out about its own size: the Compressor never makes a file bigger, but
  doesn't say when there was nothing to gain.
- "Won’t fit" in the zone needs Spotlight to know the video's length. On a disk that isn't indexed,
  or for a file made a moment ago, the warning comes only after the drop. It hasn't been seen with
  Spotlight's real data: the Mac's Spotlight didn't get to the probe file while it was tried.
- A long .mov or HEVC file that's already under the limit, but can't be encoded under it, is told
  it "won’t fit in 20 MB" although as it is it would. It's rare (over 20 minutes in under 20 MB).
