// Controls drawn from a theme's pieces: push buttons, scroll bars, progress
// bars, pop-up buttons, list headers, check boxes, menus, the grow box.

extension Theme {
    // MARK: push button

    public func pushButton(width w: Int, height h: Int = 20, state: ControlState,
                           isDefault: Bool = false) -> Bitmap {
        let id: Int
        switch state {
        case .normal: id = -10239
        case .pressed: id = -10238
        case .disabled: id = -10240
        }
        var out = Bitmap(width: w, height: h)
        if let piece = cicn(id) ?? cicn(-10239) {
            let c = corner(id, default: min(6, (piece.width - 1) / 2))
            let inset = isDefault ? 3 : 0
            let b = piece.stretched(w - inset * 2, h - inset * 2,
                                    corner: min(c, (min(piece.width, piece.height) - 1) / 2), solid: true)
            if isDefault, let ring = cicn(-10231) ?? cicn(-10232) {
                out.draw(ring.stretched(w, h, corner: min(7, (ring.width - 1) / 2), solid: true), at: 0, 0)
            }
            out.draw(b, at: inset, inset)
        } else {
            let tc = titleColors(active: true)
            out.fill(0, 0, w, h, tc.frame)
            out.fill(1, 1, w - 2, h - 2, state == .pressed ? tc.dark : tc.background)
        }
        return out
    }

    /// Text colour on a push button.
    public func buttonTextColor(_ state: ControlState) -> RGB {
        let id = state == .pressed ? -10238 : (state == .disabled ? -10240 : -10239)
        if isLayoutScheme, let p = cicn(id) {
            // a picture of a button: light text on a dark face, dark on light
            let face = p.crop(3, 3, max(1, p.width - 6), max(1, p.height - 6)).average ?? .white
            let t: RGB = face.luma < 140 ? .white : .black
            return state == .disabled ? t.mix(face, 120) : t
        }
        // Kaleidoscope 1 marks it with a dash in the middle of the button piece
        if let p = cicn(id), let c = p.color(p.width / 2, p.height / 2) { return c }
        return state == .disabled ? RGB(0x88, 0x88, 0x88) : (state == .pressed ? .white : .black)
    }

    // MARK: scroll bar

    /// Where a scroll bar's parts are, along its length: the back and forward
    /// arrows, and the stretch the thumb travels. Platinum schemes put both
    /// arrows together at the end; Kaleidoscope 2 schemes put one at each end.
    public struct ScrollBarGeometry {
        public var back: Range<Int>
        public var forward: Range<Int>
        public var travel: Range<Int>
        public var thumbLength: Int
        public func thumbStart(_ fraction: Double) -> Int {
            let room = max(0, travel.count - thumbLength)
            return travel.lowerBound + Int((Double(room) * min(1, max(0, fraction))).rounded())
        }
    }

    public func scrollBarGeometry(vertical v: Bool, length: Int) -> ScrollBarGeometry {
        if let cap = layoutScrollCap(v) {
            let c = min(cap, length / 3)
            return ScrollBarGeometry(back: 0..<c, forward: (length - c)..<length,
                                     travel: c..<max(c, length - c), thumbLength: scrollThumbLength(vertical: v))
        }
        let a = length - 31
        return ScrollBarGeometry(back: a..<(a + 15), forward: (a + 15)..<length,
                                 travel: 0..<max(0, a + 1), thumbLength: scrollThumbLength(vertical: v))
    }

    /// Kaleidoscope 2: the length of the arrow at each end of the track picture, or nil
    /// for schemes drawn the Platinum way.
    func layoutScrollCap(_ v: Bool) -> Int? {
        guard isLayoutScheme, let track = cicn(v ? -8278 : -8286) else { return nil }
        let len = v ? track.height : track.width
        return len >= 33 ? 16 : max(1, len / 3)
    }

