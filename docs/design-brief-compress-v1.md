# Design brief: Compress v1

Written on 2026-12-12 for Claude Design, in the same project as Essentials v1
(`docs/design-brief-essentials-v1.md`). Base: `Essentials v1.dc.html` once the maintainer has
picked a drop-zone direction there; leave v1 as it is. If this brief goes out first, it works from
the attached "quickUschovna v1" instead. The preset limits below are what the maintainer knows
today; check them when building, since services change them. Everything below the line is the
prompt.

---

Make **Compress v1** as a new file, starting from `Essentials v1.dc.html` and the drop-zone
direction the maintainer picked there (if there's no Essentials v1 yet, start from the attached
"quickUschovna v1" and its surfaces). Leave Essentials v1 as it is. Essentials v1 placed Compress
in the app; Compress v1 designs it in depth: how a drop picks its settings, what happens while it
runs, what comes out, and where presets are edited.

The UI copy is **English**.

## Why

A phone video or a screen recording is often too big for where it's going: Discord's upload limit,
an email attachment, or Instagram re-encoding it into mush. Today that means HandBrake or a website
converter: open it, pick settings, wait, find the file, drag it to Discord. The maintainer, in
their words: record a video, it doesn't fit on Instagram or Discord, so drag it onto the app
quickly and it's compressed by the parameters picked.

**The bar is Send's:** in the common case one drop and no dialog, and the result is already on the
clipboard, so ⌘V in Discord pastes it. Every screen, field and click has to earn its place against
that.

## What it does

These are requirements, not suggestions.

1. **Input:** videos macOS can play (MOV, MP4, M4V; H.264, HEVC, ProRes) and photos (HEIC, JPEG,
   PNG). Several files in one drop are one job: each file is compressed on its own and gets its
   own result, but the job shows as one row and one bubble. Anything else (a PDF, a folder) isn't
   offered Compress at all.
2. **Presets carry the parameters.** Video: a target file size ("under 10 MB") or a quality level;
   a resolution cap (1080p, 720p…); a frame-rate cap; the codec (H.264, plays everywhere, or HEVC,
   about half the size); keep or drop audio. Photos: the format (JPEG or HEIC), the longest side
   in pixels, the quality, and whether location and camera data are kept (removed by default).
   It ships with:
   - **Discord:** under 10 MB (the free upload limit), H.264, at most 1080p and 30 fps;
   - **Instagram:** 1080 px wide, H.264, 30 fps, high quality. Instagram re-encodes everything,
     so the goal is a clean source it won't damage further, not a tiny file;
   - **Email:** under 25 MB;
   - **Smaller:** HEVC at the same resolution, about half the size, for keeping;
   - **Photos for chat:** JPEG, 2048 px on the longest side, location removed.
   The maintainer can edit these and add their own (for example "Discord Nitro, under 500 MB").
3. **Picking the preset happens at the drop.** "By the parameters I pick" means the choice is the
   maintainer's, but it may cost at most one decision, and none when the default is right. Use the
   drop-zone direction chosen in Essentials v1; design what it doesn't cover: which presets show
   there and in what order, what the default is, how a less-used preset is reached, and whether
   the choice is remembered. **Design three directions** for this, behind a prototype toggle, and
   recommend one.
4. **Say what will come out before it starts,** when it's quick to know: "2.4 GB → about 9.8 MB ·
   720p". For a target size, the app works out the bitrate from the duration. If that bitrate would
   look bad at the source's resolution, it lowers the resolution and says so. If even that won't
   do (a 20-minute video in 10 MB), it says so **before** encoding, and offers **Send with
   Úschovna** instead: a link rather than a file.
5. **While it runs:** the menu-bar icon's progress (as in Essentials v1), and in the panel a row
   with a bar, the time left and cancel. It encodes on the Mac's hardware encoder, usually several
   times faster than real time, so most jobs take seconds; don't promise numbers in the UI. Jobs
   queue one after another, alongside Send's uploads.
6. **What comes out:** a new file next to the original, which is **never changed, moved or
   deleted**. Design its name (for example `clip (Discord).mp4`) and what happens on a second run
   with the same preset. The result goes on the clipboard as a file. A bubble says what happened:
   "Compressed · 480 MB → 9.6 MB · Copied", with Show in Finder and Send with Úschovna; the file in
   the bubble can be dragged straight into Discord or Mail. Several results: one bubble for the
   job ("6 photos · 38 MB → 4.1 MB"), and the clipboard holds all of them.
7. **Failures:** a file that can't be read or is copy-protected; a target that can't be reached;
   the disk is full; cancelled midway (the partial file is removed). Each says what happened in the
   bubble or on the job's row, and the original is untouched.
8. **Recent:** results stay in the panel's Recent, as Essentials v1 designed it: a click puts the
   file on the clipboard again, Show in Finder, and a result whose file was deleted drops out.
9. **Editing presets:** where it happens (in the panel, or a small window if the panel can't hold
   it; show why), adding, removing, reordering, and resetting to the shipped ones. Keep it small:
   the defaults should be right for most people, who never open it.
10. **The Finder Quick Action** as Essentials v1 decided it: the same flow as a drop.

## Scenarios

A scenario picker, as in a prototype: each one sets up the desktop mock and plays the flow. Real
drags from Finder can't happen in a prototype, so the mock Finder's files are draggable chips, and
the encoding speed is a prototype control.

1. **A 1:30 screen recording, 480 MB, onto Discord** → about 9.6 MB, copied, pasted into a mock
   Discord message box.
2. **A 3-minute 4K iPhone clip, 1.2 GB, onto Instagram.**
3. **A 20-minute video onto Discord:** it can't fit, so the offer to send it with Úschovna, taken.
4. **Eight HEIC photos onto Photos for chat:** JPEGs, location removed, one bubble.
5. **A mixed drop:** two videos and three photos.
6. **A PDF and a folder dragged:** no Compress targets, only Send.
7. **Editing presets:** change Discord to "under 50 MB" and add a custom one.
8. **Two compressions queued while Send uploads**, in the icon and the panel.
9. **Cancelled at 40 %.**
10. **The same file compressed twice** with the same preset.
11. **A very long file name** in the zone, the bubble and the panel.

## What to deliver

- `Compress v1.dc.html`: the prototype, with the scenario picker and the three directions for
  picking the preset behind a toggle, and which one you recommend and why.
- A short spec sheet: sizes, radii, spacing and colours for light and dark, the presets' exact
  values, the output naming rule, and every string, so it can be built one to one in SwiftUI.

## Don't add

- trimming, cropping, filters, a preview player or a timeline: Compress makes a file smaller, it
  doesn't edit it;
- other output formats (GIF, WebM, audio only) or converting between formats for its own sake;
- uploading anywhere except through Send, and anything online at all: Compress runs on the Mac;
- watched folders, batch renaming, or automatic compression of anything not dropped;
- a main window or a Dock icon;
- replacing or deleting the original, even as an option.
