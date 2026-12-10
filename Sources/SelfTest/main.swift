// Y2KFM self-test: checks the theme engine without needing any test framework,
// so it runs the same with Apple's Command Line Tools, full Xcode, or on Linux.
//   swift run y2kfm-selftest [folder]    (with a folder: also saves screenshots of the app's windows)
import Foundation
import ThemeKit

struct Checks {
    /// The scheme that ships with the app, from the repository's Themes folder.
    func studioGray() throws -> Theme {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Themes/Studio Gray.sit"))
        let files = try SchemeArchive.schemes(in: [UInt8](data), fileName: "Studio Gray.sit")
        guard files.count == 1 else { throw Failed("expected one scheme, found \(files.count)") }
        return try Theme(file: files[0])
    }

    func testUnpacksStudioGray() throws {
        let t = try studioGray()
        check(t.name == "Studio Gray")
        check(!t.isLayoutScheme)
        check(t.accents.count == 18)
        check(t.accent?.name == "Lavender")
    }

    func testFrameLayout() throws {
        let t = try studioGray()
        let (img, l) = t.frame(.document, contentWidth: 200, contentHeight: 100, active: true, titleWidth: 50)
        check(img.width == l.width)
        check(l.content.w == 200)
        check(l.content.h == 100)
        check(l.closeBox != nil)
        check(l.zoomBox != nil)
        let ins = t.frameInsets()
        check(l.width - l.shadow == 200 + ins.left + ins.right)
        check(l.height - l.shadow == 100 + ins.top + ins.bottom)
    }

    func testControlsFromSmallIcons() throws {
        let t = try studioGray()
        // Studio Gray's check boxes, radio buttons and scroll arrows are its 'ics8' icons
        check(t.ics(-10233) != nil)
        check(t.ics(-10219) != nil)
        check(t.ics(-10204) != nil)
        let bar = t.scrollBar(vertical: true, length: 120, thumb: 0.5)
        check(bar.width == 16)
        check(bar.height == 120)
    }

    func testIcons() throws {
        let t = try studioGray()
        for k in IconKind.allCases { check(t.icon(k) != nil, "\(k)") }
        check(t.icon(.folder, small: true)?.width == 16)
    }

    func testFileIconKinds() {
        let home = "/Users/me"
        check(FileIcon.kind(path: "/Applications/Safari.app", isDirectory: true, isPackage: true, home: home) == .application)
        check(FileIcon.kind(path: "/Users/me/Notes.txt", isDirectory: false, home: home) == .document)
        check(FileIcon.kind(path: "/Users/me/Library/Preferences", isDirectory: true, home: home) == .preferencesFolder)
        check(FileIcon.kind(path: "/", isDirectory: true, isVolume: true, home: home) == .hardDisk)
    }

    func testPixelFont() {
        let f = PixelFont.millennium
        check(f.width("I") == 2)
        check(f.width("Il") == 5)
        check(f.width("Macintosh HD") > 60)
        check(f.truncated("Macintosh HD", to: 40).last == "…")
        check(f.width(f.truncated("Macintosh HD", to: 40)) <= 40)
        var img = Bitmap(width: 40, height: 16, fill: 0xFFFF_FFFF)
        f.draw("Hi", into: &img, x: 0, y: 0, color: .black)
        check(img[0, f.capTop] == RGB.black.argb)        // top of the H
        check(img[2, f.capTop] == 0xFFFF_FFFF)           // between its strokes
    }

    func testPNGHeader() {
        let png = PNG.encode(Bitmap(width: 3, height: 2, fill: 0xFF00_FF00))
        check(Array(png[0..<8]) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    func testBinHexWrapped() throws {
        // A .sit.hqx is the same archive in BinHex text; build one and read it back.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let sit = [UInt8](try Data(contentsOf: root.appendingPathComponent("Themes/Studio Gray.sit")))
        let hqx = BinHexEncoder.encode(name: "Studio Gray.sit", type: "SIT!", creator: "SIT!", data: sit)
        let files = try SchemeArchive.schemes(in: hqx, fileName: "Studio Gray.sit.hqx")
        check(files.count == 1)
    }
}

/// Wraps a file in BinHex 4.0, the way .sit.hqx files were made.
enum BinHexEncoder {
    static func crc(_ bytes: [UInt8]) -> UInt16 {
        var c: UInt16 = 0
        for b in bytes + [0, 0] {
            for i in (0..<8).reversed() {
                let top = c & 0x8000 != 0
                c = c << 1 | UInt16(b >> UInt8(i) & 1)
                if top { c ^= 0x1021 }
            }
        }
        return c
    }

    static func be(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (8 * (n - 1 - $0)) & 0xFF) } }

