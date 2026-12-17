# App icon

The app icon is `Essentials/AppIcon.icon`, an Icon Composer document (`icon.json` plus one SVG
per layer). It's the menu-bar cube drawn solid: a cube seen from above, its top inset like a
keycap, on a square that runs from teal to indigo. The two side faces carry the two apps it
replaces, quickUschovna's teal on the left and BetterTab's indigo on the right (pale in light mode,
full colour on a dark square in dark mode); the top is the new tool. The design is
`design/prototype/AppIcon.dc.html`, and the spec sheet's § The app icon has its numbers. The system
derives the tinted and clear looks.

Xcode compiles it into `Assets.car` and `AppIcon.icns` because the Essentials target sets
`ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`; the `Essentials` folder is synchronized with the
target, so the document needs no other entry in the project. Don't edit the bundle by hand: change
the numbers at the top of `make-icon.swift` (the cube's corners, the rounding, the two palettes) and
regenerate it with `xcrun swift design/icon/make-icon.swift` from the repo root. To preview it
without opening any app, render it with Icon Composer's command-line tool (renditions `Default`,
`Dark`, `TintedLight`, `TintedDark`, `ClearLight`, `ClearDark`):

```
"$(dirname "$(xcode-select -p)")/Applications/Icon Composer.app/Contents/Executables/ictool" \
  Essentials/AppIcon.icon --export-image --output-file /tmp/AppIcon.png \
  --platform macOS --rendition Default --width 1024 --height 1024 --scale 1
```

`ictool` looks for `icrtool` beside the path it was started from, so call it by its real path, not
through a symlink. Render at `--width 16` and `--width 32` too when the shapes change: at 32 px
the three faces and the inset must still read, and at 16 px the cube at least.

`AppIcon.png` here is the `Default` rendition at 512 × 512, exported with the same command, for the
README and anywhere else outside the app. Export it again whenever the icon changes.

To hold the result against the design, `xcrun swift design/icon/make-icon.swift --reference
<folder>` draws the design itself with CoreGraphics, as the prototype's SVG does (including the
gloss and the rim the designer drew to stand in for the system's glass), to `reference-light.png`
and `reference-dark.png`. Both the document and the reference come from the same numbers.

## How the design became layers

The first group in `icon.json`, and the first layer in a group, is drawn on top.

| Group | Layers | Why |
|---|---|---|
| Cube | `inset`, `right`, `left`, `top` | The design's four shapes, stacked as its SVG stacks them, each with its two-colour gradient running down its own height (white for the top). Flat colour, not glass: glass draws a bright rim round each layer, and the design's cube has none. |
| Shadow | `silhouette` | Casts the design's one soft shadow. Only glass gets a shadow, and each glass layer gets its own, so three glass faces cast three that pile up into a dark spot where they meet. Instead one piece of glass in the cube's outline lies out of sight under the faces and casts one shadow. |
| Backdrop | `backdrop` (`backdrop-dark` in dark) | The background on the diagonal, through three colours. Hidden in the tinted and clear looks. |

What the format made necessary, all checked by rendering with `ictool` and by building:

- **A gradient in `icon.json` has exactly two colours.** On a layer it runs between two points of
  the layer's bounding box, which is how the design shades its faces. On the icon's own background
  it always runs from the top edge to the bottom one: `orientation` is ignored there.
- **So the design's background is a layer.** It runs from the top left to the bottom right through
  three colours, which the icon's fill can do neither of. `backdrop.svg` covers the canvas with the
  SVG's own gradient, which Icon Composer keeps when `icon.json` gives the layer no fill, and dark
  mode swaps the file (`image-name-specializations`). In the tinted and clear looks a layer that
  size would become a sheet of glass over the whole icon, so it's hidden there
  (`hidden-specializations`, appearance `tinted`) and the system's background shows. The icon's own
  fill is the background's first and last colours, top to bottom: it lies under the backdrop and is
  what the tinted look is built on.
- **Corners rounded by a 26 stroke** in the design become filled outlines: actool fills a layer's
  paths and would drop a stroke's width. `make-icon.swift` grows each face by 13 with round
  corners, which is the same shape.
- **The shadow is the system's,** at full strength: it has no offset or blur to set. It comes out
  close to the design's (20 down, blur 24, black at 22 %) in light mode and a little fainter than
  the design's 50 % in dark.
- **The square itself, its gloss and its rim are the system's.** The design draws them to look
  like macOS; the document has no layers for them. macOS also draws the square smaller than the
  canvas, with a margin, so the icon in Finder is the design at about four fifths.

There is one look the document can't be made right for. For an icon with no dark version, the
system builds one itself from the light artwork; asked for that version of this icon, it draws the
light backdrop and tints two of the faces. Apple's own icons with a full picture behind them
(Maps) come out the same way, and since this icon has a real dark version the system shouldn't
need it.

The menu-bar icon is the same cube in outline, a template image drawn in code
(`Essentials/UI/Glyphs.swift`, from `design/prototype/Glyph.dc.html`). The two share proportions
(a cube seen from above, the inset half the top face) but not numbers, so when one changes, look at
the other.
