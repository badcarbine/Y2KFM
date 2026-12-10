// An RGBA picture, 0xAARRGGBB per pixel, with the few drawing operations the
// theme needs. Scheme pieces are pixel art, so nothing here smooths.

public struct RGB: Equatable, Hashable {
    public var r: UInt8, g: UInt8, b: UInt8
    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) { self.r = r; self.g = g; self.b = b }
    public init(hex: UInt32) {
        self.init(UInt8(hex >> 16 & 0xFF), UInt8(hex >> 8 & 0xFF), UInt8(hex & 0xFF))
    }
    public var argb: UInt32 { 0xFF00_0000 | UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b) }
    /// Perceived brightness, 0-255.
    public var luma: Int { (Int(r) * 299 + Int(g) * 587 + Int(b) * 114) / 1000 }
    /// t = 0 gives self, 255 gives other.
    public func mix(_ other: RGB, _ t: Int) -> RGB {
        func m(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Int(a) * (255 - t) + Int(b) * t) / 255) }
        return RGB(m(r, other.r), m(g, other.g), m(b, other.b))
    }
    public static let black = RGB(0, 0, 0)
    public static let white = RGB(255, 255, 255)
}

public struct Bitmap {
    public let width: Int
    public let height: Int
    public var pixels: [UInt32]

    public init(width: Int, height: Int, fill: UInt32 = 0) {
        self.width = max(0, width)
        self.height = max(0, height)
        pixels = [UInt32](repeating: fill, count: self.width * self.height)
    }

    @inline(__always) public subscript(x: Int, y: Int) -> UInt32 {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    @inline(__always) public func opaque(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height && self[x, y] >> 24 != 0
    }

    /// The colour at (x, y), or nil where it is see-through or outside.
    public func color(_ x: Int, _ y: Int) -> RGB? {
        guard opaque(x, y) else { return nil }
        return RGB(hex: self[x, y])
    }

    /// Average of the visible pixels.
    public var average: RGB? {
        var r = 0, g = 0, b = 0, n = 0
        for p in pixels where p >> 24 != 0 {
            r += Int(p >> 16 & 0xFF); g += Int(p >> 8 & 0xFF); b += Int(p & 0xFF); n += 1
        }
        guard n > 0 else { return nil }
        return RGB(UInt8(r / n), UInt8(g / n), UInt8(b / n))
    }

    public mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: RGB) {
        let x0 = max(0, x), y0 = max(0, y)
        let x1 = min(width, x + w), y1 = min(height, y + h)
        guard x0 < x1, y0 < y1 else { return }
        let v = c.argb
        for yy in y0..<y1 {
            let row = yy * width
            for xx in x0..<x1 { pixels[row + xx] = v }
        }
    }

