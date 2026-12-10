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

var scene = Bitmap(width: 900, height: 500, fill: RGB(0x66, 0x66, 0x99).argb)
if let p = QuickDraw.ppat(theme.fork["ppat", 16]?.data ?? []) { scene.tile(p, 0, 0, scene.width, scene.height) }

func place(_ img: Bitmap, _ layout: FrameLayout, _ x: Int, _ y: Int, title: String, bold: Bool = true) -> IRect {
    scene.draw(img, at: x, y)
    let t = layout.title
    text(title, x + t.x, y + t.y, t.w, t.h, layout.titleColor, center: true, bold: bold)
    return IRect(x + layout.content.x, y + layout.content.y, layout.content.w, layout.content.h)
}

/// A Finder window: placard, list or icons, scroll bars and grow box.
func finderWindow(_ x: Int, _ y: Int, _ cw: Int, _ ch: Int, title: String, active: Bool, list: Bool) {
    let (img, l) = theme.frame(.document, contentWidth: cw, contentHeight: ch, active: active, titleWidth: approxWidth(title))
    let c = place(img, l, x, y, title: title)
    let ink = active ? theme.text : theme.dimText
    // the info placard
    scene.draw(theme.placard(width: cw, height: 20), at: c.x, c.y)
    text(list ? "6 items, 212.4 GB available" : "3 items, 212.4 GB available", c.x, c.y + 3, cw, 14, ink, center: true)
    scene.fill(c.x, c.y + 20, cw, 1, theme.chrome.outline)
    var top = c.y + 21
    if list {
        let cols: [(String, Int)] = [("Name", 170), ("Date Modified", 140), ("Size", cw - 15 - 310)]
        var hx = c.x
        for (i, (n, w)) in cols.enumerated() {
            scene.draw(theme.listHeader(width: w, height: 17, selected: i == 0), at: hx, top)
            text(n, hx + (i == 0 ? 24 : 5), top + 1, w - 8, 15, ink)
            hx += w
        }
        top += 17
        let rows: [(IconKind, String, String, String, Bool)] = [
            (.application, "Applications", "Tue, Dec 7, 1999", "—", false),
            (.folder, "Documents", "Mon, Dec 6, 1999", "—", true),
            (.systemFolder, "System Folder", "Fri, Nov 12, 1999", "—", false),
            (.document, "Read Me", "Wed, Oct 20, 1999", "12 K", false),
            (.preferences, "Finder Preferences", "Thu, Dec 9, 1999", "4 K", false),
            (.trash, "Trash", "Today", "—", false),
        ]
        for (i, r) in rows.enumerated() {
            let ry = top + 2 + i * 19
            if [.folder, .application, .systemFolder].contains(r.0) {
                let tri = theme.disclosureTriangle(open: false)
                scene.draw(tri, at: c.x + 5, ry + (18 - tri.height) / 2)
            }
            if let ic = r.4 ? theme.selectedIcon(r.0, small: true) : theme.icon(r.0, small: true) {
                scene.draw(ic, at: c.x + 20, ry + 1)
            }
            if r.4 { scene.fill(c.x + 39, ry + 2, approxWidth(r.1) + 6, 15, theme.highlight) }
            text(r.1, c.x + 42, ry + 3, 125, 14, ink)
            text(r.2, c.x + 175, ry + 3, 135, 14, ink)
            text(r.3, c.x + 315, ry + 3, 60, 14, ink)
        }
    } else {
        for (i, (k, n)) in [(IconKind.folder, "Projects"), (.document, "Notes.txt"), (.application, "Y2KFM")].enumerated() {
            if let ic = theme.icon(k) { scene.draw(ic, at: c.x + 24 + i * 80, c.y + 34) }
            text(n, c.x + i * 80 - 4, c.y + 68, 88, 14, ink, center: true)
        }
    }
    // scroll bars overlap the content's edge lines; the grow box sits in the corner
    let vLen = c.maxY - (top - 1) - 15 + 1
    scene.draw(theme.scrollBar(vertical: true, length: vLen, thumb: list ? 0.0 : nil, active: active), at: c.maxX - 15, top - 1)
    scene.draw(theme.scrollBar(vertical: false, length: cw - 15 + 2, thumb: list ? 0.3 : nil, active: active), at: c.x - 1, c.maxY - 15)
    if let gb = theme.growBox(active: active) { scene.draw(gb, at: c.maxX - 15, c.maxY - 15) }
}

