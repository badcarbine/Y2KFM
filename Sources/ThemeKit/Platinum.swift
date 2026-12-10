// Kaleidoscope 1 windows. These schemes don't contain pictures of windows:
// Kaleidoscope drew Mac OS 8's "Platinum" window, coloured from small sample
// tiles in the scheme ('cicn' -14332 and friends: a 16x16 corner of a frame
// with a close box in it), and used the scheme's own small icons ('ics8')
// for the close, zoom and collapse boxes and its racing stripes.

struct PlatinumGeometry {
    let left: Int, top: Int, right: Int, bottom: Int
    /// Distance of the content well from the outer edge.
    let well: Int
    let boxInset: Int
    let utility: Bool

    init(_ kind: WindowKind) {
        if kind == .utility {
            left = 4; top = 14; right = 4; bottom = 4; well = 2; boxInset = 2; utility = true
        } else {
            left = 6; top = 22; right = 6; bottom = 6; well = 4; boxInset = 4; utility = false
        }
    }
}

struct PlatinumColors {
    var outline: RGB, light: RGB, face: RGB, shadow: RGB, title: RGB

    static let fallbackActive = PlatinumColors(outline: RGB(0x44, 0x44, 0x44), light: RGB(0xEE, 0xEE, 0xEE),
                                               face: RGB(0xBB, 0xBB, 0xBB), shadow: RGB(0x77, 0x77, 0x77),
                                               title: RGB(0x22, 0x22, 0x22))
    static let fallbackInactive = PlatinumColors(outline: RGB(0xBB, 0xBB, 0xBB), light: RGB(0xDD, 0xDD, 0xDD),
                                                 face: RGB(0xDD, 0xDD, 0xDD), shadow: RGB(0xDD, 0xDD, 0xDD),
                                                 title: RGB(0x77, 0x77, 0x77))
}

extension Theme {
    /// The scheme's small icon ('ics8'/'ics4'/'ics#'), cut to its mask.
    public func ics(_ id: Int) -> Bitmap? {
        let key = "ics\(id)"
        if let b = images[key] { return b }
        guard let raw = QuickDraw.icon(fork, id: id, small: true) else { return nil }
        let b = raw.trimmed()
        images[key] = b
        return b
    }

    func platinumTileIDs(_ kind: WindowKind) -> (active: Int, inactive: Int, stripes: Int) {
        switch kind {
        case .document: return (-14332, -14336, -14331)
        case .dialog: return (-14326, -14328, -14325)
        case .alert: return (-14322, -14324, -14321)
        case .utility: return (-14316, -14320, -14314)
        }
    }

    func platinumColors(_ kind: WindowKind, active: Bool) -> PlatinumColors {
        let ids = platinumTileIDs(kind)
        guard let t = cicn(active ? ids.active : ids.inactive) ?? cicn(ids.active), t.width >= 8 else {
            return active ? .fallbackActive : .fallbackInactive
        }
        func c(_ x: Int, _ y: Int, _ d: RGB) -> RGB { t.color(x, y) ?? d }
        let fb: PlatinumColors = active ? .fallbackActive : .fallbackInactive
        var p = PlatinumColors(outline: c(0, 0, fb.outline), light: c(1, 1, fb.light), face: c(2, 2, fb.face),
                               shadow: c(t.width - 2, 2, fb.shadow), title: fb.title)
        if !active {
            // inactive tiles are flat: outline round a single face colour
            p.face = c(1, 1, fb.face); p.light = p.face; p.shadow = p.face
        }
        // the title colour is marked inside the tile, above the little box
        if kind != .utility {
            var best: RGB?, d = -1
            for x in 2..<(t.width - 2) {
                if let v = t.color(x, 3) {
                    let diff = abs(v.luma - p.face.luma)
                    if diff > d { d = diff; best = v }
                }
            }
            if let b = best, d > 40 { p.title = b }
        }
        return p
    }

