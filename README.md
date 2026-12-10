# Y2KFM

A file manager for macOS whose windows are drawn by a **Kaleidoscope** scheme,
the theming add-on for Mac OS 8 and 9. It runs on the normal macOS desktop
(the menu bar stays macOS's), but its own windows, buttons, scroll bars,
menus and icons all come from the selected scheme.

![Studio Gray, drawn by ThemeKit](docs/studio-gray-preview.png)

*Studio Gray, the built-in theme, drawn by ThemeKit at 200%.*

![MacPlaza, a Kaleidoscope 2 scheme, drawn by ThemeKit](docs/macplaza-preview.png)

*MacPlaza, a Kaleidoscope 2 scheme, opened from its `.sit`.*

All text is in Millennium 12, Y2KFM's own pixel font.

## Status

| Part | State |
|---|---|
| **ThemeKit**: reading schemes and drawing with them | Working, tested on Linux. Kaleidoscope 2 schemes draw their windows, buttons, check boxes and radio buttons; their scroll bars, menus and tabs still need work |
| **The Mac app**: windows, browsing, file operations, Settings | Not started |

## ThemeKit

Plain Swift with no AppKit, so it builds and is tested on Linux as well as macOS.

- **Opening schemes:**
  - StuffIt archives (`.sit`): classic and StuffIt 5, methods 0 (stored),
    13 and 15 (Arsenic).
  - BinHex (`.sit.hqx`, `.hqx`), MacBinary, AppleSingle and AppleDouble,
    or a bare resource fork, nested in any order.
  - Every scheme in an archive is found, also inside folders.
- **Resources:** a resource-fork reader plus the QuickDraw formats schemes
  use: colour icons (`cicn`), patterns (`ppat`), colour tables (`clut`) and
  Finder icon families (`ICN#`, `icl4`, `icl8`, `ics#`, `ics4`, `ics8`).
- **Window frames:**
  - Kaleidoscope 1 schemes (Studio Gray is one) contain no pictures of
    windows. Kaleidoscope drew Mac OS 8's Platinum window, coloured from small
    sample tiles in the scheme, with the scheme's own close, zoom and collapse
    boxes and racing stripes. ThemeKit does the same, pixel for pixel, for
    document, dialog, alert and utility windows, active and inactive.
  - Kaleidoscope 2 schemes give a picture of a whole window and a layout
    (`wnd#`) saying which parts stretch. ThemeKit stretches it to any size.
  - Each frame comes with its layout: where the content, title, close box,
    zoom box and collapse box are.
- **Controls:** push buttons (normal, pressed, disabled and default),
  Platinum scroll bars with both arrows together, progress bars (filled and
  moving), pop-up buttons, list-view column headers, placards, check boxes,
  radio buttons, disclosure triangles, the grow box and menu colours. Where a
  scheme has its own small icons for a control (Studio Gray does for check
  boxes, radio buttons, scroll arrows, window boxes and disclosure
  triangles), those are used.
- **Accent colours:** the scheme's highlight colours. Studio Gray has 18,
  from Lavender to Teal. The accent colours menu highlights, scroll-bar
  thumbs and progress bars.
- **Icons:** the scheme's own icons for the kinds of item it has (folders,
  System Folder, Preferences, Fonts, Trash and so on) and its generic
  document, folder and application icons for everything else.
  `FileIcon.kind(path:…)` decides which icon a file or folder gets.
- **Scaling:** drawing is done at the scheme's own size (one scheme pixel is
  one pixel), then scaled up, sharp (nearest neighbour) or smooth.
- **PNG output** for previews and checks.

## Building

Needs Swift 5.9 or later. On a Mac, Apple's Command Line Tools are enough
(`xcode-select --install`); the full Xcode app isn't needed.

```bash
swift build
swift run y2kfm-selftest
```

`y2kfm-selftest` checks the theme engine and ends with "All 8 checks passed."
It's a plain program rather than a `swift test` suite, because test suites
don't build on a Mac with only the Command Line Tools.

The preview tool draws a test scene from any scheme:

```bash
swift run y2kfm-preview "Themes/Studio Gray.sit" preview
```

```bash
swift run y2kfm-preview "Themes/Studio Gray.sit" preview 4 3
```

The optional third and fourth arguments are the accent number (0 is the
first) and the scale. It writes `scene.png`, a scaled copy and `icons.png`
with every icon kind.

## The Mac app (planned)

- **Themes:** Studio Gray is built in. *Open Theme…* in Settings opens a
  `.sit` or `.sit.hqx`; the app keeps its own copy and a list of loaded themes
  to choose from or remove. Switching applies to open windows straight away.
  Settings also picks the accent colour.
- **Scaling:** a size slider in Settings, with a Sharp or Smooth choice.
- **Browsing:** icon view and list view, with sortable columns and disclosure
  triangles. A folder opens in the same window, with Back, Forward and
  Enclosing Folder; a setting opens folders in new windows instead.
- **Show Hidden Files** (⇧⌘.) and **Show File Extensions** in the View menu.
- **File operations:** move, copy (Option-drag), Cut, Copy, Paste, Duplicate,
  rename, New Folder and Move to Trash, with Undo. Copies show a themed
  progress window, and name clashes a themed Replace / Keep Both / Stop dialog.
- **Themed dialogs and menus:** the app draws its own Open Theme dialog,
  right-click menus and pop-up menus in the scheme.

## Font

The app's text is set in **Millennium 12**, a pixel font drawn for Y2KFM in
the style of the classic Mac system font: heavy two-pixel strokes, rounded
capitals, 16-pixel lines. Every glyph is original (`PixelFont.swift`). It
covers ASCII, curly quotes, dashes, the ellipsis, ⌘, ©, ®, ™ and accented
Latin letters, and like the themes it stays sharp at every scale.

## Credits

- **Studio Gray** (in `Themes/`) is a Kaleidoscope scheme by Akamai Design,
  whose read-me says: "Please feel free to change or use this scheme in any
  way that you can imagine."
- The StuffIt decompression tables in `StuffItTables.swift` come from
  XADMaster (The Unarchiver), LGPL 2.1.
- Kaleidoscope was made by Greg Landweber and Arlo Rose.
