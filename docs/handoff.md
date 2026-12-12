# Handoff

Written 2026-12-12, when the repository was set up. There's no prior session to carry forward:
this records the working copy, what was settled when the project started, and the next action,
which is the design.

**The brief.** One macOS menu-bar app, Essentials, replaces quickUschovna (`../quickUschovna`,
v1.0.54) and BetterTab (`../betterTab`, v1.0.97), and adds a third tool, Compress: drop a video or
photos and get a smaller file that fits Discord, Instagram or an email. Why and what carries over:
`docs/product.md`. Design first, in Claude Design, from `docs/design-brief-essentials-v1.md` and
then `docs/design-brief-compress-v1.md`; implementation starts only once the maintainer is happy
with the design.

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

- **`main`** holds only GitHub's initial commit (`442b64f`: a two-line README and
  `.gitattributes`). The repository is public, at `github.com/Luksanss/Essentials`.
- **`dev`** was created from it on 2026-12-12 and holds the setup: `CLAUDE.md`, `README.md`,
  `.gitignore`, `docs/` (product, the two design briefs, this handoff) and the `/handoff` and
  `/handoff-update` skills. Push it if it isn't on `origin/dev` yet.
- **No code, no Xcode project, no checks yet.** Nothing runs locally.
- **The source apps** are untouched: quickUschovna's `dev` is at `09576dc` (release v1.0.54),
  BetterTab's `dev` at `c42bcbf` (release v1.0.97).

## Next action

1. **Essentials v1 in Claude Design.** Paste the prompt from `docs/design-brief-essentials-v1.md`
   (below its line) into a new design in Claude, and attach the two earlier designs, which were
   migrated into Claude as the artifacts "quickUschovna Prototype Review" and "Mac Window Switcher
   Prototype". The maintainer picks a drop-zone direction and iterates until happy. Standalone
   claude.ai/design closes on 2026-12-14; Claude Design is now part of Claude.
2. **Compress v1,** from `docs/design-brief-compress-v1.md`, on top of the chosen Essentials v1.
3. **Bring the final designs into the repo** under `design/prototype/` (as quickUschovna keeps
   `quickUschovna v1.dc.html`), mark both briefs with what was picked, and write `docs/spec.md`
   from them: what's built one to one, and where it differs and why.
4. **Then implementation:** settle the build questions in `docs/product.md` § Open questions for
   the build (how the code comes over, settings migration, the old repositories), create the
   Xcode project, write `docs/architecture.md`, and put the exact check commands into `CLAUDE.md`
   and `.claude/skills/handoff-update/SKILL.md`.

## Decisions already settled

- **One app with one menu-bar icon, replacing quickUschovna and BetterTab** (the maintainer,
  2026-12-12): three standalone apps would mean three icons, updaters, Launch at Login switches
  and release pipelines. Separate icons per tool are ruled out in the brief.
- **Compress is a tool inside Essentials, not a separate app** (same day). The maintainer asked
  for a design of the "separate app" for compressing video and photos; read as a separate design,
  since it's added to the super app so a video can be dragged onto it. If that reading is wrong,
  the Compress brief's surfaces still stand alone.
- **Design before code** (same day): the maintainer has the design made in Claude Design first, and
  implementation waits until they're happy with it, as with both source apps.
- **Branch policy as quickUschovna's** (the maintainer, 2026-12-12): work on `dev`; agents push
  `dev` and open the `dev` → `main` pull request at a release; only the maintainer merges.
- **Windows' two overlays aren't redesigned.** The ⌘§ switcher (BetterTab design v6, direction 3)
  and the ⌘⇥ window count (design v8, direction C) were built and liked; the brief only shows them
  for reference.

## Findings worth keeping

Nothing of Essentials' own yet. The source apps' findings carry over with their code: read them in
`../quickUschovna/docs/handoff.md`, `../betterTab/docs/handoff.md` and both
`docs/archive/handoffs/` before touching that tool. The ones that will bite first:
- **The Accessibility grant follows the bundle ID and the signing certificate.** Essentials has a
  new bundle ID, so it needs the grant once more even though BetterTab has it; sign every build,
  Debug included, with the maintainer's Apple Development certificate (Team `5KDU5HYH35`) or the
  grant is lost on each rebuild.
- **BetterTab and Essentials running together** would both take ⌘§; quickUschovna and Essentials
  would both open a drop zone. The first launch has to deal with it (Essentials brief § The first
  launch).

## Known gaps

- No Xcode project, so no required checks; `/handoff-update` reports them as not run until there
  is one.
- No CI or release workflow yet; both source apps have one to copy (`docs/releasing.md` there).
- The preset limits in the Compress brief (Discord under 10 MB, email under 25 MB) are from memory,
  not checked against the services today.