    /// Kaleidoscope 2 scroll bar: the track picture (arrows built in at both ends) with its
    /// middle repeated, the scheme's pattern behind any see-through middle, and the thumb.
    func layoutScrollBar(vertical v: Bool, length: Int, thumb: Double?, active: Bool, pressedPart: Int) -> Bitmap? {
        guard let cap = layoutScrollCap(v) else { return nil }
        let t = 16
        let scrollable = thumb != nil
        let id: Int = !active ? (v ? -8280 : -8288) : scrollable ? (v ? -8278 : -8286) : (v ? -8279 : -8287)
        guard let pic = cicn(id) ?? cicn(v ? -8278 : -8286) else { return nil }
        var out = v ? Bitmap(width: t, height: length) : Bitmap(width: length, height: t)
        let g = scrollBarGeometry(vertical: v, length: length)
        let picLen = v ? pic.height : pic.width
        // a picture too small to hold arrows (an inactive square) just stretches
        if picLen < 3 * min(cap, picLen) || picLen <= 16 {
            out.draw(pic.stretched(out.width, out.height, corner: 3, solid: true), at: 0, 0)
            return out
        }
        let c = g.back.count
        // the pattern behind the middle, where the scheme has one
        if let pat = ppat(id) ?? ppat(v ? -8278 : -8286) {
            for y in Swift.stride(from: 0, to: out.height, by: pat.height) {
                for x in Swift.stride(from: 0, to: out.width, by: pat.width) { out.draw(pat, at: x, y) }
            }
        }
        func copy(from src: Bitmap, _ s: Int, to d: Int) {
            for k in 0..<t {
                let p = v ? src[min(k, src.width - 1), s] : src[s, min(k, src.height - 1)]
                if p >> 24 != 0 { if v { out[k, d] = p } else { out[d, k] = p } }
            }
        }
        let midStart = cap, midLen = max(1, picLen - 2 * cap)
        for d in 0..<length {
            let s: Int
            if d < c { s = d }
            else if d >= length - c { s = picLen - (length - d) }
            else { s = midStart + (d - c) % midLen }
            copy(from: pic, s, to: d)
        }
        // a pressed arrow: that end from the pressed picture
        if active && scrollable && (pressedPart == 1 || pressedPart == 2), let pr = cicn(v ? -8277 : -8285) {
            let pl = v ? pr.height : pr.width
            for d in (pressedPart == 1 ? g.back : g.forward) {
                copy(from: pr, pressedPart == 1 ? d : pl - (length - d), to: d)
            }
        }
        if let f = thumb, active {
            let pressed = pressedPart == 3
            if let th = cicn(v ? (pressed ? -10207 : -10208) : (pressed ? -10205 : -10206)) ?? cicn(v ? -8272 : -8271) {
                let pos = g.thumbStart(f)
                out.draw(th, at: v ? 0 : pos, v ? pos : 0)
            }
        }
        return out
    }

    /// A Platinum scroll bar, 16 pixels thick and `length` long, its border
    /// lines included (place it so they overlap the window's). Both arrows sit
    /// together at the end, as in Mac OS 8. `thumb` is 0...1, or nil when
    /// everything is in view. `pressedPart`: 0 none, 1 back arrow, 2 forward
    /// arrow, 3 thumb.
    public func scrollBar(vertical v: Bool, length: Int, thumb: Double?,
                          active: Bool = true, pressedPart: Int = 0) -> Bitmap {
        if let k2 = layoutScrollBar(vertical: v, length: length, thumb: thumb, active: active, pressedPart: pressedPart) {
            return k2
        }
        let t = 16
        var out = v ? Bitmap(width: t, height: length) : Bitmap(width: length, height: t)
        func put(_ img: Bitmap, _ pos: Int) { out.draw(img, at: v ? 0 : pos, v ? pos : 0) }
        func piece(_ id: Int, _ len: Int) -> Bitmap? {
            guard let p = cicn(id) else { return nil }
            return p.stretched(v ? t : len, v ? len : t, corner: 3, solid: true)
        }
        if !active {
            if let p = piece(v ? -8280 : -8288, length) { put(p, 0) }
            return out
        }
        let arrowsAt = length - 31
        // the track
        let scrollable = thumb != nil
        if let p = piece(v ? (scrollable ? -8278 : -8279) : (scrollable ? -8286 : -8287), arrowsAt + 1) {
            put(p, 0)
        } else {
            let tc = titleColors(active: true)
            out.fill(0, 0, out.width, out.height, tc.background)
            out.frameRect(0, 0, out.width, out.height, tc.frame)
        }
        // the arrows: back then forward
        for i in 0..<2 {
            let dir = v ? i : 2 + i                   // up, down, left, right
            let pressed = pressedPart == i + 1
            let id = scrollable ? (pressed ? -10200 : -10204) + dir : -10208 + dir
            let pos = arrowsAt + i * 15
            if let a = ics(id) ?? ics(-10204 + dir) {
                put(a, pos)
            } else {
                let x = v ? 0 : pos, y = v ? pos : 0
                out.fill(x, y, t, t, RGB(0xBB, 0xBB, 0xBB)); out.frameRect(x, y, t, t, RGB(0x44, 0x44, 0x44))
                if scrollable { drawArrow(&out, x: x, y: y, size: t, direction: dir, RGB(0x44, 0x44, 0x44)) }
            }
        }
        // the thumb: a fixed-size square, as Mac OS 8 drew it
        if let pos = thumb {
            let pressed = pressedPart == 3
            var img: Bitmap?
            if let base = accent?.thumbBaseID { img = cicn(base + (v ? 0 : 2) + (pressed ? 1 : 0)) }
            if img == nil { img = cicn(v ? -8272 : -8271) }
            if let th = img {
                let size = v ? th.height : th.width
                let room = max(0, arrowsAt + 1 - size)
                put(th, Int((Double(room) * min(1, max(0, pos))).rounded()))
            }
        }
        return out
    }

