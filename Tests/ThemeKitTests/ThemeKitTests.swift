import Foundation
import XCTest
@testable import ThemeKit

final class ThemeKitTests: XCTestCase {
    /// The scheme that ships with the app, from the repository's Themes folder.
    func studioGray() throws -> Theme {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Themes/Studio Gray.sit"))
        let files = try SchemeArchive.schemes(in: [UInt8](data), fileName: "Studio Gray.sit")
        XCTAssertEqual(files.count, 1)
        return try Theme(file: files[0])
    }

    func testUnpacksStudioGray() throws {
        let t = try studioGray()
        XCTAssertEqual(t.name, "Studio Gray")
        XCTAssertFalse(t.isLayoutScheme)
        XCTAssertEqual(t.accents.count, 18)
        XCTAssertEqual(t.accent?.name, "Lavender")
    }

    func testFrameLayout() throws {
        let t = try studioGray()
        let (img, l) = t.frame(.document, contentWidth: 200, contentHeight: 100, active: true, titleWidth: 50)
        XCTAssertEqual(img.width, l.width)
        XCTAssertEqual(l.content.w, 200)
        XCTAssertEqual(l.content.h, 100)
        XCTAssertNotNil(l.closeBox)
        XCTAssertNotNil(l.zoomBox)
        let ins = t.frameInsets()
        XCTAssertEqual(l.width - l.shadow, 200 + ins.left + ins.right)
        XCTAssertEqual(l.height - l.shadow, 100 + ins.top + ins.bottom)
    }

    func testControlsFromSmallIcons() throws {
        let t = try studioGray()
        // Studio Gray's check boxes, radio buttons and scroll arrows are its 'ics8' icons
        XCTAssertNotNil(t.ics(-10233))
        XCTAssertNotNil(t.ics(-10219))
        XCTAssertNotNil(t.ics(-10204))
        let bar = t.scrollBar(vertical: true, length: 120, thumb: 0.5)
        XCTAssertEqual(bar.width, 16)
        XCTAssertEqual(bar.height, 120)
    }

    func testIcons() throws {
        let t = try studioGray()
        for k in IconKind.allCases { XCTAssertNotNil(t.icon(k), "\(k)") }
        XCTAssertEqual(t.icon(.folder, small: true)?.width, 16)
    }

    func testFileIconKinds() {
        let home = "/Users/me"
        XCTAssertEqual(FileIcon.kind(path: "/Applications/Safari.app", isDirectory: true, isPackage: true, home: home), .application)
        XCTAssertEqual(FileIcon.kind(path: "/Users/me/Notes.txt", isDirectory: false, home: home), .document)
        XCTAssertEqual(FileIcon.kind(path: "/Users/me/Library/Preferences", isDirectory: true, home: home), .preferencesFolder)
        XCTAssertEqual(FileIcon.kind(path: "/", isDirectory: true, isVolume: true, home: home), .hardDisk)
    }

    func testPixelFont() {
        let f = PixelFont.millennium
        XCTAssertEqual(f.width("I"), 2)
        XCTAssertEqual(f.width("Il"), 5)
        XCTAssertGreaterThan(f.width("Macintosh HD"), 60)
        XCTAssertEqual(f.truncated("Macintosh HD", to: 40).last, "…")
        XCTAssertLessThanOrEqual(f.width(f.truncated("Macintosh HD", to: 40)), 40)
        var img = Bitmap(width: 40, height: 16, fill: 0xFFFF_FFFF)
        f.draw("Hi", into: &img, x: 0, y: 0, color: .black)
        XCTAssertEqual(img[0, f.capTop], RGB.black.argb)        // top of the H
        XCTAssertEqual(img[2, f.capTop], 0xFFFF_FFFF)           // between its strokes
    }

    func testPNGHeader() {
        let png = PNG.encode(Bitmap(width: 3, height: 2, fill: 0xFF00_FF00))
        XCTAssertEqual(Array(png[0..<8]), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    func testBinHexWrapped() throws {
        // A .sit.hqx is the same archive in BinHex text; build one and read it back.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let sit = [UInt8](try Data(contentsOf: root.appendingPathComponent("Themes/Studio Gray.sit")))
        let hqx = BinHexEncoder.encode(name: "Studio Gray.sit", type: "SIT!", creator: "SIT!", data: sit)
        let files = try SchemeArchive.schemes(in: hqx, fileName: "Studio Gray.sit.hqx")
        XCTAssertEqual(files.count, 1)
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