    func platinumFrame(_ kind: WindowKind, _ cw: Int, _ ch: Int, active: Bool, titleWidth: Int,
                       collapsed: Bool) -> (Bitmap, FrameLayout) {
        let g = PlatinumGeometry(kind)
        let w = cw + g.left + g.right
        let h = collapsed ? g.top - g.well + 2 : ch + g.top + g.bottom
        let c = platinumColors(kind, active: active)
        let shadowColor = c.outline          // the shadow is the outline colour: dark when active, light when not
        var img = Bitmap(width: w + 1, height: h + 1)

        // drop shadow
        img.fill(w, 2, 1, h - 1, shadowColor)
        img.fill(2, h, w - 1, 1, shadowColor)
        // outline and face
        img.fill(0, 0, w, h, c.outline)
        img.fill(1, 1, w - 2, h - 2, c.face)
        if active {
            img.fill(1, 1, w - 3, 1, c.light)
            img.fill(1, 1, 1, h - 3, c.light)
            img.fill(w - 2, 2, 1, h - 3, c.shadow)
            img.fill(2, h - 2, w - 3, 1, c.shadow)
        }
        // the content well
        let wl = g.well
        if !collapsed {
            let wy = g.top - 2
            if active {
                img.fill(wl, wy, w - 2 * wl - 1, 1, c.shadow)          // top, outer
                img.fill(wl, wy, 1, h - wy - wl - 1, c.shadow)          // left, outer
                img.fill(w - wl - 1, wy + 1, 1, h - wy - wl - 1, c.light) // right, outer
                img.fill(wl + 1, h - wl - 1, w - 2 * wl - 1, 1, c.light)  // bottom, outer
            }
            img.frameRect(wl + 1, wy + 1, w - 2 * wl - 2, h - wy - wl - 2, c.outline)
            img.fill(g.left, g.top, cw, ch, kind == .document || kind == .utility ? content : dialogBackground)
        }

        // boxes
        var close: IRect?, zoom: IRect?, collapse: IRect?
        let barTop = g.utility ? 2 : 2, barBottom = g.top - (collapsed ? 2 : 3)
        let barH = barBottom - barTop + 1
        let hasBoxes = kind == .document || kind == .utility
        if active, hasBoxes {
            let base = g.utility ? -14320 : -14336
            if let b = ics(base) {
                img.draw(b, at: g.boxInset, g.boxInset)
                close = IRect(g.boxInset, g.boxInset, b.width, b.height)
            }
            if let b = ics(base + 1) {
                let x = w - g.boxInset - b.width
                img.draw(b, at: x, g.boxInset)
                collapse = IRect(x, g.boxInset, b.width, b.height)
            }
            if !g.utility, let b = ics(base + 2), let col = collapse {
                let x = col.x - 3 - b.width
                img.draw(b, at: x, g.boxInset)
                zoom = IRect(x, g.boxInset, b.width, b.height)
            }
        }

        // racing stripes, with a gap for the title
        let left = (close?.maxX ?? g.boxInset) + (close == nil ? 0 : (g.utility ? 1 : 4))
        let right = (zoom?.x ?? collapse?.x ?? (w - g.boxInset)) - (zoom == nil && collapse == nil ? 0 : (g.utility ? 1 : 4))
        var title = IRect(left, barTop, max(0, right - left), barH)
        if titleWidth > 0, !g.utility {
            let tw = min(titleWidth + 12, max(0, right - left))
            title = IRect(max(left, min((w - tw) / 2, right - tw)), barTop, tw, barH)
        }
        if active, let s = cicn(platinumTileIDs(kind).stripes) ?? ppat(platinumTileIDs(kind).stripes) {
            if g.utility {
                // a small all-over pattern, lined up with the window
                img.tile(s, left, g.boxInset, right - left, min(barH, s.height + 1), anchorX: 2, anchorY: 3)
            } else {
                let y = g.boxInset
                let segs = titleWidth > 0 ? [(left, title.x), (title.maxX, right)] : [(left, right)]
                for (a, b) in segs where b - a >= 6 {
                    img.draw(s.stretched(b - a, s.height, left: 2, right: 2, top: 0, bottom: 0), at: a, y)
                }
            }
        }

        let layout = FrameLayout(
            width: w + 1, height: h + 1,
            content: IRect(g.left, g.top, cw, collapsed ? 0 : ch),
            title: title, titleColor: c.title,
            titleBar: IRect(1, 1, w - 2, g.top - 3),
            closeBox: close, zoomBox: zoom, collapseBox: collapse, shadow: 1)
        return (img, layout)
    }

    /// A window box drawn pressed. which: 0 close, 1 collapse, 2 zoom.
    public func pressedWindowBox(_ which: Int, utility: Bool = false) -> Bitmap? {
        if isLayoutScheme { return layoutPressedBox(which) }
        return ics((utility ? -14317 : -14333) + which) ?? ics((utility ? -14320 : -14336) + which)
    }
}

extension Theme {
    /// Kaleidoscope 2 keeps the pressed boxes in one strip ('Pressed Widgets', cicn -14330):
    /// close, zoom and collapse side by side, each as wide as its box, top-aligned.
    /// `which`: 0 close, 1 collapse, 2 zoom.
    func layoutPressedBox(_ which: Int) -> Bitmap? {
        guard let strip = cicn(-14330), let l = layouts[-14336] else { return nil }
        func w(_ r: WindowLayout.Rect?) -> Int { r.map { $0.right - $0.left } ?? 0 }
        func h(_ r: WindowLayout.Rect?) -> Int { r.map { $0.bottom - $0.top } ?? 0 }
        let cw = w(l.closeBox), kw = w(l.collapseBox)
        let x: Int, width: Int, height: Int
        switch which {
        case 0: (x, width, height) = (0, cw, h(l.closeBox))
        case 1: (x, width, height) = (strip.width - kw, kw, h(l.collapseBox))
        default: (x, width, height) = (cw, strip.width - cw - kw, h(l.zoomBox))
        }
        guard width > 0, height > 0, x >= 0, x + width <= strip.width else { return nil }
        return strip.crop(x, 0, width, min(height, strip.height))
    }
}

extension Bitmap {
    /// Cut to the smallest rectangle holding every visible pixel.
    public func trimmed() -> Bitmap {
        var x0 = width, y0 = height, x1 = -1, y1 = -1
        for y in 0..<height {
            for x in 0..<width where self[x, y] >> 24 != 0 {
                x0 = Swift.min(x0, x); x1 = Swift.max(x1, x); y0 = Swift.min(y0, y); y1 = Swift.max(y1, y)
            }
        }
        guard x1 >= x0 else { return self }
        return crop(x0, y0, x1 - x0 + 1, y1 - y0 + 1)
    }
}
