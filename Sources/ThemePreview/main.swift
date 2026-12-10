// y2kfm-preview: renders a scheme's windows and controls to PNG.
//
//   y2kfm-preview <scheme.sit|.sit.hqx|.rsrc> <out-dir> [accent-index] [scale]
//
// Writes scene.png (1x), scene-<scale>x.png and text.json: where each piece
// of text goes (the app draws text with the system; this tool leaves it out).

import Foundation
import ThemeKit

struct Text: Encodable {
    var x: Int, y: Int, w: Int, h: Int
    var text: String
    var color: String
    var align: String       // left, center
    var bold = false
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    print("usage: y2kfm-preview <scheme> <out-dir> [accent-index] [scale]")
    exit(2)
}
let url = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args[2])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let bytes = [UInt8](try Data(contentsOf: url))
let files = try SchemeArchive.schemes(in: bytes, fileName: url.lastPathComponent)
guard let file = files.first else { print("no scheme found"); exit(1) }
let theme = try Theme(file: file)
if args.count > 3, let a = Int(args[3]) { theme.accentIndex = a }
let scale = args.count > 4 ? Double(args[4]) ?? 2 : 2

print("scheme: \(theme.name)  (\(theme.isLayoutScheme ? "Kaleidoscope 2" : "Kaleidoscope 1"))")
print("accents: \(theme.accents.map(\.name).joined(separator: ", "))")
print("accent in use: \(theme.accent?.name ?? "-")")

var texts: [Text] = []
func hex(_ c: RGB) -> String { String(format: "#%02X%02X%02X", c.r, c.g, c.b) }
func text(_ s: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: RGB, center: Bool = false, bold: Bool = false) {
    texts.append(Text(x: x, y: y, w: w, h: h, text: s, color: hex(c), align: center ? "center" : "left", bold: bold))
}
func approxWidth(_ s: String) -> Int { s.count * 7 }

var scene = Bitmap(width: 820, height: 556, fill: RGB(0x66, 0x66, 0x99).argb)
// desktop: the scheme's pattern if it has one
if let p = QuickDraw.ppat(theme.fork["ppat", 16]?.data ?? []) { scene.tile(p, 0, 0, scene.width, scene.height) }

func place(_ img: Bitmap, _ layout: FrameLayout, _ x: Int, _ y: Int, title: String) -> IRect {
    scene.draw(img, at: x, y)
    let t = layout.title
    text(title, x + t.x, y + t.y, t.w, t.h, layout.titleColor, center: true, bold: true)
    return IRect(x + layout.content.x, y + layout.content.y, layout.content.w, layout.content.h)
}

// ---- 1. an inactive Finder window behind
do {
    let (img, l) = theme.frame(.document, contentWidth: 300, contentHeight: 150, active: false, titleWidth: approxWidth("Documents"))
    let c = place(img, l, 420, 18, title: "Documents")
    for (i, (k, n)) in [(IconKind.folder, "Projects"), (.document, "Notes.txt"), (.application, "Y2KFM")].enumerated() {
        if let ic = theme.icon(k) { scene.draw(ic, at: c.x + 24 + i * 90, c.y + 20) }
        text(n, c.x + i * 90, c.y + 56, 80, 14, theme.text, center: true)
    }
}

// ---- 2. the active Finder window: list view
var frontContent = IRect(0, 0, 0, 0)
do {
    let cw = 420, ch = 250
    let (img, l) = theme.frame(.document, contentWidth: cw, contentHeight: ch, active: true, titleWidth: approxWidth("Macintosh HD"))
    let c = place(img, l, 24, 40, title: "Macintosh HD")
    frontContent = c
    // info strip
    text("6 items, 212.4 GB available", c.x, c.y + 2, cw - 16, 14, theme.text, center: true)
    scene.fill(c.x, c.y + 18, cw - 15, 1, RGB(0x99, 0x99, 0x99))
    // column headers
    let cols: [(String, Int)] = [("Name", 190), ("Date Modified", 130), ("Size", 85)]
    var hx = c.x
    for (i, (n, w)) in cols.enumerated() {
        let wd = i == cols.count - 1 ? cw - 16 - (hx - c.x) : w
        scene.draw(theme.listHeader(width: wd, selected: i == 0), at: hx, c.y + 19)
        text(n, hx + 6, c.y + 20, wd - 8, 16, .black)
        hx += wd
    }
    let rows: [(IconKind, String, String, String, Bool)] = [
        (.application, "Applications", "Tue, Dec 7, 1999", "—", false),
        (.folder, "Documents", "Mon, Dec 6, 1999", "—", true),
        (.systemFolder, "System Folder", "Fri, Nov 12, 1999", "—", false),
        (.document, "Read Me", "Wed, Oct 20, 1999", "12 K", false),
        (.preferences, "Finder Preferences", "Thu, Dec 9, 1999", "4 K", false),
        (.trash, "Trash", "Today", "—", false),
    ]
    for (i, r) in rows.enumerated() {
        let y = c.y + 38 + i * 20
        if r.4 {
            scene.fill(c.x + 34, y + 1, 112, 18, theme.highlight)
        }
        let tc = theme.text
        // disclosure triangle for folders
        if [.folder, .application, .systemFolder].contains(r.0) {
            let tri = RGB(0x44, 0x44, 0x44)
            for k in 0..<4 { scene.fill(c.x + 6 + k, y + 6 + k, 1, 8 - 2 * k, tri) }
        }
        if let ic = r.4 ? theme.selectedIcon(r.0, small: true) : theme.icon(r.0, small: true) {
            scene.draw(ic, at: c.x + 16, y + 2)
        }
        text(r.1, c.x + 36, y + 3, 150, 14, tc)
        text(r.2, c.x + 190 + 6, y + 3, 124, 14, tc)
        text(r.3, c.x + 320 + 6, y + 3, 80, 14, tc)
    }
    // scroll bars and grow box
    scene.draw(theme.scrollBar(vertical: true, length: ch - 15, thumb: (30, 60)), at: c.maxX - 16, c.y - 1)
    scene.draw(theme.scrollBar(vertical: false, length: cw - 15, thumb: (0, 300)), at: c.x - 1, c.maxY - 16)
    if let g = theme.growBox(active: true) { scene.draw(g, at: c.maxX - 16, c.maxY - 16) }
}

