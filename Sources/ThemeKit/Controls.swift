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
        // the scheme marks it with a dash in the middle of the button piece
        let id = state == .pressed ? -10238 : (state == .disabled ? -10240 : -10239)
        if let p = cicn(id), let c = p.color(p.width / 2, p.height / 2) { return c }
        return state == .disabled ? RGB(0x88, 0x88, 0x88) : (state == .pressed ? .white : .black)
    }

    // MARK: scroll bar

    /// A scroll bar `length` pixels long. thumb: (start, length) along the
    /// track, nil when everything is in view. pressedPart: 0 none, 1 first
    /// arrow, 2 second arrow, 3 thumb.
    public func scrollBar(vertical: Bool, length: Int, thumb: (start: Int, length: Int)?,
                          active: Bool = true, pressedPart: Int = 0) -> Bitmap {
        let t = 16
        var out = vertical ? Bitmap(width: t, height: length) : Bitmap(width: length, height: t)
        let tc = titleColors(active: true)
        let enabled = active && thumb != nil
        // the track
        let trackPat = ppat(vertical ? -8278 : -8286)
        let empty = cicn(vertical ? -8279 : -8287)
        let disabled = cicn(vertical ? -8280 : -8288)
        if !enabled, let d = active ? empty : disabled {
            let s = d.stretched(vertical ? t : length, vertical ? length : t, corner: 2)
            out.draw(s, at: 0, 0)
        } else if let p = trackPat {
            out.tile(p, 0, 0, out.width, out.height)
            out.frameRect(0, 0, out.width, out.height, tc.frame)
        } else {
            out.fill(0, 0, out.width, out.height, content.mix(.black, 40))
            out.frameRect(0, 0, out.width, out.height, tc.frame)
        }
        // the arrows
        func arrowBox(_ pressed: Bool) -> Bitmap? {
            if !enabled { return nil }
            return cicn(vertical ? (pressed ? -8277 : -8278) : (pressed ? -8285 : -8286))
        }
        for (i, pos) in [0, length - t].enumerated() {
            let pressed = pressedPart == i + 1
            let x = vertical ? 0 : pos, y = vertical ? pos : 0
            if let b = arrowBox(pressed) {
                out.draw(b.width == t && b.height == t ? b : b.stretched(t, t, corner: 3), at: x, y)
            } else {
                out.fill(x, y, t, t, content)
                out.frameRect(x, y, t, t, tc.frame)
            }
            let ink = enabled ? (pressed ? RGB.white : RGB.black) : RGB(0x99, 0x99, 0x99)
            drawArrow(&out, x: x, y: y, size: t, direction: vertical ? (i == 0 ? 0 : 1) : (i == 0 ? 2 : 3), ink)
        }
        // the thumb
        if enabled, let th = thumb {
            let trackLen = length - 2 * t
            let tl = max(16, min(th.length, trackLen))
            let ts = max(0, min(th.start, trackLen - tl))
            let pressed = pressedPart == 3
            var piece: Bitmap?
            if let base = accent?.thumbBaseID {
                piece = cicn(base + (vertical ? 0 : 2) + (pressed ? 1 : 0))
            }
            let w = vertical ? t : tl, h = vertical ? tl : t
            let x = vertical ? 0 : t + ts, y = vertical ? t + ts : 0
            if let p = piece {
                out.draw(p.stretched(w, h, corner: 4), at: x, y)
            } else {
                out.fill(x, y, w, h, selection.mix(.white, pressed ? 40 : 100))
                out.frameRect(x, y, w, h, tc.frame)
            }
        }
        return out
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
        let track = cicn(-10224)
        if let t = track {
            // fill the middle from the piece's centre column
            let mid = t.width / 2
            out.draw(t.stretched(w, h, left: mid, right: t.width - mid - 1, top: 3, bottom: 3, solid: true), at: 0, 0)
        } else {
            let tc = titleColors(active: true)
            out.fill(0, 0, w, h, content)
            out.frameRect(0, 0, w, h, tc.frame)
        }
        if let v = value {
            let fw = max(6, Int(Double(w) * min(1, max(0, v))))
            if let id = accent?.progressID, let fill = cicn(id) {
                out.draw(fill.stretched(fw, h, corner: 3), at: 0, 0)
            } else {
                out.fill(1, 1, fw - 2, h - 2, selection)
            }
        } else if let id = accent?.patternID, let pat = ppat(id) {
            out.tile(pat, 1, 1, w - 2, h - 2, anchorX: phase, anchorY: 1)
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

    // MARK: check box and radio button

    public func checkBox(checked: Bool, state: ControlState = .normal) -> Bitmap {
        var out = Bitmap(width: 12, height: 12)
        let tc = titleColors(active: true)
        let ink = state == .disabled ? RGB(0x99, 0x99, 0x99) : tc.frame
        out.fill(0, 0, 12, 12, ink)
        out.fill(1, 1, 10, 10, state == .pressed ? tc.dark.mix(.white, 140) : .white)
        out.fill(1, 1, 10, 1, state == .pressed ? tc.dark : tc.light.mix(.black, 20))
        if checked {
            for i in 0..<6 {
                out.fill(3 + i, 3 + i, 1, 1, ink); out.fill(8 - i, 3 + i, 1, 1, ink)
                out.fill(4 + i, 3 + i, 1, 1, ink); out.fill(7 - i, 3 + i, 1, 1, ink)
            }
        }
        return out
    }

    public func radioButton(on: Bool, state: ControlState = .normal) -> Bitmap {
        var out = Bitmap(width: 12, height: 12)
        let tc = titleColors(active: true)
        let ink = state == .disabled ? RGB(0x99, 0x99, 0x99) : tc.frame
        let rows: [(Int, Int)] = [(4, 4), (2, 8), (1, 10), (1, 10), (0, 12), (0, 12), (0, 12), (0, 12), (1, 10), (1, 10), (2, 8), (4, 4)]
        for (y, r) in rows.enumerated() { out.fill(r.0, y, r.1, 1, ink) }
        for (y, r) in rows.enumerated() where r.1 > 2 && y > 0 && y < 11 {
            out.fill(r.0 + 1, y, r.1 - 2, 1, state == .pressed ? tc.dark.mix(.white, 140) : .white)
        }
        if on { out.fill(4, 3, 4, 6, ink); out.fill(3, 4, 6, 4, ink) }
        return out
    }

    // MARK: grow box, menus

    public func growBox(active: Bool) -> Bitmap? {
        cicn(active ? -14330 : -14334)
    }

    /// Colours of a pull-down or pop-up menu.
    public var menuColors: (background: RGB, text: RGB, highlight: RGB, highlightText: RGB, disabled: RGB) {
        let bg = cicn(-12272)?.color(0, 0) ?? cicn(-12288)?.average ?? RGB(0xDD, 0xDD, 0xDD)
        let tx: RGB = bg.luma < 128 ? .white : .black
        return (bg, tx, selection, selectionText, tx.mix(bg, 130))
    }
}
