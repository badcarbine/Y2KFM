// Classic QuickDraw pictures used by schemes: colour icons ('cicn'), pixel
// patterns ('ppat'), colour tables ('clut') and Finder icon families
// ('ICN#', 'icl8', 'icl4', 'ics#', 'ics8', 'ics4').

public enum QuickDraw {
    /// A colour table: index (or value) -> colour.
    static func colorTable(_ b: [UInt8], _ o: Int) -> (colors: [Int: RGB], end: Int) {
        let flags = b.u16(o + 4)
        let n = b.s16(o + 6) + 1
        var cols: [Int: RGB] = [:]
        for i in 0..<max(0, n) {
            let e = o + 8 + i * 8
            let key = flags & 0x8000 != 0 ? i : b.u16(e)
            cols[key] = RGB(UInt8(b.u16(e + 2) >> 8), UInt8(b.u16(e + 4) >> 8), UInt8(b.u16(e + 6) >> 8))
        }
        return (cols, o + 8 + max(0, n) * 8)
    }

    /// A 'clut' resource as a list in entry order.
    public static func clut(_ b: [UInt8]) -> [RGB] {
        let n = max(0, b.s16(6) + 1)
        return (0..<n).map { i in
            let e = 8 + i * 8
            return RGB(UInt8(b.u16(e + 2) >> 8), UInt8(b.u16(e + 4) >> 8), UInt8(b.u16(e + 6) >> 8))
        }
    }

    /// Unpacked pixel rows to a picture.
    static func pixels(_ b: [UInt8], _ o: Int, rowBytes: Int, width w: Int, height h: Int,
                       depth: Int, colors: [Int: RGB]) -> Bitmap {
        var img = Bitmap(width: w, height: h)
        for y in 0..<h {
            let row = o + y * rowBytes
            for x in 0..<w {
                var c: RGB
                switch depth {
                case 16:
                    let p = b.u16(row + 2 * x)
                    c = RGB(UInt8((p >> 10 & 31) * 255 / 31), UInt8((p >> 5 & 31) * 255 / 31), UInt8((p & 31) * 255 / 31))
                case 32:
                    c = RGB(UInt8(b.u8(row + 4 * x + 1)), UInt8(b.u8(row + 4 * x + 2)), UInt8(b.u8(row + 4 * x + 3)))
                case 1, 2, 4, 8:
                    let perByte = 8 / depth
                    let byte = b.u8(row + x / perByte)
                    let shift = (perByte - 1 - x % perByte) * depth
                    let v = byte >> shift & ((1 << depth) - 1)
                    c = colors[v] ?? (depth == 1 ? (v == 0 ? .white : .black) : RGB(255, 0, 255))
                default:
                    c = .black
                }
                img[x, y] = c.argb
            }
        }
        return img
    }

    /// One-bit rows: set bits are `on`, clear ones `off` (nil = see-through).
    static func bits(_ b: [UInt8], _ o: Int, rowBytes: Int, width w: Int, height h: Int,
                     on: RGB?, off: RGB?) -> Bitmap {
        var img = Bitmap(width: w, height: h)
        for y in 0..<h {
            for x in 0..<w {
                let set = (b.u8(o + y * rowBytes + x / 8) >> (7 - x % 8)) & 1 != 0
                if let c = set ? on : off { img[x, y] = c.argb }
            }
        }
        return img
    }

    /// Applies a one-bit mask: clear bits become see-through.
    static func mask(_ img: inout Bitmap, _ b: [UInt8], _ o: Int, rowBytes: Int) {
        for y in 0..<img.height {
            for x in 0..<img.width where (b.u8(o + y * rowBytes + x / 8) >> (7 - x % 8)) & 1 == 0 {
                img[x, y] = 0
            }
        }
    }

    /// A colour icon.
    public static func cicn(_ b: [UInt8]) -> Bitmap? {
        guard b.count >= 82 else { return nil }
        let rowBytes = b.u16(4) & 0x3FFF
        let top = b.s16(6), left = b.s16(8), bottom = b.s16(10), right = b.s16(12)
        let w = right - left, h = bottom - top
        guard w > 0, h > 0, w <= 2048, h <= 2048 else { return nil }
        let depth = b.u16(32)
        let maskRow = b.u16(54), bmapRow = b.u16(68)
        var o = 82
        let maskAt = o
        o += maskRow * h
        o += bmapRow * h
        let (cols, dataAt) = colorTable(b, o)
        var img = pixels(b, dataAt, rowBytes: rowBytes, width: w, height: h, depth: depth, colors: cols)
        if maskRow > 0 { mask(&img, b, maskAt, rowBytes: maskRow) }
        return img
    }

