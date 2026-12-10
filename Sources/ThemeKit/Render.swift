// Drawing with a theme: window frames, controls and icons, as pictures at the
// scheme's own size (1 scheme pixel = 1 pixel). The app scales them up.

public struct IRect: Equatable {
    public var x: Int, y: Int, w: Int, h: Int
    public init(_ x: Int, _ y: Int, _ w: Int, _ h: Int) { self.x = x; self.y = y; self.w = w; self.h = h }
    public var maxX: Int { x + w }
    public var maxY: Int { y + h }
    public func contains(_ px: Int, _ py: Int) -> Bool { px >= x && py >= y && px < maxX && py < maxY }
}

/// Where things are in a drawn window frame.
public struct FrameLayout {
    public var width: Int
    public var height: Int
    /// The window's content area.
    public var content: IRect
    /// The space the title can use; centre the text in it.
    public var title: IRect
    public var titleColor: RGB
    /// The title bar: dragging here moves the window.
    public var titleBar: IRect
    public var closeBox: IRect?
    public var zoomBox: IRect?
    public var collapseBox: IRect?
}

extension Theme {
    // MARK: window frames

    /// Pixels the frame adds around the content: left, top, right, bottom.
    public func frameInsets(_ kind: WindowKind = .document) -> (left: Int, top: Int, right: Int, bottom: Int) {
        if isLayoutScheme, let layout = layouts[-14336], let img = cicn(-14335) ?? cicn(-14336) {
            let c = layout.content
            return (c.left, c.top, img.width - c.right, img.height - c.bottom)
        }
        let bar = classicTitleBarHeight(kind)
        return (1, bar + 2, 1, 1)
    }

    /// Draws a window frame around content of `contentWidth` x `contentHeight`.
    /// `titleWidth` is the width of the title text in pixels.
    public func frame(_ kind: WindowKind = .document, contentWidth cw: Int, contentHeight ch: Int,
                      active: Bool, titleWidth: Int, collapsed: Bool = false) -> (Bitmap, FrameLayout) {
        if isLayoutScheme, let layout = layouts[-14336],
           let img = active ? (cicn(-14335) ?? cicn(-14336)) : (cicn(-14336) ?? cicn(-14335)) {
            return layoutFrame(img, layout, cw, ch, active: active, titleWidth: titleWidth)
        }
        return classicFrame(kind, cw, ch, active: active, titleWidth: titleWidth, collapsed: collapsed)
    }

    // ---- Kaleidoscope 1: built around the pieces

    func classicIDs(_ kind: WindowKind) -> (activeBox: Int, inactiveBox: Int, stripes: Int, grow: Int, inactiveGrow: Int) {
        switch kind {
        case .document: return (-14332, -14336, -14331, -14330, -14334)
        case .dialog: return (-14326, -14328, -14325, -14330, -14334)
        case .alert: return (-14322, -14324, -14321, -14330, -14334)
        case .utility: return (-14316, -14320, -14314, -14313, -14317)
        }
    }

    func classicTitleBarHeight(_ kind: WindowKind) -> Int {
        let ids = classicIDs(kind)
        var h = kind == .utility ? 10 : 16
        for id in [ids.activeBox, ids.inactiveBox] { if let b = cicn(id) { h = max(h, b.height) } }
        if let s = cicn(ids.stripes) { h = max(h, s.height) }
        return min(h + 4, 40)
    }