    /// A slider's knob: the scroll bar's horizontal thumb, in the accent colour.
    public func sliderThumb() -> Bitmap? {
        if let base = accent?.thumbBaseID, let b = cicn(base + 2) { return b }
        return cicn(-8271)
    }

    /// The thumb's length along a scroll bar (it doesn't change with content).
    public func scrollThumbLength(vertical: Bool) -> Int {
        if isLayoutScheme, let th = cicn(vertical ? -10208 : -10206) ?? cicn(vertical ? -8272 : -8271) {
            return vertical ? th.height : th.width
        }
        guard let base = accent?.thumbBaseID, let th = cicn(base + (vertical ? 0 : 2)) else { return 16 }
        return vertical ? th.height : th.width
    }

    /// A small filled triangle. direction: 0 up, 1 down, 2 left, 3 right.
    func drawArrow(_ img: inout Bitmap, x: Int, y: Int, size: Int, direction: Int, _ c: RGB) {
        let cx = x + size / 2, cy = y + size / 2
        for i in 0..<4 {
            let half = i
            switch direction {
            case 0: img.fill(cx - half - 1, cy - 2 + i, half * 2 + 1, 1, c)
            case 1: img.fill(cx - half - 1, cy + 1 - i, half * 2 + 1, 1, c)
            case 2: img.fill(cx - 2 + i, cy - half - 1, 1, half * 2 + 1, c)
            default: img.fill(cx + 1 - i, cy - half - 1, 1, half * 2 + 1, c)
            }
        }
    }

    // MARK: progress bar

    /// A progress bar; value 0...1, nil for the moving "barber pole".
    public func progressBar(width w: Int, value: Double?, phase: Int = 0) -> Bitmap {
        let h = 14
        var out = Bitmap(width: w, height: h)
        if isLayoutScheme, let frame = cicn(-10080) {
            let c = corner(-10080, default: 2)
            out.draw(frame.stretched(w, h, corner: c), at: 0, 0)
            if let track = cicn(-10078) {
                out.draw(track.stretched(w - 4, h - 4, corner: corner(-10078, default: 2)), at: 2, 2)
            }
            if let v = value, let fill = cicn(-10079) {
                let fw = max(8, Int(Double(w - 4) * min(1, max(0, v))))
                out.draw(fill.stretched(fw, h - 4, corner: corner(-10079, default: 3)), at: 2, 2)
            }
            return out
        }
        // Kaleidoscope 1: both pieces are 12x14 pictures of a short bar. Two
        // columns of frame at each side; the fill has a 2-column cap at each
        // end; the track starts with a shadow (its columns 2-4) where the
        // fill stops. Middles are one repeated column.
        guard let track = cicn(-10224), track.width >= 12 else {
            let tc = titleColors(active: true)
            out.fill(0, 0, w, h, content)
            out.frameRect(0, 0, w, h, tc.frame)
            if let v = value { out.fill(1, 1, Int(Double(w - 2) * min(1, max(0, v))), h - 2, selection) }
            return out
        }
        let tw = track.width
        out.draw(track.stretched(w, h, left: 5, right: tw - 9, top: 0, bottom: 0, solid: true), at: 0, 0)
        let span = w - 4
        if let v = value {
            let fw = Int((Double(span) * min(1, max(0, v))).rounded())
            if fw > 0, let id = accent?.progressID, let fill = cicn(id), fill.width >= 12 {
                let body = fill.crop(2, 0, fill.width - 4, fill.height)
                var bar = body.stretched(max(fw, 4), h, left: 2, right: 2, top: 0, bottom: 0, solid: true)
                if fw < 4 { bar = bar.crop(0, 0, fw, h) }
                out.draw(bar, at: 2, 0)
                // the track's shadow edge right after the fill
                if fw < span {
                    let edge = track.crop(2, 0, min(3, span - fw), h)
                    out.draw(edge, at: 2 + fw, 0)
                }
            } else if fw > 0 {
                out.fill(2, 2, fw, h - 4, selection)
            }
        } else if let id = accent?.patternID, let pat = ppat(id) {
            out.tile(pat, 2, 2, span, h - 4, anchorX: phase, anchorY: 2)
        }
        return out
    }

