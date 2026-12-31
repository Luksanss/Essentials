# Essentials: spec

What the app does. The design is Claude Design's "Essentials v1" (`design/prototype/Essentials-v1.dc.html`
with its spec sheet `design/prototype/Essentials-v1-spec.dc.html`, the maintainer's pick on
2026-12-16: direction **A · Shelf, with Custom…**), built one to one; where the app differs, this
file says so and why. The brief it answered is `docs/design-brief-essentials-v1.md`. The second
brief, `docs/design-brief-compress-v1.md` (editing presets, a failure's look), hasn't been
designed, so those parts are the smallest thing that works.

**Built** on 2026-12-16 and 17. **1.5** (2026-12-28) added what the maintainer picked from
`docs/ideas/2026-12-28-ideas.html`; none of that is in the design, and it's marked *Since 1.5*.
**1.5.1** adds converting to another format (§ Converting), marked the same way.
What was checked and what only the maintainer can check is in `docs/handoff.md`.

Three tools behind one menu-bar icon, named after the apps they replace: **quickUschovna** (send
files through [Úschovna](https://www.uschovna.cz)), **Compressor** (make a video or photos
smaller) and **BetterTab** (⌘§ for the front app's windows, window counts on ⌘⇥). The bar: no
tool is a step slower than its standalone app.

## Ways in

- **The drop zone.** A file drag that comes within 80 pt of the zone's place under the icon (or
  onto the icon) opens it, as in quickUschovna; it fades in over 120 ms and stays until the drag
  ends. Only file drags, and only when some tool can take them. A file pulled out of the Dock's
  Downloads stack opens it the same way.
- **The icon** takes drops too: the drop goes to the first target, sending, or the first preset
  when quickUschovna is off; with ⌥ it adds.
- **Finder:** two Quick Actions (§ Finder).
- **⌘§ and ⌘⇥** are BetterTab's, unchanged (§ BetterTab).

## What the zone offers

| What's dragged | The zone |
|---|---|
| Only videos and images | The send area (64 pt), a tile per preset (its body compresses, its "then send" strip compresses and then sends), and Custom…: 300 × 200. The first three presets are the big tiles; more of them share Custom…'s row (§ Presets of your own). Under them, 36 pt more, the formats the files can have (§ Converting). |
| A folder, a PDF, anything else, or a mix with one | Sending only: quickUschovna's zone, 300 × 88. |
| Anything, with ⌥ held | Adding only: "Drop here to add". The tiles and Custom… come back when ⌥ is let go. |
| Over 30 GB | The send area's line turns orange ("45 GB, over the 30 GB limit") and a drop on it is refused with the too-big bubble. The tiles and Custom… still take it. |
| quickUschovna off, or paused | A header line, a tile per preset without its strip, and Custom…: 300 × 155, and 36 pt more with formats. A folder or a PDF opens no zone. |
| Compressor off | quickUschovna's zone, for everything. |
| Only BetterTab on | No zone, and the icon takes no drops. |

The send area always says what the drop would make: "Drop here to send" with what's dragged and its
size; over a target, in the accent colour, "Release to send", "Release to compress for Discord"
with the result's name and about how big it will be, "Release to compress, then send" ("Email size
· about 14.1 MB · one link"), "Release to choose settings", "Release to convert to JPG"
("IMG_2041.jpg · full size"), or with ⌥ "Release to add". The target under the pointer gets an
accent border and a 14 % accent tint. A drop in a gap between targets goes to the nearest one.

- *Since 1.5:* the trackpad gives a tick when the drag gets onto another target, so a drop can be
  aimed without looking. None when it leaves the last one, and none for staying on the same one.
  macOS plays it only on a trackpad that can, and only while a finger rests on it.
- *Since 1.5:* a preset whose size limit the video can't meet says "Won’t fit" in orange under its
  name. Over it, the send area says "Won’t fit in 20 MB" and "26.3 MB at best · send a link
  instead" (or "1 of 2 won’t fit in 20 MB"). It's known only when Spotlight has the video's
  length, and never said of an MP4 that's under the limit, which may already fit; a drop there is still taken, and answered with the bubble in § Compressor.

- **Estimates before the drop are guesses from what can be known without opening the file:** its
  size, and what Spotlight already has for it (duration, dimensions). Until a file is dropped it
  isn't the app's to read; opening one in Desktop, Documents or Downloads would raise macOS's
  permission prompt in the middle of the drag (quickUschovna's rule for folders, for the same
  reason). A size limit needs no more than that: "about 18.8 MB".
  - *Differs from the design,* which aims at 96 % of a limit: the Compressor aims at 94 %, because
    the hardware encoders overshoot their target by a few per cent and a second encode costs more
    than the difference.
- A drag that includes a folder shows its label without a size, as in quickUschovna; a file's size
  shows a moment into the drag, once it's been read from the file's metadata.

## quickUschovna (sending)

As quickUschovna v1.0.54 (`../quickUschovna/docs/spec.md`), unchanged: one drop is one package
with one link, however many items; folders are zipped first, stored, under their name; two items of
the same name go up as "report.pdf" and "report 2.pdf"; a second drop queues behind the first;
over 30 GB is refused before anything uploads; the link goes on the clipboard as soon as Úschovna
hands it back; a lost network pauses the upload and it resumes where it stopped; if Úschovna
fails, the package stays with Try Again. The first send asks for the sender's email in the bubble.
A drop with ⌥ held collects instead of sending ("Ready to send", with Send and Clear), so files
from several folders go out as one link; a drop without ⌥, or Send, takes the collection along.

- *Differs from the prototype:* a compress-then-send job is quickUschovna's work from the moment
  it's dropped, so quickUschovna's switch dims while it compresses (the prototype let the tool be
  switched off then, leaving an upload for a tool that's off), and when it's compressed it joins
  the end of the upload queue instead of pushing in front of an upload that's waiting.
- A row reads "· 25 sec left" once a speed has been measured, as in quickUschovna; an empty file
  is "0 bytes".

## Compressor

- **Takes** videos macOS can read and images; anything else isn't offered it.
- **Presets** carry the settings. Three ship: **Discord** (up to 20 MB a file; H.264, 1080p and
  30 fps at most), **Instagram** (1080p, H.264, 30 fps, high quality: a clean source for
  Instagram's own re-encoding, not a tiny file; photos up to 1080 px wide) and **Email** (up to
  15 MB a file; photos 2048 px). Photos come out as JPEG without their location. More can be kept
  from Custom… (§ Presets of your own).
  - The limits are the services' as checked on 2026-12-28; check them now and then. Discord takes
    20 MB from free accounts since August 2026. iCloud Mail and Outlook.com take a whole message
    of 20 MB, in which an attachment has grown by a third, so 15 MB is what fits. Instagram keeps
    photos up to 1080 px **wide**, so it's the width that's capped, not the longest side: an
    upright 3024 × 4032 comes out 1080 × 1440.
- **A size limit wins over resolution and quality:** the bitrate is worked out from the video's
  length to fit, the resolution drops when the bitrate would be too thin for it, and a result that
  still comes out over the limit is encoded again lower. A video that can't fit even at the floor
  fails, and says so.
- **A video that already fits is left alone** (*since 1.5*). Encoding it again could only make it
  look worse, so the original itself goes on the clipboard (or up, with "then send") and nothing
  new is made. It has to be under the preset's size limit and already what the preset would make:
  an MP4 that plays everywhere (8-bit H.264, stored upright, at most one AAC track and no other),
  1080p and 30 fps at most, and with no trace of where it was shot. In doubt it's compressed. Only
  for presets with a size limit, H.264, the sound kept and at least the middle quality, so Discord
  and Email but never Instagram; not for photos, and never for Custom…, where the settings were
  asked for.
- **Never upscales, never raises the frame rate, never touches the original.** The original isn't
  changed, moved or deleted.
- **One file** lands next to its original as "{name} ({preset}).mp4" (or .jpg, .heic, .png); if
  that name is taken, " 2", " 3" is added before the extension.
- **Several files** go into one new folder beside the last of the originals, named
  `dd.mm.yyyy:hh.mm` from the time of the drop, 24-hour and zero-padded ("04.10.2026:09.41"); " 2",
  " 3" is added if the name is taken.
  - *Differs from the design in Finder only:* Finder shows a colon in any file name as a slash, so
    there the folder reads "04.10.2026/09.41". The app, the Terminal and every path show the
    colon. Finder can't show a colon at all, so the design's name can't be had there.
- **The clipboard gets the files** (not the folder), so ⌘V pastes them straight into Discord or a
  mail. The bubble says "File copied" (or "Files copied"), what was made and its size, and
  "−99 % · from 2.4 GB"; a click shows it in Finder. *Since 1.5* it has the result's picture where
  the check was, and the files can be dragged straight out of it, anywhere a file can go; the drag
  only ever copies. Where the files are, "next to the original" or "in “04.10.2026:09.41”", is in
  its tooltip.
  - When every file already fits: "Already fits" (or "They already fit") and "Copied the
    original". When some do: "−95 % · 1 already fit".
- **Compress, then send** (a tile's strip, or Custom…'s switch) compresses the same way, then
  uploads the results as one package: one link, and "Link copied".
- **Runs on this Mac only.** AVFoundation's hardware encoders and ImageIO; nothing is uploaded
  unless "then send" was chosen. HDR video is tone-mapped to SDR for H.264.
- **Saving next to the original needs the folder.** The first result in Desktop, Documents or
  Downloads makes macOS ask once whether Essentials may use that folder. Declined, the compression
  fails and says so.
- **A failure** shows a bubble for 5 s and leaves nothing behind: "Couldn’t compress {name}" with
  one line saying why (it can't be read; no room on the disk; not allowed to save there). If the
  panel is open, where there are no bubbles, the row goes and the bubble comes out when the panel
  closes.
  - *Not in the design,* which has no failure for the Compressor: it borrows "Úschovna isn’t
    answering"'s bubble without the button. There's nothing to try again: the same file gives the
    same answer.
- **Won't fit:** "{name} won’t fit in 20 MB" and "Even at the lowest quality it’s about 31 MB."
  *Since 1.5* with two buttons, **Send as Link** and **Not Now**, and it waits for one of them (a
  click elsewhere counts as Not Now). Send as Link uploads what was dropped, the originals, as one
  package; when that was more than the one that won't fit, the button says so ("Send All 3 as
  Link"), since nothing was made of the others either. A collection that's waiting isn't taken
  along. Nothing uploads without that click. With quickUschovna off or paused, or originals over
  30 GB, there are no buttons and it goes after 5 s like any other failure.
- **Cancelling, or quitting,** in the middle leaves nothing behind either: the copy is written in
  a temporary place and only moved next to the original when it's whole. Quit waits up to 3 s for
  that clearing up.
- **How much fits:** roughly 10 minutes of video in Discord's 20 MB and 7 in Email's 15 MB, a
  little less with stereo sound; a longer one fails before it's encoded, with the "won’t fit"
  bubble.

### Converting

*Since 1.5.1; not in the design.* For a file whose format is the problem, not its size: a HEIC that
a website or a Windows PC won't take, a .mov, a WebP.

- **A row of formats at the bottom of the zone,** under Custom…, so everything above stays where it
  was. Photos: **to JPG**, **to PNG**, **to HEIC**. Videos: **to MP4**. Photos and videos together:
  one tile, **to JPG and MP4**, and each becomes its own.
- **Only what would change something is offered.** A format every dragged photo already has, by its
  extension, is left out, so a HEIC gets JPG and PNG; an MP4 gets no row at all and the zone is as
  tall as before. The names are all that's known before the drop.
- **Full size and high quality.** No limit, no smaller picture, except that a video over 4096 ×
  2304 that has to be encoded comes out at that size, the most H.264 takes here. PNG loses nothing
  and is several times bigger. What's transparent becomes white in a JPG. An animated image gives
  its first frame.
- **A video made of H.264 and AAC is only put into an MP4,** not encoded: it takes a moment and
  loses nothing. A screen recording often is one. Anything else (HEVC, HDR, ProRes, other sound) is
  encoded as H.264 at its own size and frame rate, so it plays everywhere, and an HEVC original
  can come out bigger.
- **Results** are where a preset's are, named by the format alone: "IMG_2041.jpg" next to
  "IMG_2041.heic", " 2" if that's taken, several in a new folder. The original stays. Where it was
  taken is left out, as from every copy.
- **A file that already has the format** is left alone and goes on the clipboard with the rest. The
  file itself is looked at for that, not only its name: a HEIC called .jpg is converted, and so is
  a JPG that says where it was taken. That's known only after the drop, so over a format that some
  of the files have by name the send area says just "6 files · full size".
- **The words.** Activity: "Converting to JPG · 25 sec left", "Waiting · to JPG". The bubble's line
  isn't about size: "Converted from HEIC", "Converted to JPG" when they came from several formats,
  "18 converted · 12 unchanged" when some already had the format. Recent: "5.2 MB · Converted ·
  today". A failure: "Couldn’t convert {name}".
- **No "then send" on these tiles:** the link would be a second drop on the send area, and a strip
  would make small tiles too small to hit. Other formats (WebP, AVIF, TIFF, GIF) can be converted
  from but not to; macOS can't write WebP.

### Custom compression

A drop on Custom… closes the zone and opens the settings in its place, hanging from the icon.
Nothing compresses until Compress (or Return); Cancel, Esc, a click elsewhere or a click on the
icon closes it and nothing is made. Only the sections for what was dropped show.

| Setting | Options, the default first |
|---|---|
| Size limit | No limit · Up to 10, 25, 50, 100 or 500 MB, per file |
| Resolution | 1080p · Original · 2160p (4K) · 720p · 480p |
| Quality | Five steps from Smaller to Better; the middle |
| Codec | H.264 · HEVC |
| Frame rate | Original · 60 · 30 · 24 fps |
| Audio | Keep · Mono · Remove |
| Longest side (photos) | 2048 px · Original · 4096 · 1080 · 720 px |
| Format (photos) | JPEG · HEIC · PNG; Quality is ignored for PNG |
| Keep location (photos) | Off |

The estimate ("About 431.5 MB · from 2.4 GB", "−82 %", a bar) follows the settings; after the drop
the files can be read, so it's worked out from their real length and size. "Then send with
quickUschovna" shows only while quickUschovna is on and turns Compress into Compress & Send. The
last settings come back next time; they aren't a preset until they're kept as one. Results are
named "{name} (Custom).mp4".

### Presets of your own

*Since 1.5; not in the design.*

- **Keep as Preset,** at the top of Custom compression, keeps the settings that are set under a
  name. The name is typed where Cancel and Compress were; Return or Keep keeps it, Esc goes back.
  Then it says "✓ Kept" and Custom compression stays open, for the files that were dropped on it.
  Names have up to 14 characters, none of them / : \ ( or ), because they go in the results' names,
  and can't be another preset's or "Custom".
- **At most six presets,** the three that ship among them: more wouldn't fit in the zone without
  making a drop slower to aim. With six, Keep as Preset is dimmed and its tooltip says why.
- **Where they are in the zone.** The first three presets are the big tiles. A fourth shares
  Custom…'s row at the bottom, so the zone stays as tall as it was. With five, the fourth and the
  fifth share a row and Custom… has its own under them; with six, Custom… shares that one too:
  36 pt more. A small tile is one line, with the "then send" arrow at its end; it says its name
  and leaves out what doesn't fit.
- **The panel's list** (Compressor › "4 presets ›") puts them in order with arrows, which show on
  the row under the pointer, and deletes the ones the user kept, after asking in the row. The
  three that ship can be moved but not deleted or changed, so a new version can follow a service's
  new limit. Finder's Compress with Essentials and a drop on the icon use the first one, whichever
  it is.
- Editing a preset isn't there: keep the new settings and delete the old ones. A deleted preset's
  results stay in Recent, under its name.

## The icon

A cube seen from above, its top inset like a keycap; a template image at 18 pt. Its states, in
this order of priority: **drop target** (the cube opened on an accent capsule, while a drag is
over the icon or any target), **done** (a filled check, 2.5 s), **needs a look** (a "!" badge,
until the bubble is seen or the panel opens), **working**, **idle**.

- **Working** is quickUschovna's ring: dashed while a folder is zipped or a video is read, filling
  clockwise as the job goes, dimmed with pause bars while reconnecting or failed. Its centre says
  whose job it is: ↑ for an upload, arrows meeting a bar for a compression.
- **Two jobs at once:** one ring, for the running job with the most time left. The panel lists
  both. Real speeds wobble, so the ring stays with its job until the other clearly has more left.
- **Compress, then send** is one ring from empty to full across both steps, split by estimated
  time when the job starts, so it never runs backwards; the centre switches at the hand-over.
- **BetterTab without Accessibility** has no state of its own: the needs-a-look badge shows once
  per launch, cleared when the panel opens, and the BetterTab row keeps saying it.

## The bubble

Hangs from the icon, 300 pt wide; one at a time, a new one replaces the old. While the zone, the
panel or Custom compression is open, there's no bubble.

| Bubble | Lines | Stays · click |
|---|---|---|
| Link copied | name · size · "Expires Oct 18" | 3 s, held while hovered and 1.5 s after · opens the link |
| File copied / Files copied / Already fits | the result's picture · name or "6 files" · size · "−99 % · from 2.4 GB" or "Copied the original" | the same, and for as long as it's being dragged out · shows it in Finder |
| Email | "Your email (the sender)", a field, "Press Return to send report.mov." | until Return or Esc |
| Too big | "45 GB is too big" · "Free packages are limited to 30 GB." | 5 s |
| Not answering | "Úschovna isn’t answering" · "report.mov is waiting to be sent." · Try Again | until dealt with |
| Couldn't compress | a title and one line (§ Compressor) | 5 s |
| Won't fit | a title and one line · Send as Link, Not Now | until answered; without the buttons 5 s |
| Ready to send | what's collected · size · "Hold ⌥ as you drop to add more." · Send, Clear | while something is collected and no other bubble is out |
| Still running | first launch (§ First launch) | until answered |

A click in another app closes every bubble except the two "copied" ones, which go by themselves,
"Ready to send" and "Still running".

- "Ready to send" and "Still running" wait their turn: each shows whenever no other bubble is
  out, and comes back after one. *Differs from the prototype,* where the next drop replaced the
  first launch's question unanswered; the spec sheet says "until answered".
- The email bubble has the keyboard, so a job finishing in the background doesn't replace it
  mid-word; that job still gets its check on the icon and its row in Recent. A new drop does
  replace it. Return on an address that isn't one says so in red and keeps the field.

## The panel

A click on the icon opens it; another click, a click elsewhere or Esc closes it. In this order,
each section only when it has something:

- **Ready to send:** the collection, with × to clear it, its size and Send.
- **Activity:** every job, the running ones first. A tool mark, the name, a bar, a status and a
  cancel button: "Zipping “Raw footage”…", "Connecting to Úschovna…", "1.1 GB of 2.4 GB · 3 min
  left", "Reconnecting… 1.4 GB of 2.4 GB sent", "Úschovna isn’t answering" with Try Again, "Reading
  “report.mov”…", "Compressing for Discord · 25 sec left", "Compressing, then sending · 1 min
  left", "Converting to JPG · 25 sec left"; waiting jobs have no bar: "Waiting · 1.2 GB", "Waiting
  · Discord, then send".
- **Recent:** one list, newest first, about five rows and then it scrolls. quickUschovna's links
  for the 14 days Úschovna keeps them ("212 MB · 13 days left", "expires tomorrow" in orange), and
  Compressor's results for 14 days while the file is still where it was made ("18.8 MB · Discord ·
  today"); several compressed files are one row, named by their folder ("6 files · 2.2 MB ·
  Instagram · yesterday"). A click copies the link again, or puts the files back on the clipboard
  ("✓ Link copied", "✓ File copied"); the button at the end opens the link in the browser, or
  shows the files in Finder. Empty: "Links and files you make stay here for 14 days." A result
  whose file has been moved or deleted is hidden, not forgotten: it's back if the file is.
  An original that already fitted is listed like a result. *Since 1.5:*
  - a link's row has a second button, which goes one level down to its **QR code**, drawn on the
    Mac: point a phone's camera at it to open the link there;
  - **Space** opens Quick Look for the files of the row under the pointer; Space or Esc closes it,
    and so does closing the panel. Links have nothing to look at;
  - a row of files can be **dragged out,** like the bubble.
- **Tools:** the three, each with its tile, a status and a switch.
  - quickUschovna: under it "Sender" and the address; a click edits it in place.
  - Compressor: "3 presets ›" goes one level down to the list of presets (§ Presets of your own).
  - BetterTab: "⌘§ is on", or "Needs Accessibility" with "⌘§ and the ⌘⇥ counts are off until it’s
    allowed." and Open Settings.
  - A tool whose old app is still running reads "Paused", with Quit It.
- **Launch at Login**, **Check for Updates…**, **Quit Essentials** (with anything running or
  waiting it asks first, in place: "Quit while working?"; Quit then cancels every job).

**Switching a tool off:** its targets leave the zone, its rows leave Activity and Recent (they come
back when it's on), its Quick Action leaves Finder, and BetterTab stops needing Accessibility. A
tool that's working can't be switched off: the switch dims until its jobs finish or are cancelled.
A drop counts as its tool's work from the moment it lands, while its files are still being
measured.

While the panel is open, a finished job is confirmed in its Recent row instead of a bubble, and a
failed upload shows on its row.

## BetterTab

As BetterTab v1.0.97 (`../betterTab/docs/spec.md`), but for the points below: ⌘§ (the key above
Tab) switches between the front app's windows, drawn as tiles with each window's outline and a
home-row letter; a quick tap flips to the previous window; the native ⌘⇥ switcher shows each app's
window count from two up. It needs Accessibility, and only that.

- *Differs from BetterTab:* its menu is gone, and with it the line "Can’t find the ⌘⇥ switcher".
  The design has no place for that state; it's still logged.
- *Differs from BetterTab:* ⌘§ is meant to work in a password field too, where macOS keeps key
  presses from every app but the one being typed in. There, holding § down doesn't walk on (each
  press moves one window), ⌘-shortcuts the switcher doesn't use still reach the app, and ⌘⇥ during
  ⌘§ doesn't close its switcher. On an ANSI keyboard ⌘\` in a password field stays macOS's own.

## Finder

Two Quick Actions, under right-click › Quick Actions:
- **Send with Úschovna:** any files and folders, one package, one link, as in quickUschovna.
- **Compress with Essentials:** shows only when every selected item is a video or an image. It
  uses the first preset in the panel's list; the result lands next to the original and on the clipboard, with the same
  bubble as a drop. Custom… and compress-then-send are drops only.

Each is hidden while its tool is off.

## First launch

1. **The old apps.** If quickUschovna or BetterTab is running, a bubble hangs from the icon, once,
   until answered. **Quit Both** (or Quit It) quits them and opens System Settings › General ›
   Login Items, where they can be removed: macOS doesn't let one app remove another's login item.
   **Not Now** leaves them: the matching tool reads "Paused" in the panel, with Quit It, and leaves
   those drops and ⌘§ to the old app until it quits. If the question was never answered and an old
   app turns up later (at login Essentials may start first), it's asked then.
   - *Differs from the design,* whose note says "Quitting also stops them opening at login." That
     needs one last release of each old app that unregisters itself when it finds Essentials; until
     those exist, the Login Items pane is the honest way.
2. **Accessibility.** Then, only while BetterTab is on, not paused, and the permission is missing:
   macOS's own prompt, once. Granted later in System Settings, it's noticed within 2 s.
3. **quickUschovna's settings** come over silently: the sender email and the links still valid.
   With no email, the first send asks for it in the bubble.
4. Nothing else: no window, no tour. Launch at Login is on.

## Updates

Check for Updates… in the panel, as both apps had it: only when chosen, never by itself; Sparkle's
windows. While something is running, Install and Relaunch waits until the jobs are done. Debug
builds only beep, so a dev build never replaces itself with a release.

## For everything

- Dragging files out of the bubble or Recent doesn't open the app's own zone, and its icon doesn't
  take them.
- Light and dark mode, the system accent colour, system materials and fonts. Animations of 150 ms
  or less.
- Every surface hangs from the icon, 8 pt left of it and 6 pt under the menu bar, kept 8 pt inside
  the screen, on the display whose menu bar holds the icon.
- Sizes from `ByteCountFormatter`, dates from `DateFormatter`, so they follow the system's locale.
- The Mac doesn't idle-sleep while a job is running.

## Privacy

Files go to Úschovna only when sent, and nowhere else; the Compressor never goes online. The
sender address is kept in the app's preferences and sent only to Úschovna with each package.
Recent is kept in `~/Library/Application Support/Essentials/history.json`: links that are still
valid, and where compressed files were put. Window titles and positions stay in memory only while
a switcher is open. Check for Updates… asks GitHub for the latest release, only when chosen. No
analytics, crash reporting or telemetry.

## Out of scope

Editing a preset in place; trimming, cropping or converting for its own sake; a keyboard
shortcut for sending; recipients or messages; a main window, a Dock icon or onboarding; automatic
update checks; plugins of any kind.
