# Essentials: releasing

Every push to `main` publishes a GitHub Release. If several pushes queue up while one is building,
only the newest of them runs. The workflow is `.github/workflows/release.yml`; it builds with
`scripts/build-release.sh`, writes the notes with `scripts/make-release-notes.sh`, and signs the
update and writes its feed with `scripts/make-appcast.sh`. It's quickUschovna's and BetterTab's
pipeline, with the stricter of the two wherever they differed. Written 2026-12-17.

It has run since 2026-12-17 (`v1.0.35`). If something from the checklist below goes missing, a push
to `main` publishes nothing: the run fails at the first missing piece and says which one.

## Before the first release

Only the maintainer can do these; agents never handle the certificate or Sparkle's key. The
workflow expects three secrets in the `release` environment: `SIGNING_CERT_P12`,
`SIGNING_CERT_PASSWORD` and `SPARKLE_ED_PRIVATE_KEY`. § The secrets and § Updates say why each
step is the way it is.

**All of it was done on 2026-12-17.** The `release` environment exists and only `main` can use it,
it holds the three secrets, and the public key is in `Essentials/Info.plist`. The steps stay here
for the day the certificate is renewed or a key is replaced. Only the secrets' names can be read
back:
`gh secret list --env release --repo Luksanss/Essentials`.

1. **Create the environment.** On GitHub, in Essentials' Settings → Environments → New
   environment, named `release`. Under Deployment branches and tags choose Selected branches and
   tags, and add `main`. Do this before anything reaches `main`: a run that names an environment
   that doesn't exist creates it, open to every branch.
2. **Export the certificate.** In Keychain Access → My Certificates, right-click
   **Apple Development: …** → Export. Save it as `cert.p12` (Personal Information Exchange),
   outside the repository, with a long random password. It's the one quickUschovna and BetterTab
   are signed with.
3. **Add the certificate:**
   `base64 -i cert.p12 | gh secret set SIGNING_CERT_P12 --env release --repo Luksanss/Essentials`.
   It goes in through the pipe, without the clipboard, and `--repo` makes sure it lands here,
   whichever folder the shell is in.
4. **Add its password:**
   `gh secret set SIGNING_CERT_PASSWORD --env release --repo Luksanss/Essentials`, and type the
   password when asked. Then `rm cert.p12`.
5. **Make Essentials' update key.** Sparkle's tools are in
   `build/DerivedData.noindex/SourcePackages/artifacts/sparkle/Sparkle/bin/` after a build.
   `generate_keys --account Essentials` creates the key in your login keychain and prints the
   public key. Without `--account` the tool prints BetterTab's key instead.
6. **Put the public key in the app:** `SUPublicEDKey` in `Essentials/Info.plist`. It isn't
   secret. Commit it on `dev`.
7. **Add the private key:** `generate_keys --account Essentials -x ~/sparkle-key.txt`, outside the
   repository, then
   `gh secret set SPARKLE_ED_PRIVATE_KEY --env release --repo Luksanss/Essentials < ~/sparkle-key.txt`.
   Keep a copy of the file's one line in a password manager, then `rm ~/sparkle-key.txt`.
8. **Release:** merge `dev` into `main` through a pull request, with a merge commit.

## How a release happens

1. You merge `dev` into `main` and push.
2. GitHub Actions builds the Release configuration on the `xcode-27` runner, signs the app and its
   two Quick Actions with your Apple Development certificate (§ Signing), packs `Essentials.app`
   into a disk image (§ The disk image), signs that for Sparkle and writes the appcast
   (§ Updates), and publishes both as `v<version>`. The release notes are the `feat`, `fix` and
   `perf` commits since the last release: their subjects, or, for a commit that brings several
   things, its `Release-note:` trailers (one line each, at the end of the message).
3. If the commit already has a version's tag, the run does nothing. To run it again by hand, use
   Actions → Release → Run workflow, on `main`. It refuses any other branch.
4. If the merge is on `main` and no run starts, start it by hand the same way. On 2026-12-26 GitHub
   answered the merge with a 502, wrote the merge commit and started nothing. A run that turns up
   late publishes nothing twice, because of 3.

Releases aren't notarized: that takes a Developer ID certificate, and the releases are signed with
an Apple Development one. So on first launch users click Open Anyway in System Settings → Privacy
& Security. After that, Check for Updates… in the panel installs new releases.

