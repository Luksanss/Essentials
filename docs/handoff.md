# Handoff

Written 2026-12-17, at the end of the session that built the app; brought up to date on 2026-12-28
after the third release. The design (Claude Design's
"Essentials v1", direction A · Shelf, with Custom…) was picked on 2026-12-16 and all of it is
implemented: the three tools, the four surfaces, the two Finder Quick Actions and the
icon. A later session the same day brought the release pipeline over from the two source apps
(`docs/releasing.md`), and `v1.0.35`, the first release, went out that day. `v1.0.37` followed on
2026-12-26: the drop zone now opens for a file dragged from the Dock's Downloads stack, the first
fault the maintainer reported, and they confirmed the fix in the released app. `v1.0.41` went out
on 2026-12-28 with ⌘§ as a hot key for password fields, which nobody had tried by hand.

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

- **`main`** is at `548df66`, the merge that `v1.0.41` was released from. The repository is public,
  at `github.com/Luksanss/Essentials`.
- **Pull request 2 (`dev` → `main`) shows as closed, not merged, although `v1.0.37` came from it:**
  GitHub answered the merge with a 502, wrote the merge commit and never finished its own side, so
  the maintainer had it closed. The next release gets a new pull request.
- **`dev`** has the same code as `main` and is pushed to `origin/dev`. There are no other branches
  and no worktrees; the five the build's agents worked in were removed once their commits were on
  `dev`.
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

All on 2026-12-17, on `dev`, by the commands in `CLAUDE.md` § Branches, commits and handoffs:
- Debug and Release build with no warnings.
- `scripts/uschovna/run-tests.sh`: 25 scenarios against the local mock.
- `scripts/model/run-tests.sh`: 46 scenarios.
- `scripts/compress/run-tests.sh`: 25 scenarios on generated media (limits kept, no upscaling,
  portrait stays portrait, location stripped, originals byte-identical, nothing left after a
  cancel, a failure or a full disk).
- `scripts/windows/run-tests.sh`: 68 checks.
- `--render-gallery … --check-interactions`: every surface and icon state as a PNG, 61 checks;
  the pictures were compared with the design's HTML.
- `scripts/model/live-check.py`: 263 checks on a simulated copy with the real windows, including
  real key presses typed into both email fields.
- Real compression through the whole app (`--simulate --real-compress`, uploads simulated) on
  ffmpeg-made clips: a 1080p clip to Discord (9.40 MB, H.264, 40 s whole, audio kept), 4K60 HEVC
  through Email-then-send, Custom as HEVC 720p portrait without audio, three photos into a dated
  folder, a cancel and a Quit half way through (nothing left behind), a 10-minute clip refused for
  Discord, Finder's link, and the same file twice ("… (Discord) 2.mp4").
- The release scripts, as far as they go without the secrets: `scripts/build-release.sh 1.0.27 27`
  ad hoc and again with the Mac's Apple Development identity. Both passed every check in
  `docs/releasing.md` § Signing and made a disk image whose app verifies; all three targets
  carried `1.0.27 (27)`. `scripts/make-release-notes.sh` wrote the notes; the appcast's template
  was filled with a dummy signature outside the repository and passed `xmllint`;
  `scripts/make-appcast.sh` and `scripts/check-update-signature.swift` both stop without a key or
  with the empty `SUPublicEDKey`. The builds were unregistered and deleted afterwards.

On 2026-12-26, for the drag from the Dock: both builds, the four suites with the same counts, and
`live-check.py` with 288 checks. After the release: the run's every step passed, the appcast offers
1.0.37, and Sparkle updated the maintainer's 1.0.35 to it and started it again.

On 2026-12-28, for ⌘§ in password fields: both builds and the four suites, `scripts/windows` now
with 98 checks. They send the hot key's event by hand; no one has pressed the real key yet.
After the release: the run's every step passed, the appcast offers 1.0.41, and Sparkle updated the
maintainer's 1.0.37 to it. They say it works well. The log of their first minute shows ⌘§ and ⌘⇥
working as before, with the grant kept; every ⌘§ in it came through the tap, none as a hot key.