    func classicFrame(_ kind: WindowKind, _ cw: Int, _ ch: Int, active: Bool, titleWidth: Int,
                      collapsed: Bool) -> (Bitmap, FrameLayout) {
        let ids = classicIDs(kind)
        let bar = classicTitleBarHeight(kind)
        let w = cw + 2
        let h = collapsed ? bar + 2 : ch + bar + 3
        let tc = titleColors(active: active)
        var img = Bitmap(width: w, height: h)

        img.fill(0, 0, w, h, tc.frame)                          // outline
        img.fill(1, 1, w - 2, bar, tc.background)               // title bar
        img.fill(1, 1, w - 2, 1, tc.light)                      // its bevel
        img.fill(1, 1, 1, bar, tc.light)
        img.fill(1, bar, w - 2, 1, tc.dark)
        img.fill(w - 2, 1, 1, bar, tc.dark)
        if !collapsed {
            img.fill(1, bar + 2, cw, ch, content)               // content
        }

        // racing stripes on an active window
        let stripes = cicn(ids.stripes) ?? ppat(ids.stripes)
        if active, let s = stripes {
            let sh = min(s.height, bar - 4)
            let sy = 1 + (bar - sh) / 2
            img.tile(s.height == sh ? s : s.crop(0, 0, s.width, sh), 4, sy, w - 8, sh, anchorX: 4, anchorY: sy)
        }

        // boxes: close at the left, collapse and zoom at the right
        let box = cicn(active ? ids.activeBox : ids.inactiveBox)
        let bs = box?.height ?? 11
        let by = 1 + (bar - bs) / 2
        func clearBehind(_ x: Int, _ wd: Int) { img.fill(x - 2, 2, wd + 4, bar - 2, tc.background) }
        var close: IRect?, zoom: IRect?, collapse: IRect?
        let closeX = 8
        clearBehind(closeX, bs)
        if let b = box {
            img.draw(b, at: closeX, by)
            close = IRect(closeX, by, b.width, b.height)
            if kind == .document {
                let zx = w - 8 - b.width
                let cx = zx - 4 - b.width
                clearBehind(cx, b.width * 2 + 4)
                let z = makeZoomBox(b, active: active, tc: tc)
                let c = makeCollapseBox(b, active: active, tc: tc)
                img.draw(c, at: cx, by)
                img.draw(z, at: zx, by)
                zoom = IRect(zx, by, b.width, b.height)
                collapse = IRect(cx, by, b.width, b.height)
            }
        }

        // a clear patch for the title, centred
        let leftLimit = closeX + bs + 6
        let rightLimit = (collapse?.x ?? (w - 8)) - 6
        let avail = max(0, rightLimit - leftLimit)
        let tw = min(titleWidth + 12, avail)
        var tx = (w - tw) / 2
        tx = max(leftLimit, min(tx, rightLimit - tw))
        if titleWidth > 0 { img.fill(tx, 2, tw, bar - 2, tc.background) }

        if !collapsed {
            img.fill(1, bar + 1, w - 2, 1, tc.frame)            // line under the title bar
        }

        let layout = FrameLayout(
            width: w, height: h,
            content: IRect(1, bar + 2, cw, collapsed ? 0 : ch),
            title: IRect(tx, 1, tw, bar),
            titleColor: tc.text,
            titleBar: IRect(1, 1, w - 2, bar),
            closeBox: close, zoomBox: zoom, collapseBox: collapse)
        return (img, layout)
    }

    /// Kaleidoscope 1 schemes have one box picture; the zoom box is that box
    /// with a smaller box drawn inside.
    func makeZoomBox(_ box: Bitmap, active: Bool, tc: TitleColors) -> Bitmap {
        var z = blankBox(box)
        guard active else { return z }
        let n = box.width
        let ink = glyphInk(box, tc)
        z.frameRect(3, 3, n - 6, n - 6, ink)
        z.frameRect(3, 3, (n - 6) / 2 + 1, (n - 6) / 2 + 1, ink)
        return z
    }

    func makeCollapseBox(_ box: Bitmap, active: Bool, tc: TitleColors) -> Bitmap {
        var c = blankBox(box)
        guard active else { return c }
        let n = box.width
        let ink = glyphInk(box, tc)
        c.frameRect(3, n / 2 - 2, n - 6, 4, ink)
        return c
    }

    /// The box picture with its middle cleared to the box's face colour.
    func blankBox(_ box: Bitmap) -> Bitmap {
        var b = box
        let n = min(box.width, box.height)
        guard n >= 8 else { return b }
        // the face: the most common colour two pixels in from the left edge
        var counts: [UInt32: Int] = [:]
        for y in 2..<(box.height - 2) { counts[box[2, y], default: 0] += 1 }
        let face = counts.max { $0.value < $1.value }?.key ?? RGB.white.argb
        for y in 3..<(box.height - 3) { for x in 3..<(box.width - 3) { b[x, y] = face } }
        return b
    }

    func glyphInk(_ box: Bitmap, _ tc: TitleColors) -> RGB {
        // the darkest colour inside the box draws its glyph
        var best = tc.frame, lum = 999
        for y in 3..<max(3, box.height - 3) {
            for x in 3..<max(3, box.width - 3) {
                if let c = box.color(x, y), c.luma < lum { lum = c.luma; best = c }
            }
        }
        return best
    }

    // ---- Kaleidoscope 2: the picture of a window, stretched by its layout

    struct Seg { var start: Int, length: Int, kind: Int, target = 0 }   // kind: 0 fixed, 1 tiled, 2 title

    static func segments(_ list: [(part: Int, end: Int)], size: Int) -> (segs: [Seg], stretches: Bool) {
        var segs: [Seg] = []
        var stretches = false
        var start = 0
        for e in list {
            let end = min(e.end, size)
            guard end > start, segs.count < 60 else { continue }
            var kind = 0
            if e.part == 5 { kind = 2; stretches = true }
            else if e.part == 8 || e.part >= 11 { kind = 1; stretches = true }
            segs.append(Seg(start: start, length: end - start, kind: kind))
            start = end
        }
        if start < size { segs.append(Seg(start: start, length: size - start, kind: 0)) }
        return (segs, stretches)
    }