finderWindow(450, 16, 300, 150, title: "Documents", active: false, list: false)
finderWindow(20, 40, 390, 210, title: "Macintosh HD", active: true, list: true)

// ---- a dialog like the Kaleidoscope sampler
do {
    let cw = 250, ch = 150
    let (img, l) = theme.frame(.dialog, contentWidth: cw, contentHeight: ch, active: true, titleWidth: approxWidth("Copy"))
    let c = place(img, l, 450, 214, title: "Copy")
    text("Copying “Holiday Photos”…", c.x + 12, c.y + 10, cw - 24, 14, theme.text)
    scene.draw(theme.progressBar(width: cw - 24, value: 0.6), at: c.x + 12, c.y + 32)
    text("Items remaining: 38", c.x + 12, c.y + 52, cw - 24, 14, theme.text)
    let rows: [(String, Int, ControlState)] = [("Replace", 1, .normal), ("Keep Both", 0, .normal)]
    for (i, r) in rows.enumerated() {
        let rb = theme.radioButton(value: r.1, state: r.2)
        scene.draw(rb, at: c.x + 12, c.y + 76 + i * 20)
        text(r.0, c.x + 32, c.y + 76 + i * 20, 90, 14, theme.text)
    }
    let cb = theme.checkBox(value: 1)
    scene.draw(cb, at: c.x + 130, c.y + 76)
    text("Apply to all", c.x + 150, c.y + 76, 90, 14, theme.text)
    scene.draw(theme.pushButton(width: 70, state: .normal), at: c.maxX - 170, c.maxY - 30)
    text("Stop", c.maxX - 170, c.maxY - 29, 70, 18, theme.buttonTextColor(.normal), center: true)
    scene.draw(theme.pushButton(width: 76, height: 26, state: .normal, isDefault: true), at: c.maxX - 88, c.maxY - 33)
    text("OK", c.maxX - 88, c.maxY - 29, 76, 18, theme.buttonTextColor(.normal), center: true)
}

// ---- a utility (floating) window
do {
    let cw = 120, ch = 60
    let (img, l) = theme.frame(.utility, contentWidth: cw, contentHeight: ch, active: true, titleWidth: 0)
    let c = place(img, l, 770, 214, title: "")
    for (i, v) in [0, 1, 2].enumerated() {
        scene.draw(theme.checkBox(value: v), at: c.x + 10 + i * 20, c.y + 10)
        scene.draw(theme.radioButton(value: v), at: c.x + 10 + i * 20, c.y + 34)
    }
}

// ---- controls in every state
do {
    let y = 300
    var x = 20
    for (s, n) in [(ControlState.normal, "Normal"), (.pressed, "Pressed"), (.disabled, "Disabled")] {
        scene.draw(theme.pushButton(width: 76, state: s), at: x, y)
        text(n, x, y + 1, 76, 18, theme.buttonTextColor(s), center: true)
        x += 86
    }
    let pw = 130
    scene.draw(theme.popupButton(width: pw, state: .normal), at: x, y + 2)
    text("List View", x + 8, y + 2, pw - 30, 15, theme.popupTextColor(.normal))
    // accents: one progress bar each
    let saved = theme.accentIndex
    for i in theme.accents.indices {
        theme.accentIndex = i
        scene.draw(theme.progressBar(width: 110, value: 0.7), at: 20 + (i % 3) * 122, 340 + (i / 3) * 20)
    }
    theme.accentIndex = saved
}

// ---- a pop-up menu, chosen item in the accent colour
do {
    let mc = theme.menuColors
    let x = 730, y = 330, w = 150
    let items = ["Open", "Get Info", "Duplicate", "-", "Move to Trash"]
    let h = items.reduce(0) { $0 + ($1 == "-" ? 9 : 18) } + 4
    scene.fill(x + 2, y + 2, w, h, RGB(0x33, 0x33, 0x33))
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