    // MARK: pop-up button

    public func popupButton(width w: Int, state: ControlState) -> Bitmap {
        let id: Int
        switch state {
        case .normal: id = -8223
        case .pressed: id = -8222
        case .disabled: id = -8224
        }
        if let piece = cicn(id) {
            let arrow = min(piece.width - 4, 22)
            return piece.stretched(w, piece.height, left: 3, right: arrow, top: 3, bottom: 3, solid: true)
        }
        var out = pushButton(width: w, height: 18, state: state)
        drawArrow(&out, x: w - 18, y: 1, size: 16, direction: 1, .black)
        return out
    }

    /// Width of the arrow part on the right of a pop-up button.
    public var popupArrowWidth: Int { min((cicn(-8223)?.width ?? 26) - 4, 22) }

    /// Text colour on a pop-up button (marked by a dot in its left part).
    public func popupTextColor(_ state: ControlState) -> RGB {
        let id = state == .pressed ? -8222 : (state == .disabled ? -8224 : -8223)
        guard let p = cicn(id) else { return .black }
        var best: RGB?, lum = 999
        for x in 3..<max(3, p.width - popupArrowWidth) {
            for y in 3..<max(3, p.height - 3) {
                if let c = p.color(x, y), c.luma < lum { lum = c.luma; best = c }
            }
        }
        // a dot lighter than the face is the colour for a dark face
        if state == .pressed, let c = p.color(p.width - popupArrowWidth - 3, p.height / 2) { return c.luma < 128 ? .white : .black }
        return best ?? .black
    }

    // MARK: list header (Finder's column titles)

    public func listHeader(width w: Int, height h: Int = 18, selected: Bool = false) -> Bitmap {
        if let piece = cicn(selected ? -14311 : -14312) ?? cicn(-14312) {
            return piece.stretched(w, h, corner: 3, solid: true)
        }
        var out = Bitmap(width: w, height: h)
        let tc = titleColors(active: true)
        out.fill(0, 0, w, h, selected ? tc.dark.mix(.white, 120) : tc.background)
        out.fill(0, 0, w, 1, tc.light)
        out.fill(0, h - 1, w, 1, tc.frame)
        return out
    }

    // MARK: check box, radio button, disclosure triangle

    /// value: 0 off, 1 on, 2 mixed.
    public func checkBox(value: Int, state: ControlState = .normal) -> Bitmap {
        let group = state == .disabled ? -10240 : (state == .pressed ? -10232 : -10236)
        // Platinum's check box is crossed: the group is off, check, mixed, cross
        let index = value == 1 ? 3 : (value == 2 ? 2 : 0)
        if let b = ics(group + index) ?? ics(group + (value == 1 ? 1 : index)) { return b }
        let k2 = state == .disabled ? -9504 : (state == .pressed ? -9502 : -9503)
        if let b = cicn(k2 + 3 * min(value, 2)) { return b }
        return drawnCheckBox(value: value, state: state)
    }

    public func radioButton(value: Int, state: ControlState = .normal) -> Bitmap {
        let base = state == .disabled ? -10224 : (state == .pressed ? -10216 : -10220)
        if let b = ics(base + min(value, 2)) { return b }
        let k2 = state == .disabled ? -9492 : (state == .pressed ? -9490 : -9491)
        if let b = cicn(k2 + 3 * min(value, 2)) { return b }
        return drawnRadio(on: value == 1, state: state)
    }

