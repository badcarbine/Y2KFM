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
    /// Pixels of drop shadow included at the right and bottom of the picture.
    public var shadow: Int = 0
}

extension Theme {
    // MARK: window frames

    /// Pixels the frame adds around the content: left, top, right, bottom.
    public func frameInsets(_ kind: WindowKind = .document) -> (left: Int, top: Int, right: Int, bottom: Int) {
        if isLayoutScheme, let layout = layouts[-14336], let img = cicn(-14335) ?? cicn(-14336) {
            let c = layout.content
            return (c.left, c.top, img.width - c.right, img.height - c.bottom)
        }
        let g = PlatinumGeometry(kind)
        return (g.left, g.top, g.right, g.bottom)
    }

    /// Draws a window frame around content of `contentWidth` x `contentHeight`.
    /// `titleWidth` is the width of the title text in pixels.
    public func frame(_ kind: WindowKind = .document, contentWidth cw: Int, contentHeight ch: Int,
                      active: Bool, titleWidth: Int, collapsed: Bool = false) -> (Bitmap, FrameLayout) {
        // a rolled-up window has its own picture and layout, where the scheme has them
        if isLayoutScheme, collapsed, let layout = layouts[-14332],
           let img = active ? (cicn(-14331) ?? cicn(-14332)) : (cicn(-14332) ?? cicn(-14331)) {
            return layoutFrame(img, layout, cw, 0, active: active, titleWidth: titleWidth)
        }
        if isLayoutScheme, let layout = layouts[-14336],
           let img = active ? (cicn(-14335) ?? cicn(-14336)) : (cicn(-14336) ?? cicn(-14335)) {
            return layoutFrame(img, layout, cw, collapsed ? 0 : ch, active: active, titleWidth: titleWidth)
        }
        return platinumFrame(kind, cw, ch, active: active, titleWidth: titleWidth, collapsed: collapsed)
    }

    // ---- Kaleidoscope 2: the picture of a window, stretched by its layout

    struct Seg { var start: Int, length: Int, kind: Int, target = 0, main = false }   // kind: 0 fixed, 1 tiled, 2 title

    static func segments(_ list: [(part: Int, end: Int)], size: Int,
                         title: (Int, Int)? = nil) -> (segs: [Seg], stretches: Bool) {
        var segs: [Seg] = []
        var stretches = false
        var start = 0
        for e in list {
            let end = min(e.end, size)
            guard end > start, segs.count < 60 else { continue }
            var kind = 0
            // the title is the segment under the layout's title rectangle
            // (part 5 in most schemes, but not all)
            let isTitle = title.map { start >= $0.0 && end <= $0.1 && end - start > 2 } ?? (e.part == 5)
            if isTitle && !segs.contains(where: { $0.kind == 2 }) { kind = 2; stretches = true }
            else if e.part == 8 || e.part >= 11 || e.part == 5 { kind = 1; stretches = true }
            segs.append(Seg(start: start, length: end - start, kind: kind, main: e.part == 8))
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
        // extra room goes to the main stretching parts (8) when there are any
        let hasMain = segs.contains { $0.kind == 1 && $0.main }
        for i in segs.indices where hasMain && segs[i].kind == 1 && !segs[i].main {
            segs[i].kind = 0
        }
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
        var (topSegs, topStretch) = Theme.segments(layout.topList, size: img.width,
                                                   title: layout.title.map { ($0.left, $0.right) })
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
        // the boxes, moved to where the stretching put them; inactive windows have none
        func place(_ r: WindowLayout.Rect?) -> IRect? {
            guard active, let r = r, r.top < c.top else { return nil }
            func find(_ map: [Int], _ a: Int, _ len: Int) -> Int? {
                guard len > 0, map.count >= len else { return nil }
                for t in 0...(map.count - len) where map[t] == a && map[t + len - 1] == a + len - 1 { return t }
                return nil
            }
            guard let x = find(top.map, r.left, r.right - r.left),
                  let y = find(rows, r.top, r.bottom - r.top) else { return nil }
            return IRect(x, y, r.right - r.left, r.bottom - r.top)
        }
        let layoutOut = FrameLayout(
            width: ow, height: oh, content: contentRect, title: title,
            titleColor: active ? tcol : tcol.mix(bg, 110),
            titleBar: IRect(0, 0, ow, c.top), closeBox: place(layout.closeBox),
            zoomBox: place(layout.zoomBox), collapseBox: place(layout.collapseBox))
        return (out, layoutOut)
    }
}