// ---- 3. a dialog: copy progress
do {
    let cw = 330, ch = 120
    let (img, l) = theme.frame(.dialog, contentWidth: cw, contentHeight: ch, active: true, titleWidth: approxWidth("Copy"))
    var img2 = img
    img2.fill(l.content.x, l.content.y, cw, ch, theme.dialogBackground)
    let c = place(img2, l, 470, 215, title: "Copy")
    text("Copying “Holiday Photos” to Backup…", c.x + 14, c.y + 12, cw - 28, 14, theme.text)
    scene.draw(theme.progressBar(width: cw - 28, value: 0.62), at: c.x + 14, c.y + 34)
    text("Items remaining to be copied: 38", c.x + 14, c.y + 54, cw - 28, 14, theme.dimText)
    let bw = 70
    scene.draw(theme.pushButton(width: bw, state: .normal), at: c.maxX - bw - 14 - bw - 12, c.maxY - 34)
    text("Stop", c.maxX - bw - 14 - bw - 12, c.maxY - 33, bw, 18, theme.buttonTextColor(.normal), center: true)
    scene.draw(theme.pushButton(width: bw + 6, height: 26, state: .normal, isDefault: true), at: c.maxX - bw - 17, c.maxY - 37)
    text("Hide", c.maxX - bw - 17, c.maxY - 33, bw + 6, 18, theme.buttonTextColor(.normal), center: true)
}

// ---- 4. controls strip
do {
    let y = 372
    var x = 24
    for (s, n) in [(ControlState.normal, "Normal"), (.pressed, "Pressed"), (.disabled, "Disabled")] {
        scene.draw(theme.pushButton(width: 80, state: s), at: x, y)
        text(n, x, y + 1, 80, 18, theme.buttonTextColor(s), center: true)
        x += 90
    }
    let pw = 140
    scene.draw(theme.popupButton(width: pw, state: .normal), at: x, y + 2)
    text("List View", x + 8, y + 2, pw - 30, 15, theme.popupTextColor(.normal))
    x += pw + 14
    scene.draw(theme.checkBox(checked: true), at: x, y + 4)
    text("Show Hidden Files", x + 18, y + 2, 140, 14, .white)
    scene.draw(theme.radioButton(on: true), at: x, y + 26)
    text("Open in same window", x + 18, y + 24, 150, 14, .white)
    // accent swatches: one progress bar per accent
    let saved = theme.accentIndex
    for i in theme.accents.indices {
        theme.accentIndex = i
        let col = i % 6, row = i / 6
        scene.draw(theme.progressBar(width: 110, value: 0.7), at: 24 + col * 128, 478 + row * 22)
    }
    theme.accentIndex = saved
}

// ---- 5. a pop-up menu, chosen item in the accent colour
do {
    let mc = theme.menuColors
    let x = 620, y = 372, w = 150
    let items = ["Open", "Get Info", "Duplicate", "-", "Move to Trash"]
    let h = items.reduce(0) { $0 + ($1 == "-" ? 9 : 18) } + 4
    scene.fill(x + 2, y + 2, w, h, RGB(0x33, 0x33, 0x33))      // shadow
    scene.fill(x, y, w, h, RGB.black)
    scene.fill(x + 1, y + 1, w - 2, h - 2, mc.background)
    var iy = y + 2
    for (i, it) in items.enumerated() {
        if it == "-" { scene.fill(x + 1, iy + 4, w - 2, 1, mc.disabled); iy += 9; continue }
        if i == 1 { scene.fill(x + 1, iy, w - 2, 18, mc.highlight) }
        text(it, x + 14, iy + 2, w - 20, 14, i == 1 ? mc.highlightText : mc.text)
        iy += 18
    }
}

func write(_ img: Bitmap, _ name: String) throws {
    try Data(PNG.encode(img)).write(to: outDir.appendingPathComponent(name))
}
try write(scene, "scene.png")
try write(scene.scaled(by: scale), "scene-\(scale)x.png")
let enc = JSONEncoder()
enc.outputFormatting = [.prettyPrinted]
try enc.encode(texts).write(to: outDir.appendingPathComponent("text.json"))

// every icon the scheme has, for checking
var sheet = Bitmap(width: 40 * 8, height: 40 * ((IconKind.allCases.count + 7) / 8), fill: RGB.white.argb)
for (i, k) in IconKind.allCases.enumerated() {
    if let ic = theme.icon(k) { sheet.draw(ic, at: (i % 8) * 40 + 4, (i / 8) * 40 + 4) }
}
try write(sheet.scaled(by: 2), "icons.png")
print("wrote \(outDir.path)")