    /// The Finder's list-view triangle: pointing right (closed) or down (open).
    public func disclosureTriangle(open: Bool, state: ControlState = .normal) -> Bitmap {
        if let b = ics(open ? -4034 : -4033) { return b }
        if let b = cicn(open ? (state == .pressed ? -10102 : -10103) : (state == .pressed ? -10110 : -10111)) { return b }
        var out = Bitmap(width: 9, height: 9)
        for k in 0..<5 {
            if open { out.fill(k, k, 9 - 2 * k, 1, RGB(0x44, 0x44, 0x44)) }
            else { out.fill(k, k, 1, 9 - 2 * k, RGB(0x44, 0x44, 0x44)) }
        }
        return out
    }

    func drawnCheckBox(value: Int, state: ControlState) -> Bitmap {
        var out = Bitmap(width: 12, height: 12)
        let ink = state == .disabled ? RGB(0x99, 0x99, 0x99) : RGB(0x22, 0x22, 0x22)
        out.fill(0, 0, 12, 12, ink)
        out.fill(1, 1, 10, 10, state == .pressed ? RGB(0x88, 0x88, 0x88) : RGB(0xDD, 0xDD, 0xDD))
        if value == 1 { for i in 2..<10 { out.fill(i, i, 1, 1, ink); out.fill(11 - i, i, 1, 1, ink) } }
        if value == 2 { out.fill(3, 5, 6, 2, ink) }
        return out
    }

    func drawnRadio(on: Bool, state: ControlState) -> Bitmap {
        var out = Bitmap(width: 12, height: 12)
        let ink = state == .disabled ? RGB(0x99, 0x99, 0x99) : RGB(0x22, 0x22, 0x22)
        let rows: [(Int, Int)] = [(4, 4), (2, 8), (1, 10), (1, 10), (0, 12), (0, 12), (0, 12), (0, 12), (1, 10), (1, 10), (2, 8), (4, 4)]
        for (y, r) in rows.enumerated() { out.fill(r.0, y, r.1, 1, ink) }
        for (y, r) in rows.enumerated() where r.1 > 2 && y > 0 && y < 11 {
            out.fill(r.0 + 1, y, r.1 - 2, 1, RGB(0xDD, 0xDD, 0xDD))
        }
        if on { out.fill(4, 3, 4, 6, ink); out.fill(3, 4, 6, 4, ink) }
        return out
    }

    // MARK: grow box, menus

    /// The grow box for the bottom-right corner, 16x16 with its top and left
    /// border lines: place it so they overlap the scroll bars'.
    public func growBox(active: Bool) -> Bitmap? {
        if isLayoutScheme { return cicn(active ? -14333 : -14334) }
        guard let g = cicn(active ? -14330 : -14334) else { return nil }
        return g.crop(0, 0, min(16, g.width), min(16, g.height))
    }

    /// Colours of a pull-down or pop-up menu.
    public var menuColors: (background: RGB, text: RGB, highlight: RGB, highlightText: RGB, disabled: RGB) {
        let bg = cicn(-12272)?.color(0, 0) ?? cicn(-12288)?.average ?? RGB(0xDD, 0xDD, 0xDD)
        let tx: RGB = bg.luma < 128 ? .white : .black
        return (bg, tx, selection, selectionText, tx.mix(bg, 130))
    }
}

extension Theme {
    /// A raised strip, like the Finder's "3 items, 2 GB available" bar or a
    /// list-view column title.
    public func placard(width w: Int, height h: Int, pressed: Bool = false, active: Bool = true) -> Bitmap {
        if isLayoutScheme, let p = cicn(pressed ? -9790 : -9791) {
            return p.stretched(w, h, corner: corner(pressed ? -9790 : -9791, default: 3), solid: true)
        }
        let c = platinumColors(.document, active: true)
        // in an inactive window the placard is flat, in the window's light face colour
        let flat = platinumColors(.document, active: false).face
        var out = Bitmap(width: w, height: h)
        if !active { out.fill(0, 0, w, h, flat); return out }
        // its highlight is a step darker than the window frame's
        out.fill(0, 0, w, h, pressed ? c.shadow : c.face)
        out.fill(0, 0, w, 1, pressed ? c.outline : flat)
        out.fill(0, 0, 1, h, pressed ? c.outline : flat)
        out.fill(w - 1, 1, 1, h - 1, pressed ? c.face : c.shadow)
        out.fill(1, h - 1, w - 1, 1, pressed ? c.face : c.shadow)
        return out
    }

    /// Colours inside a Platinum window: face, light, shadow and outline.
    public var chrome: (face: RGB, light: RGB, shadow: RGB, outline: RGB) {
        let c = platinumColors(.document, active: true)
        return (c.face, c.light, c.shadow, c.outline)
    }
}