    static func segments3(_ a: Int, _ b: Int, size: Int) -> [Seg] {
        var a = a, b = min(b, size)
        if a >= b { a = size / 2; b = a + 1 }
        return [Seg(start: 0, length: a, kind: 0), Seg(start: a, length: b - a, kind: 1),
                Seg(start: b, length: size - b, kind: 0)]
    }

    /// Target position -> source position. Returns where the title piece went.
    static func mapSegments(_ segsIn: [Seg], target: Int, titleRoom: Int) -> (map: [Int], titleX: Int, titleW: Int) {
        var segs = segsIn
        let fixed = segs.filter { $0.kind == 0 }.reduce(0) { $0 + $1.length }
        let tiled = segs.filter { $0.kind == 1 }.reduce(0) { $0 + $1.length }
        var room = target - fixed
        if let t = segs.firstIndex(where: { $0.kind == 2 }) {
            var tw = max(segs[t].length, titleRoom)
            tw = max(0, min(tw, room))
            if tiled == 0 { tw = max(0, room) }
            segs[t].target = tw
            room -= tw
        }
        room = max(0, room)
        var given = 0, lastTile = -1
        for i in segs.indices {
            switch segs[i].kind {
            case 0: segs[i].target = segs[i].length
            case 1 where tiled > 0:
                segs[i].target = segs[i].length * room / tiled
                given += segs[i].target
                lastTile = i
            default: break
            }
        }
        if lastTile >= 0 { segs[lastTile].target += room - given }
        var map = [Int](repeating: 0, count: target)
        var t = 0, last = 0, titleX = 0, titleW = 0
        for s in segs {
            if s.kind == 2 { titleX = t; titleW = s.target }
            for k in 0..<s.target where t < target {
                let src = s.kind == 0 ? min(k, s.length - 1) : k % max(1, s.length)
                last = s.start + src
                map[t] = last
                t += 1
            }
        }
        while t < target { map[t] = last; t += 1 }
        return (map, titleX, titleW)
    }

    func layoutFrame(_ img: Bitmap, _ layout: WindowLayout, _ cw: Int, _ ch: Int, active: Bool,
                     titleWidth: Int) -> (Bitmap, FrameLayout) {
        let c = layout.content
        let ow = img.width - (c.right - c.left) + cw
        let oh = img.height - (c.bottom - c.top) + ch
        var (rowSegs, rowsStretch) = Theme.segments(layout.leftList, size: img.height)
        if !rowsStretch { rowSegs = Theme.segments3(c.top, c.bottom, size: img.height) }
        let rows = Theme.mapSegments(rowSegs, target: oh, titleRoom: 0).map
        let mid = Theme.mapSegments(Theme.segments3(c.left, c.right, size: img.width), target: ow, titleRoom: 0).map
        var (botSegs, botStretch) = Theme.segments(layout.bottomList, size: img.width)
        if !botStretch { botSegs = Theme.segments3(c.left, c.right, size: img.width) }
        let bot = Theme.mapSegments(botSegs, target: ow, titleRoom: 0).map
        var (topSegs, topStretch) = Theme.segments(layout.topList, size: img.width)
        if !topStretch { topSegs = Theme.segments3(c.left, c.right, size: img.width) }
        let top = Theme.mapSegments(topSegs, target: ow, titleRoom: titleWidth + 16)

        var out = Bitmap(width: ow, height: oh)
        for ty in 0..<oh {
            let sy = rows[ty]
            let cols = sy < c.top ? top.map : (sy >= c.bottom ? bot : mid)
            for tx in 0..<ow {
                let p = img[cols[tx], sy]
                if p >> 24 != 0 { out[tx, ty] = p }
            }
        }
        let contentRect = IRect(c.left, c.top, cw, ch)
        out.fill(contentRect.x, contentRect.y, cw, ch, content)

        let titleRow: IRect
        if let t = layout.title {
            titleRow = IRect(0, t.top, ow, t.bottom - t.top)
        } else {
            titleRow = IRect(0, 0, ow, c.top)
        }
        let title: IRect
        if top.titleW > 0 {
            title = IRect(top.titleX, titleRow.y, top.titleW, titleRow.h)
        } else {
            title = IRect(60, titleRow.y, max(0, ow - 120), titleRow.h)
        }
        let bg = out.color(title.x + title.w / 2, title.y + title.h / 2) ?? content
        let tcol = bg.luma < 128 ? RGB.white : RGB.black
        let layoutOut = FrameLayout(
            width: ow, height: oh, content: contentRect, title: title,
            titleColor: active ? tcol : tcol.mix(bg, 110),
            titleBar: IRect(0, 0, ow, c.top), closeBox: nil, zoomBox: nil, collapseBox: nil)
        return (out, layoutOut)
    }
}