Nothing is published when any of these is true:
- it isn't on `main`, or the runner doesn't have Xcode 27;
- `SIGNING_CERT_P12` is missing or holds no Apple Development identity, or
  `SPARKLE_ED_PRIVATE_KEY` is missing;
- the build has a warning in our code;
- one of the checks in § Signing fails;
- the update's signature doesn't match the `SUPublicEDKey` in the app it just built, which
  includes an empty one.

## Versions

A version is `MARKETING_VERSION` and a number that starts at 0 and goes up with each release:
with `MARKETING_VERSION = 1.5`, the first release is `1.5.0`, the next one `1.5.1`.
`scripts/next-version.sh 1.5` prints which one is next, from the tags on GitHub. For a new minor,
bump `MARKETING_VERSION` in all three targets' Build Settings; the workflow reads it from the
Essentials target. The build number (`CFBundleVersion`) is the number of commits on `main`: it's
what Sparkle compares, so it must never go down. The build sets both numbers in all three targets,
so the Quick Actions always carry the app's version.

Until 1.5 the last part was the commit count too, which is why `1.0.41` comes before `1.5.0`.

To build a release disk image locally: `scripts/build-release.sh 1.5.0 87`. It lands in
`build/release/`. That's ad hoc; pass an identity (`security find-identity -v -p codesigning`
lists them) as a third argument to sign it. `scripts/make-release-notes.sh` then writes the notes
the release would get to `build/release/notes.md`, and `scripts/make-appcast.sh 1.5.0 87` signs
the image with the Sparkle key in your keychain and writes `build/release/appcast.xml`.

The app in `build/release-DerivedData.noindex` is the real app, and macOS puts its Quick Actions
in Finder's menu like any other build's (`docs/handoff.md` § Findings). When you're done with it,
`lsregister -u` the app and delete that folder.

## The disk image

`Essentials-<version>.dmg` opens to one window: the app, a link to Applications, and a background
that says what to do. The background is drawn by `design/dmg/make-background.swift`
(`design/dmg/README.md`); the layout is `scripts/dmg-settings.py`.

- **[dmgbuild](https://github.com/dmgbuild/dmgbuild)** (MIT) writes the window's `.DS_Store`
  directly, without Finder, so it runs on CI. The script installs it into `build/dmgbuild` from
  `scripts/dmgbuild-requirements.txt`, pinned by hash, and needs Python 3.10 or later; macOS's
  own `/usr/bin/python3` is 3.9, so the workflow sets up Python first.
- **Finder's window bounds include its 32 pt title bar,** and the background is pinned below it.
  So the window is the picture's full 640 × 400 pt and its last 32 pt never show (measured for
  BetterTab's disk image).
- **Don't hide the `.app` extension in the image** (dmgbuild's `hide_extensions`). It sets a
  Finder flag on the bundle, and `codesign --verify --strict` then rejects the app. Finder hides
  it anyway.
- **macOS 27 says `hdiutil`'s `create`, `attach` and `convert` are deprecated** in favour of
  `diskutil image`. Those warnings come from dmgbuild and don't fail the build.
- **The image isn't signed or notarized,** like the app, so the first launch still needs Open
  Anyway. The image only changes how installing looks.

## Signing

The app embeds the two Finder Quick Actions, `Contents/PlugIns/SendAction.appex` and
`CompressAction.appex`, and Sparkle, `Contents/Frameworks/Sparkle.framework`. The extensions are
sandboxed (App Sandbox, read-only access to the files the user picks), the app isn't. Both come
from the targets' build settings (`ENABLE_APP_SANDBOX`, `ENABLE_USER_SELECTED_FILES`); there are no
entitlements files. `scripts/build-release.sh`:
1. builds with Xcode, which signs every part with the identity (or ad hoc without one) and gives
   each the entitlements it derives from its target;
2. reads the entitlements of the app and of each extension back and drops
   `com.apple.security.get-task-allow`. Xcode adds it to every build it signs with a development
   identity or ad hoc, Release included, and it would let any process running as the user attach
   a debugger to Essentials (`task_for_pid`) and act with its Accessibility grant. Not
   `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO`: that would drop the other derived entitlements too,
   the extensions' sandbox among them;