**Never run by an agent, on purpose:** a Debug or Release build without `--simulate` (it's the real
app, with the real Úschovna and the maintainer's address), and any real upload.

## Next action

1. **⌘§ with the cursor in a password field is still to be seen working,** in `v1.0.41`: a quick
   tap, and held with a letter. In 1.0.37 it did nothing in a Chrome incognito window with a
   sign-in page. That the password field is the cause is inferred from the log (Findings), not
   seen. If the switch works, the log has "⌘§ by hot key, past the tap"; if it's missing, the press
   never came as a hot key either.
2. **The maintainer goes on trying the app.** They use the released one. What only a person at the
   Mac can check; nothing has been reported back on any of it yet:
   - a real mouse drag onto the icon and each target, ⌥ during a drag, the zone on a second
     display and over a full-screen app;
   - one real upload, when the maintainer wants one (it sends from their address);
   - ⌘§ and the ⌘⇥ counts, after granting Accessibility to Essentials (a new bundle ID, so
     BetterTab's grant doesn't count); then BetterTab's `--self-test`;
   - both Quick Actions from Finder's real menu, and that switching a tool off hides its action;
   - macOS's folder prompt the first time a copy is saved in Desktop, Documents or Downloads;
   - real iPhone footage: HDR (Dolby Vision), slow motion, a long 4K clip;
   - that the sender address and links came over from quickUschovna;
   - Launch at Login, now that the app is in `/Applications`.
3. **One last release of each old app** that unregisters its login item when it finds Essentials,
   so "Quitting also stops them opening at login" becomes true. Today Quit Both opens System
   Settings › Login Items instead.
4. **The Compressor's own design** (`docs/design-brief-compress-v1.md`): editing, adding and
   reordering presets, and how a failure looks. Today the presets are the three shipped ones,
   read-only, and a failure borrows "Úschovna isn’t answering"'s bubble.
5. **The maintainer picks from the ideas of 2026-12-28,** `docs/ideas/2026-12-28-ideas.html` (in
   Czech; open it in a browser): 13 proposals with mock-ups and their catches, and what was left
   out and why. Nothing in it is decided. Its suggested first five: Discord at 20 MB, Instagram by
   width, Send as Link when a video won't fit, dragging the result out of the bubble, and a
   trackpad tick on each target.

## Decisions already settled

- **One app with one menu-bar icon, replacing quickUschovna and BetterTab** (the maintainer,
  2026-12-12): three standalone apps would mean three icons, updaters, Launch at Login switches
  and release pipelines.
- **The Compressor is a tool inside Essentials, not a separate app** (same day).
- **Design before code** (same day); the design was picked on 2026-12-16: direction **A · Shelf,
  with Custom…**, the tools named **quickUschovna**, **Compressor** and **BetterTab**.
- **Branch policy as quickUschovna's** (the maintainer, 2026-12-12): work on `dev`; agents push
  `dev` and open the `dev` → `main` pull request at a release; only the maintainer merges. On
  2026-12-26 they had the agent merge pull request 2 and start its release run, and on 2026-12-28
  merge pull request 3, each for that release only.
- **⌘§ is a hot key as well as a tap** (the maintainer, 2026-12-28), as a fallback for password
  fields only. The tap stays first because a hot key gives neither the ⌘ release nor repeats.
- **BetterTab's two overlays aren't redesigned;** its engine came over whole, its menu didn't.
- **Compress with Essentials hands over a link, Send with Úschovna hands over files**
  (2026-12-16). Opened files mean *send*, a real upload; if a compression came the same way with a
  hint beside it, a lost hint would upload. No link can send.
- **No ffmpeg.** AVFoundation's hardware encoders and ImageIO only: nothing to bundle, license or
  update, and it's fast (a 40 s 1080p clip in about 10 s).
- **The Compressor aims at 94 % of a size limit,** so the zone says "about 9.4 MB" where the
  design says 9.6: the encoders overshoot by a few per cent, and the margin saves a second encode.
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
- **Debug control listens only with `--simulate` or `--debug-control`.** It obeys any process on
  the Mac, so an everyday dev build must not hear a command meant for a simulated one.
- **Return in a text field leaves its text selected,** so the next typing replaces it: after
  "That doesn’t look like an email address", typing starts the address over.
- **macOS 27 deprecates AVFoundation's old reader and writer calls;** the Compressor uses the
  async ones. HEVC from the hardware encoder overshoots its bitrate more than H.264.
- **A low bitrate decides the picture size from thresholds tuned on camera footage,** so a screen
  recording under a tight limit can come out smaller than it needed to.

## Known gaps

- Nothing in § Next action 1 and 2 is confirmed, though the maintainer has used the app since
  2026-12-17.
- A drag from another app that keeps its files on a pasteboard of its own opens the zone only once
  it's on the icon: the catcher waits for the Dock's alone.
- In a password field, ⌘⇥ pressed while ⌘§'s switcher is open doesn't close it, because no tap sees
  the Tab: letting go of ⌘ then opens a window and switches app. ANSI keyboards have no hot key.
- No CI for the checks; they run locally.
- The first launch of a release needs Open Anyway: nothing is notarized.
- Presets can't be edited. Photo copies lose HDR gain maps, maker notes and XMP.
- BetterTab's "Can’t find the ⌘⇥ switcher" state is only logged; the design has no place for it.
- A small video comes out about its own size: the Compressor never makes a file bigger, but
  doesn't say when there was nothing to gain.
- **The preset limits are out of date.** Checked on 2026-12-28, nothing changed yet:
  - Discord's free limit has been 20 MB since August 2026 (its File Attachments FAQ; an older
    Account Caps page still says 10). By `VideoPlanner`, a 1080p clip then stays 1080p up to 112 s
    instead of 56.
  - Instagram keeps photos up to 1080 px **wide**, but the preset caps the longest side, so a
    3024 × 4032 photo comes out 810 × 1080.
  - iCloud Mail and Outlook.com take 20 MB for a whole message, and encoding adds about a third to
    an attachment, so Email's 23.5 MB file doesn't get through there.
