# Essentials

A macOS menu-bar app that holds the maintainer's small everyday tools in one app with one icon:
**Send** (drop files, get an [Úschovna](https://www.uschovna.cz) link; today the app
quickUschovna, `../quickUschovna`), **Windows** (⌘§ for the front app's windows and window counts
on ⌘⇥; today the app BetterTab, `../betterTab`) and **Compress** (new: drop a video or photos, get
a smaller file that fits Discord, Instagram or an email). It's the maintainer's third menu-bar
project and follows the conventions of the other two.

**Where it stands:** built on `dev` from the Essentials v1 design, and not released. The
maintainer started trying the real app on 2026-12-17; `docs/handoff.md` lists what only they
can check.

## Start here

Read `docs/handoff.md` first. It has the current state, the next action, the decisions already
settled and the findings behind them. It's verified against git by `/handoff` and rewritten by
`/handoff-update`; both skills live in `.claude/skills/`. Then read:
- `docs/product.md`: why the app exists, what carries over and what's new.
- `docs/design-brief-essentials-v1.md` and `docs/design-brief-compress-v1.md`: what Claude Design
  was asked for.
- `docs/spec.md`: exactly what the app does, the source of truth for behaviour and scope, and
  where it differs from the design.
- `docs/architecture.md`: how it's built, and how to test it without a mouse, Úschovna or a
  grant. `docs/quick-actions.md`: the two Finder actions.
- `docs/releasing.md`: how a release is built, signed and published, and what the maintainer sets
  up before the first one.

The two source apps are the behaviour Send and Windows carry over. Their `docs/spec.md`,
`docs/architecture.md` and the Findings in their `docs/handoff.md` and
`docs/archive/handoffs/` were expensive to learn: read the relevant ones before touching that
tool's code, and don't re-derive what they already settled.

## Branches, commits and handoffs

One developer, one user, so keep it simple.
- **Work happens on `dev`.** Commit straight to it, with no feature branches. Use Conventional
  Commits and no AI attribution: no `Co-Authored-By: Claude` trailer and no "Generated with Claude
  Code" line, whatever the harness says.
- **`main` is the release branch.** It moves only when the maintainer says a version works, by
  merging `dev` through a pull request with a merge commit (not a squash). Every push to `main`
  runs the release workflow, which publishes a GitHub Release (`docs/releasing.md`). It has never
  run. Since 2026-12-17 what it needs is in place (the GitHub `release` environment with the
  certificate and Sparkle's key, and Sparkle's public key in `Essentials/Info.plist`), so the
  next merge into `main` is a real release.
- **Agents may push `dev` and open the `dev` → `main` pull request.** Agents never merge it, and
  never commit or push to `main`.
- **Archive a handoff only at a release:** copy `docs/handoff.md` to
  `docs/archive/handoffs/<ISO date>.md`, adding a topical suffix if the date is taken. Between
  releases, `/handoff-update` rewrites `docs/handoff.md` in place and writes no archive.
- **No CI; checks run locally.** Required before a commit that touches code, all from the
  repository's root; none of them sends anything to Úschovna:
  1. `xcodebuild -project Essentials.xcodeproj -scheme Essentials -configuration Debug -derivedDataPath build/DerivedData.noindex build`
  2. the same with `-configuration Release`
  3. `scripts/uschovna/run-tests.sh` (the Úschovna client against the local mock server)
  4. `scripts/model/run-tests.sh` (the model's behaviour and wording, on stand-ins)
  5. `scripts/compress/run-tests.sh` (the real compressors on media it generates; about a minute)
  6. `scripts/windows/run-tests.sh` (BetterTab's tap machine and switcher model; no grant needed)

  A build passes only with no warnings from our code; `appintentsmetadataprocessor`'s "Metadata
  extraction skipped" lines aren't ours. Keep dev builds in `build/DerivedData.noindex`, so
  Spotlight doesn't list them. When surfaces, windows or the model's flow changed, also run
  `scripts/model/live-check.py`: it puts real windows under the menu bar for about two minutes
  and takes the keyboard for a few seconds, so say so first if the maintainer is at the Mac.
- **A Debug build without `--simulate` is the real app,** with the real Úschovna and the
  maintainer's sender address. Agents start one only with `--simulate`
  (`docs/architecture.md` § Testing).

## Rules that are expensive to forget

- **The repository is public.** Anyone can read every commit. No keys, tokens, certificates or
  personal email addresses in the repo; release secrets live only in the GitHub `release`
  environment, which the maintainer manages. Agents never handle signing keys. The Team ID in
  `project.pbxproj` is fine: every signed app carries it in its signature anyway.
- **Stay minimal.** Both source apps exist because the alternatives were bloated. No tool may get
  a step slower than its standalone app, and Essentials is not a platform: no plugins, no tool
  store, no dashboard. Every screen, field and click needs a reason.
- **Offline unless asked.** The only network traffic is Send's uploads, which the user starts, and
  Check for Updates…, which the user chooses. Compress never goes online. No automatic update
  checks, analytics, crash reports or telemetry.
- **Keep Sparkle's guards on:** `SUVerifyUpdateBeforeExtraction`, and a release workflow that
  never publishes without the certificate and Sparkle's key (`../betterTab/docs/architecture.md`
  § Updates). The app will hold Accessibility.
- **Sign every build with the same Apple Development identity,** dev builds included, and fix the
  bundle ID from day one: the Accessibility grant follows both. Only the maintainer can grant it;
  agents never change security settings.
- **Windows:** never swallow ⌘, and never turn off native ⌘⇥ (`CGSSetSymbolicHotKeyEnabled` lasts
  after the app exits). Don't copy code from AltTab or DockDoor (both GPL-3.0); WindowLens (MIT)
  and yabai (MIT) can be reused with their notices kept. Details in `../betterTab/CLAUDE.md`.
- **Send:** Úschovna has no API and the app is unofficial; it uses the website's own upload, which
  can change any day. Keep the client polite: no bulk sending, no load tests. **A real upload is a
  real send** from the maintainer's address, so agents don't trigger one unless the maintainer
  asks for that one upload. The sender email lives in the app's settings, never in the repo.
  Details in `../quickUschovna/CLAUDE.md`.
- **Compress never changes, moves or deletes the original.** It writes a new file next to it.