    /// A pixel pattern (tiled to fill areas).
    public static func ppat(_ b: [UInt8]) -> Bitmap? {
        guard b.count >= 28 else { return nil }
        let type = b.u16(0)
        if type == 1, b.u32(2) > 0 {
            let pm = b.u32(2), pd = b.u32(6)
            let rowBytes = b.u16(pm + 4) & 0x3FFF
            let w = b.s16(pm + 12) - b.s16(pm + 8), h = b.s16(pm + 10) - b.s16(pm + 6)
            guard w > 0, h > 0, w <= 1024, h <= 1024 else { return nil }
            let depth = b.u16(pm + 32)
            let ct = b.u32(pm + 42)
            let cols = depth <= 8 && ct > 0 ? colorTable(b, ct).colors : [:]
            return pixels(b, pd, rowBytes: rowBytes, width: w, height: h, depth: depth, colors: cols)
        }
        // a plain 8x8 black-and-white pattern
        return bits(b, 28, rowBytes: 1, width: 8, height: 8, on: .black, off: .white)
    }

    /// A Finder icon from its family: the deepest colour version available,
    /// with the family's mask. `small` picks the 16x16 versions.
    public static func icon(_ fork: ResourceFork, id: Int, small: Bool) -> Bitmap? {
        let size = small ? 16 : 32
        let monoType = small ? "ics#" : "ICN#"
        let row = size / 8
        guard let mono = fork[monoType, id]?.data, mono.count >= row * size * 2 else { return nil }
        var img: Bitmap
        if let d = fork[small ? "ics8" : "icl8", id]?.data, d.count >= size * size {
            img = Bitmap(width: size, height: size)
            for y in 0..<size {
                for x in 0..<size { img[x, y] = systemPalette8[d.u8(y * size + x)].argb }
            }
        } else if let d = fork[small ? "ics4" : "icl4", id]?.data, d.count >= size * size / 2 {
            img = Bitmap(width: size, height: size)
            for y in 0..<size {
                for x in 0..<size {
                    let v = d.u8(y * size / 2 + x / 2) >> (x % 2 == 0 ? 4 : 0) & 15
                    img[x, y] = systemPalette4[v].argb
                }
            }
        } else {
            img = bits(mono, 0, rowBytes: row, width: size, height: size, on: .black, off: .white)
        }
        mask(&img, mono, row * size, rowBytes: row)
        return img
    }

    /// The Mac's standard 16-colour palette.
    public static let systemPalette4: [RGB] = [
        RGB(hex: 0xFFFFFF), RGB(hex: 0xFCF305), RGB(hex: 0xFF6402), RGB(hex: 0xDD0806),
        RGB(hex: 0xF20884), RGB(hex: 0x4600A5), RGB(hex: 0x0000D4), RGB(hex: 0x02ABEA),
        RGB(hex: 0x1FB714), RGB(hex: 0x006411), RGB(hex: 0x562C05), RGB(hex: 0x90713A),
        RGB(hex: 0xC0C0C0), RGB(hex: 0x808080), RGB(hex: 0x404040), RGB(hex: 0x000000),
    ]

    /// The Mac's standard 256-colour palette: a 6x6x6 cube, then ramps of
    /// red, green, blue and grey, then black.
    public static let systemPalette8: [RGB] = {
        var p: [RGB] = []
        let steps: [UInt8] = [0xFF, 0xCC, 0x99, 0x66, 0x33, 0x00]
        for r in steps { for g in steps { for b in steps { p.append(RGB(r, g, b)) } } }
        p.removeLast()                      // black comes last
        let ramp: [UInt8] = [0xEE, 0xDD, 0xBB, 0xAA, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11]
        for v in ramp { p.append(RGB(v, 0, 0)) }
        for v in ramp { p.append(RGB(0, v, 0)) }
        for v in ramp { p.append(RGB(0, 0, v)) }
        for v in ramp { p.append(RGB(v, v, v)) }
        p.append(.black)
        return p
    }()
}