3. signs those three again, inside out: the extensions, then the app, each with its own
   entitlements and the hardened runtime. Never `--deep`: it would sign the extensions with the
   app's entitlements and take their sandbox away, and Finder doesn't load an extension without
   one. Sparkle stays as Xcode left it: the framework signed with the identity, which the app's
   hardened runtime needs, since it loads only libraries signed by its own team, and Sparkle's
   helpers inside it (`Autoupdate`, `Updater.app` and the two XPC services) with Sparkle's own
   signatures. None of that has get-task-allow;
4. checks the result with `codesign --verify --strict --deep` and prints each piece of code's
   identifier, team, flags and entitlements. It doesn't print the certificate's name, which holds
   an email address, because the workflow's logs are public.

It stops if:
- anything other than the two extensions and Sparkle's framework is nested in the app, since
  that would keep the signature Xcode gave it;
- an extension isn't sandboxed;
- with an identity, signing again changed the designated requirement of the app or of an
  extension. The Accessibility grant follows the app's (`../betterTab/docs/architecture.md`
  § Updates) and each extension's sandbox container follows its own;
- the app, an extension or the framework lacks the hardened runtime, or they aren't all signed by
  one team;
- any Mach-O in the app still has get-task-allow.

Without an identity, the build is ad hoc. That's fine for checking the disk image, but an ad hoc
build's designated requirement is its cdhash, so every release would look like a different app to
macOS: each update would lose the Accessibility grant, and the Quick Actions might not show up at
all. The workflow therefore refuses to release without the certificate.

To check an installed copy: `codesign -d --entitlements :- /Applications/Essentials.app` prints
nothing, and the same on either `.appex` prints the sandbox and the read-only file access only.

## The secrets

The certificate is quickUschovna's and BetterTab's: your Apple Development identity (Personal Team
`5KDU5HYH35`), not a per-app key, so it's reused rather than made anew. Dev builds are signed with
it too, so a release keeps the grant a dev build was given, and the other way round. Environment
secrets don't cross repositories, though, so this repository needs its own `release` environment
with its own copy.

The exported certificate carries its private key, and whoever holds that key can sign an app that
Macs accept as yours, Accessibility grant included, and as quickUschovna and BetterTab too. So
it's kept where only the release job can read it, and so is Sparkle's key (§ Updates):
- **The secrets live in the `release` environment,** which only `main` can use. Repository
  secrets would be readable by a workflow pushed to any branch. The job names the environment.
- **Actions are pinned by commit,** not by tag, because the key sits unlocked in the job's
  keychain while later steps run. dmgbuild is pinned by hash for the same reason. The pins are
  the other two apps'.
- **The GitHub account has two-factor sign-in,** since anyone who can push can change the workflow.
- **Nothing secret is written to the repository or a log.** The certificate goes into a keychain
  that exists only for the job and is deleted when it ends, whatever happened; Sparkle's key goes
  to `sign_update` through a pipe.

Each signed run's summary says it was signed. When the certificate expires (the current one on
2027-09-29) and you renew it, repeat steps 2–4 of § Before the first release here and in the
other two apps.

## Updates

Check for Updates… in the panel installs the latest release through Sparkle (`docs/spec.md`
§ Updates, `docs/architecture.md` § Updates). For that, every release carries:
- **The disk image, signed with Sparkle's EdDSA key.** The app holds the public half
  (`SUPublicEDKey` in `Essentials/Info.plist`) and won't unpack an update without a matching
  signature (`SUVerifyUpdateBeforeExtraction`). `scripts/make-appcast.sh` signs it with Sparkle's
  `sign_update`, then checks the signature against the public key in the app it just built
  (`scripts/check-update-signature.swift`), so a secret that doesn't match the app fails the
  release instead of every update.
- **`appcast.xml`,** the feed the app reads from the latest release: one item with the version,
  its notes in Markdown, the disk image's URL, length and signature, and macOS 27 as the minimum.
  `gh release create` uploads it with the disk image before the release goes live.

The key is Essentials' own: it's kept in your login keychain under the account `Essentials`,
where quickUschovna's sits under `quickUschovna` and BetterTab's under Sparkle's default one.
Sparkle allows one key for every app; a key per app means a leak or a loss affects one app only.
A lost key can't be replaced: the apps in use only accept updates signed with it, so everyone
would have to reinstall by hand once. That's why step 7 keeps a copy in a password manager.

The workflow refuses to release without `SPARKLE_ED_PRIVATE_KEY`. Locally, `make-appcast.sh`
reads the key from your keychain under the `Essentials` account.