    public mutating func frameRect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: RGB) {
        fill(x, y, w, 1, c)
        fill(x, y + h - 1, w, 1, c)
        fill(x, y, 1, h, c)
        fill(x + w - 1, y, 1, h, c)
    }

    /// Draws `img` with its top-left corner at (x, y); see-through pixels are
    /// skipped.
    public mutating func draw(_ img: Bitmap, at x: Int, _ y: Int) {
        for sy in 0..<img.height {
            let ty = y + sy
            guard ty >= 0 && ty < height else { continue }
            for sx in 0..<img.width {
                let tx = x + sx
                guard tx >= 0 && tx < width else { continue }
                let p = img[sx, sy]
                if p >> 24 != 0 { self[tx, ty] = p }
            }
        }
    }

    /// Tiles `img` over a rectangle, the pattern anchored at (ax, ay).
    public mutating func tile(_ img: Bitmap, _ x: Int, _ y: Int, _ w: Int, _ h: Int,
                              anchorX ax: Int = 0, anchorY ay: Int = 0) {
        guard img.width > 0, img.height > 0 else { return }
        let x0 = max(0, x), y0 = max(0, y)
        let x1 = min(width, x + w), y1 = min(height, y + h)
        guard x0 < x1, y0 < y1 else { return }
        for ty in y0..<y1 {
            let sy = ((ty - ay) % img.height + img.height) % img.height
            for tx in x0..<x1 {
                let sx = ((tx - ax) % img.width + img.width) % img.width
                let p = img[sx, sy]
                if p >> 24 != 0 { self[tx, ty] = p }
            }
        }
    }

    /// Part of the picture as a new one.
    public func crop(_ x: Int, _ y: Int, _ w: Int, _ h: Int) -> Bitmap {
        var out = Bitmap(width: w, height: h)
        for yy in 0..<out.height {
            for xx in 0..<out.width where x + xx >= 0 && y + yy >= 0 && x + xx < width && y + yy < height {
                out[xx, yy] = self[x + xx, y + yy]
            }
        }
        return out
    }

    /// Stretches the picture to w x h, keeping `corner` columns and rows at
    /// each side as they are and repeating the middle ("nine-slice").
    public func stretched(_ w: Int, _ h: Int, corner: Int, solid: Bool = false) -> Bitmap {
        stretched(w, h, left: corner, right: corner, top: corner, bottom: corner, solid: solid)
    }

    /// `solid`: fill the middle from the single column/row just inside the
    /// fixed edges instead of repeating the whole middle. Kaleidoscope control
    /// pieces mark their text colour with a dash in the middle, which must not
    /// be repeated.
    public func stretched(_ w: Int, _ h: Int, left: Int, right: Int, top: Int, bottom: Int,
                          solid: Bool = false) -> Bitmap {
        var out = Bitmap(width: w, height: h)
        guard width > 0, height > 0 else { return out }
        let cols = Bitmap.map(target: w, source: width, start: left, end: right, solid: solid)
        let rows = Bitmap.map(target: h, source: height, start: top, end: bottom, solid: solid)
        for y in 0..<h {
            let sy = rows[y]
            for x in 0..<w { out[x, y] = self[cols[x], sy] }
        }
        return out
    }

    /// Target position -> source position: `start` and `end` pixels fixed at
    /// each end, the middle repeated.
    static func map(target: Int, source: Int, start: Int, end: Int, solid: Bool = false) -> [Int] {
        if target == source { return Array(0..<target) }
        var s = max(0, min(start, source)), e = max(0, min(end, source - s))
        if s + e >= source { s = source / 2; e = source - s - 1 }
        // the fixed ends must fit in the target too
        if s + e > target {
            let k = Double(target) / Double(max(1, s + e))
            s = Int(Double(s) * k); e = target - s
        }
        let mid = solid ? 1 : max(1, source - s - e)
        var m = [Int](repeating: 0, count: target)
        for t in 0..<target {
            if t < s { m[t] = t }
            else if t >= target - e { m[t] = source - (target - t) }
            else { m[t] = s + (t - s) % mid }
        }
        return m
    }

    /// Scaled by a whole or fractional factor. Nearest neighbour keeps pixel
    /// art crisp; smooth averages for in-between sizes.
    public func scaled(by f: Double, smooth: Bool = false) -> Bitmap {
        let w = max(1, Int((Double(width) * f).rounded()))
        let h = max(1, Int((Double(height) * f).rounded()))
        var out = Bitmap(width: w, height: h)
        guard width > 0, height > 0 else { return out }
        if !smooth {
            for y in 0..<h {
                let sy = min(height - 1, Int(Double(y) / f))
                for x in 0..<w { out[x, y] = self[min(width - 1, Int(Double(x) / f)), sy] }
            }
            return out
        }
        for y in 0..<h {
            let fy = max(0, (Double(y) + 0.5) / f - 0.5)
            let y0 = min(height - 1, Int(fy)), y1 = min(height - 1, y0 + 1)
            let wy = fy - Double(y0)
            for x in 0..<w {
                let fx = max(0, (Double(x) + 0.5) / f - 0.5)
                let x0 = min(width - 1, Int(fx)), x1 = min(width - 1, x0 + 1)
                let wx = fx - Double(x0)
                var acc = [0.0, 0.0, 0.0, 0.0]
                for (px, wgt) in [(self[x0, y0], (1 - wx) * (1 - wy)), (self[x1, y0], wx * (1 - wy)),
                                  (self[x0, y1], (1 - wx) * wy), (self[x1, y1], wx * wy)] {
                    let a = Double(px >> 24) / 255
                    acc[0] += a * wgt
                    acc[1] += Double(px >> 16 & 0xFF) * a * wgt
                    acc[2] += Double(px >> 8 & 0xFF) * a * wgt
                    acc[3] += Double(px & 0xFF) * a * wgt
                }
                if acc[0] > 0.001 {
                    let a = UInt32(min(255, acc[0] * 255 + 0.5))
                    let r = UInt32(min(255, acc[1] / acc[0] + 0.5))
                    let g = UInt32(min(255, acc[2] / acc[0] + 0.5))
                    let b = UInt32(min(255, acc[3] / acc[0] + 0.5))
                    out[x, y] = a << 24 | r << 16 | g << 8 | b
                }
            }
        }
        return out
    }
}