    static func encode(name: String, type: String, creator: String, data: [UInt8]) -> [UInt8] {
        var head = [UInt8(name.utf8.count)] + Array(name.utf8) + [0] + Array(type.utf8) + Array(creator.utf8)
        head += [0, 0] + be(data.count, 4) + be(0, 4)
        var body = head + be(Int(crc(head)), 2) + data + be(Int(crc(data)), 2) + be(Int(crc([])), 2)
        // run-length escape the marker byte
        var rle: [UInt8] = []
        for b in body { rle.append(b); if b == 0x90 { rle.append(0) } }
        body = rle
        let alphabet = Array("!\"#$%&'()*+,-012345689@ABCDEFGHIJKLMNPQRSTUVXYZ[`abcdefhijklmpqr".utf8)
        var out = Array("(This file must be converted with BinHex 4.0)\r:".utf8)
        var acc = 0, bits = 0, col = 1
        func put(_ v: Int) {
            out.append(alphabet[v]); col += 1
            if col == 64 { out.append(13); col = 0 }
        }
        for b in body {
            acc = acc << 8 | Int(b); bits += 8
            while bits >= 6 { bits -= 6; put(acc >> bits & 63) }
            acc &= (1 << bits) - 1
        }
        if bits > 0 { put(acc << (6 - bits) & 63) }
        out.append(UInt8(ascii: ":"))
        return out
    }
}

struct Failed: Error, CustomStringConvertible { let description: String; init(_ d: String) { description = d } }

var failures = 0
var current = ""
func check(_ ok: Bool, _ note: String = "", line: Int = #line) {
    if !ok { failures += 1; print("  ✘ \(current): check on line \(line) failed \(note)") }
}

extension Checks {
    /// Every theme's close, zoom and collapse boxes are found and have a pressed picture
    /// that differs from the normal one. Studio Gray always; more themes from
    /// Y2KFM_THEMES (paths separated by ":").
    func testWindowBoxes() throws {
        var themes = [try studioGray()]
        for path in (ProcessInfo.processInfo.environment["Y2KFM_THEMES"] ?? "").split(separator: ":") {
            let data = try Data(contentsOf: URL(fileURLWithPath: String(path)))
            let files = try SchemeArchive.schemes(in: [UInt8](data), fileName: (String(path) as NSString).lastPathComponent)
            themes.append(try Theme(file: files[0]))
        }
        for t in themes {
            let (img, l) = t.frame(.document, contentWidth: 300, contentHeight: 120, active: true, titleWidth: 60)
            let boxes = [l.closeBox, l.collapseBox, l.zoomBox]
            for (which, box) in boxes.enumerated() {
                guard let r = box else { check(false, "\(t.name): box \(which) missing"); continue }
                guard let p = t.pressedWindowBox(which) else { check(false, "\(t.name): no pressed box \(which)"); continue }
                let normal = img.crop(r.x, r.y, p.width, p.height)
                check(normal.pixels != p.pixels, "\(t.name): pressed box \(which) looks the same")
            }
            let (rolled, rl) = t.frame(.document, contentWidth: 300, contentHeight: 120, active: true, titleWidth: 60, collapsed: true)
            check(rolled.height < img.height && rl.closeBox != nil, "\(t.name): rolled-up window")
            print("    \(t.name): boxes and pressed pictures OK")
        }
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
let checks = Checks()
let all: [(String, () throws -> Void)] = [
    ("testUnpacksStudioGray", checks.testUnpacksStudioGray),
    ("testFrameLayout", checks.testFrameLayout),
    ("testControlsFromSmallIcons", checks.testControlsFromSmallIcons),
    ("testIcons", checks.testIcons),
    ("testFileIconKinds", checks.testFileIconKinds),
    ("testPixelFont", checks.testPixelFont),
    ("testPNGHeader", checks.testPNGHeader),
    ("testBinHexWrapped", checks.testBinHexWrapped),
    ("testWindowBoxes", checks.testWindowBoxes),
    ("app: browsing", AppChecks().testBrowsing),
    ("app: list view", AppChecks().testListView),
    ("app: file operations", AppChecks().testFileOperations),
    ("app: dialogs and menus", AppChecks().testDialogs),
    ("app: settings and themes", AppChecks().testSettingsAndThemes),
]
for (name, run) in all {
    current = name
    let before = failures
    do { try run() } catch { failures += 1; print("  ✘ \(name): \(error)") }
    print(failures == before ? "✔ \(name)" : "✘ \(name)")
}
print(failures == 0 ? "All \(all.count) checks passed." : "\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
