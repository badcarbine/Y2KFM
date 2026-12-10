# Y2KFM

<img src="docs/icon-256.png" width="128" alt="The Y2KFM icon: an hourglass of colour-wheel sand">

A file manager for macOS whose windows are drawn by a **Kaleidoscope** scheme,
the theming add-on for Mac OS 8 and 9. It runs on the normal macOS desktop
(the menu bar stays macOS's), but its own windows, buttons, scroll bars,
menus and icons all come from the selected scheme.

![Y2KFM running on macOS with the Syzygy scheme: the Settings window and a browser window](docs/y2kfm-running.jpg)

*Y2KFM on macOS with the Syzygy scheme: Settings and a browser window in list view.*

![Studio Gray, drawn by ThemeKit](docs/studio-gray-preview.png)

*Studio Gray, the built-in theme, drawn by ThemeKit at 200%.*

![MacPlaza, a Kaleidoscope 2 scheme, drawn by ThemeKit](docs/macplaza-preview.png)

*MacPlaza, a Kaleidoscope 2 scheme, opened from its `.sit`.*

All text is in Millennium 12, Y2KFM's own pixel font.

## Status

| Part | State |
|---|---|
| **ThemeKit**: reading schemes and drawing with them | Working, tested on Linux. Kaleidoscope 2 schemes draw their windows (with pressed and rolled-up pictures), scroll bars, buttons, check boxes and radio buttons; their menus and tabs still need work |
| **The app's windows** (FMUI): browsing, file operations, menus, dialogs, Settings | Working; checked on Linux by `y2kfm-selftest`, which drives the windows and draws them to PNG |
| **The Mac app** (AppKit): real windows, menu bar, drag and drop | First version; not yet built on a Mac |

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

## Running the app

Needs macOS 14 (Sonoma) or later and Apple's Command Line Tools
(`xcode-select --install`); the full Xcode app isn't needed. In Terminal, in
this folder:

```bash
./build-app.sh
```

```bash
open build/Y2KFM.app
```

`build-app.sh` builds a release copy and wraps it as `build/Y2KFM.app`, with
Studio Gray inside. You can drag the app to Applications. To try a change
without making the app, `swift run Y2KFM` also works.

![A Y2KFM window in list view](docs/app-list.png)

### Using it

- **Windows:** a new window opens on your home folder (⌘N). Double-click a
  folder to open it in the same window. The toolbar under the title bar has
  Back, Forward and Up buttons (also ⌘[, ⌘] and ⌘↑) and shows where the folder
  is. Settings can open folders in new windows instead. Double-click a file to
  open it in its usual app.
- **Title bar boxes:** the close box closes the window, the zoom box fits it to
  its contents and the collapse box minimizes it to the Dock (⌘M). In Settings
  the collapse box can instead roll the window up into its title bar, as in
  Mac OS 8; double-clicking the title bar always does that. Each box shows the
  scheme's own pressed picture while you hold it. Kaleidoscope schemes have no
  hover pictures, so the boxes don't change when the pointer is only over them.
- **Views:** View ▸ as Icons (⌘1) or as List (⌘2). In list view click a
  column heading to sort, and the triangles open folders in place
  (Option-click opens everything inside too). Drag the border between two
  column headings to resize a column, or double-click it to fit the column to
  its longest entry; widths are remembered. A narrow Date column drops the time.
- **Show Hidden Files** (⇧⌘.) and **Show File Extensions** are in the View
  menu, and in Settings.
- **Files:** drag to move (to another disk, or with Option, to copy). Cut,
  Copy, Paste, Duplicate (⌘D), New Folder (⇧⌘N) and Move to Trash (⌘⌫). Click
  a selected name, or press Return, to rename it. Undo (⌘Z) reverses the last
  move, rename, new folder or trash. Files can also be dragged to and from the
  Finder.
- **Right-click** for a menu of what you can do with the item or the window.
- **Settings** (⌘,): pick a theme, open a new one, its accent colour, window
  size (100–400%, 125% to start) with sharp or smooth pixels, and the options
  above.
- **Themes:** Open Theme… takes a Kaleidoscope scheme as `.sit` or
  `.sit.hqx`. Y2KFM keeps its own copy, in
  `~/Library/Application Support/Y2KFM/Themes`, so the download can be
  deleted. Dropping a scheme on the app's icon also adds it.

![Settings](docs/app-settings.png)

![A right-click menu](docs/app-menu.png)

![A name clash while copying](docs/app-conflict.png)

macOS asks for permission the first time Y2KFM opens Desktop, Documents,
Downloads or a removable disk. Some system folders need Full Disk Access
(System Settings ▸ Privacy & Security).

## How it's built

| Part | What it does | Builds on |
|---|---|---|
| `ThemeKit` | Reads schemes and draws with them | Any system |
| `FMCore` | Files, sorting, settings, file operations, the theme list | Any system |
| `FMUI` | Every window, control, menu and dialog, drawn to pictures; it takes mouse and key events from the host | Any system |
| `Y2KFM` | The Mac app: shows FMUI's pictures in borderless windows, scaled up, and passes on events, the menu bar, drag and drop and the pasteboard | macOS |

Because everything except the last part is plain Swift, the whole app can be
checked on Linux.

## The icon

`tools/render_icon.py` renders the icon with a small ray tracer (numpy and
Pillow) and writes `icon_1024.png` and `Y2KFM.icns`; `Resources/Y2KFM.icns`
is its output.

```bash
python3 tools/render_icon.py out
```

## Checks and previews

```bash
swift build
swift run y2kfm-selftest
```

`y2kfm-selftest` checks the theme engine and the app's windows: browsing,
list view, file operations (in a temporary folder), dialogs and menus,
Settings and themes. It ends with "All 14 checks passed." To also check the
window boxes of other schemes, list them in `Y2KFM_THEMES`, separated by `:`. Give it a folder
name, as in `swift run y2kfm-selftest shots`, to also save pictures of the
windows it opened. It's a plain program rather than a `swift test` suite,
because test suites don't build on a Mac with only the Command Line Tools.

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
