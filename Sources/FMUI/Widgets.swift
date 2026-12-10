import Foundation
import ThemeKit

/// A control inside a dialog's content, drawn from the theme's pieces.
open class Widget {
    public var frame: IRect
    public var enabled = true
    public var hidden = false
    var pressed = false
    var tracking = false

    public init(_ frame: IRect) { self.frame = frame }

    open func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {}
    open func hit(_ x: Int, _ y: Int) -> Bool { frame.contains(x, y) }
    /// Return true to follow the mouse until it's released.
    open func mouseDown(_ x: Int, _ y: Int, panel: DialogPanel) -> Bool {
        pressed = true; tracking = true; return true
    }
    open func mouseDragged(_ x: Int, _ y: Int, panel: DialogPanel) { pressed = hit(x, y) }
    open func mouseUp(_ x: Int, _ y: Int, panel: DialogPanel) {
        let fire = pressed && hit(x, y)
        pressed = false; tracking = false
        if fire { activate(panel) }
    }
    open func activate(_ panel: DialogPanel) {}

    var state: ControlState { !enabled ? .disabled : (pressed ? .pressed : .normal) }
}

public final class Label: Widget {
    public var text: String
    public var color: RGB?
    public var centered = false
    public init(_ text: String, _ frame: IRect, color: RGB? = nil) {
        self.text = text; self.color = color; super.init(frame)
    }
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        let ink = color ?? (enabled ? t.text : t.dimText)
        var y = frame.y
        for line in wrap(text, width: frame.w) {
            guard y + 12 <= frame.maxY else { break }
            c.text(line, in: IRect(frame.x, y, frame.w, 16), ink, centered: centered)
            y += 16
        }
    }
    public override func hit(_ x: Int, _ y: Int) -> Bool { false }
    /// Lines needed to show `text` in `width`.
    public static func height(_ text: String, width: Int) -> Int { wrap(text, width: width).count * 16 }
}

public final class Button: Widget {
    public var title: String
    public var isDefault = false
    public var isCancel = false
    public var action: () -> Void
    public init(_ title: String, _ frame: IRect, isDefault: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.isDefault = isDefault; self.action = action; super.init(frame)
    }
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        // the default button's ring sits outside its face
        let r = isDefault ? IRect(frame.x - 4, frame.y - 4, frame.w + 8, frame.h + 8) : frame
        let s: ControlState = active ? state : (enabled ? .normal : .disabled)
        c.draw(t.pushButton(width: r.w, height: r.h, state: s, isDefault: isDefault), at: r.x, r.y)
        c.text(title, in: IRect(frame.x + 4, frame.y + (frame.h - 16) / 2, frame.w - 8, 16), t.buttonTextColor(s), centered: true)
    }
    public override func activate(_ panel: DialogPanel) { action() }
    public static func width(_ title: String) -> Int { max(70, font.width(title) + 24) }
}

public final class CheckBox: Widget {
    public var title: String
    public var value: Bool
    public var action: (Bool) -> Void
    public init(_ title: String, _ frame: IRect, value: Bool, action: @escaping (Bool) -> Void) {
        self.title = title; self.value = value; self.action = action; super.init(frame)
    }
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        let b = t.checkBox(value: value ? 1 : 0, state: state)
        c.draw(b, at: frame.x, frame.y + (frame.h - b.height) / 2)
        c.text(title, in: IRect(frame.x + b.width + 6, frame.y, frame.w - b.width - 6, frame.h),
               enabled ? t.text : t.dimText)
    }
    public override func activate(_ panel: DialogPanel) { value.toggle(); action(value) }
}

public final class RadioButton: Widget {
    public var title: String
    public var value: Bool
    public var action: () -> Void
    public init(_ title: String, _ frame: IRect, value: Bool, action: @escaping () -> Void) {
        self.title = title; self.value = value; self.action = action; super.init(frame)
    }
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        let b = t.radioButton(value: value ? 1 : 0, state: state)
        c.draw(b, at: frame.x, frame.y + (frame.h - b.height) / 2)
        c.text(title, in: IRect(frame.x + b.width + 6, frame.y, frame.w - b.width - 6, frame.h),
               enabled ? t.text : t.dimText)
    }
    public override func activate(_ panel: DialogPanel) { action() }
}

/// A Platinum slider: a sunken groove and the theme's scroll-bar thumb.
public final class Slider: Widget {
    public var values: [Double]
    public var index: Int
    /// Text under some of the tick marks, by index.
    public var labels: [Int: String] = [:]
    public var action: (Int) -> Void
    public init(_ frame: IRect, values: [Double], index: Int, action: @escaping (Int) -> Void) {
        self.values = values; self.index = index; self.action = action; super.init(frame)
    }
    func thumb(_ t: Theme) -> Bitmap? { t.sliderThumb() }
    func thumbX(_ w: Int) -> Int {
        guard values.count > 1 else { return frame.x }
        return frame.x + (frame.w - w) * index / (values.count - 1)
    }
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        let ch = t.chrome
        let gy = frame.y + frame.h / 2 - 2
        c.fill(frame.x + 2, gy, frame.w - 4, 5, ch.face)
        c.fill(frame.x + 2, gy, frame.w - 4, 1, ch.shadow)
        c.fill(frame.x + 2, gy, 1, 5, ch.shadow)
        c.fill(frame.x + 2, gy + 4, frame.w - 4, 1, ch.light)
        c.fill(frame.x + frame.w - 3, gy, 1, 5, ch.light)
        c.fill(frame.x + 3, gy + 1, frame.w - 6, 3, ch.outline)
        // tick marks under the groove
        if values.count > 1 {
            let tw = thumb(t)?.width ?? 16
            for i in values.indices {
                let x = frame.x + tw / 2 + (frame.w - tw) * i / (values.count - 1)
                c.fill(x, frame.maxY - 3, 1, 3, ch.shadow)
                if let l = labels[i] {
                    let lw = font.width(l)
                    c.text(l, min(max(frame.x, x - lw / 2), frame.maxX - lw), frame.maxY, t.dimText)
                }
            }
        }
        if let th = thumb(t) {
            c.draw(enabled ? th : th.faded(toward: ch.face), at: thumbX(th.width), frame.y + frame.h / 2 - th.height / 2 - 2)
        }
    }
    func pick(_ x: Int, _ t: Theme) {
        guard values.count > 1 else { return }
        let tw = thumb(t)?.width ?? 16
        let f = Double(x - frame.x - tw / 2) / Double(max(1, frame.w - tw))
        let i = min(values.count - 1, max(0, Int((f * Double(values.count - 1)).rounded())))
        if i != index { index = i; action(i) }
    }
    public override func mouseDown(_ x: Int, _ y: Int, panel: DialogPanel) -> Bool {
        tracking = true; pick(x, panel.desk.theme); return true
    }
    public override func mouseDragged(_ x: Int, _ y: Int, panel: DialogPanel) { pick(x, panel.desk.theme) }
    public override func mouseUp(_ x: Int, _ y: Int, panel: DialogPanel) { tracking = false }
}

/// A pop-up button: shows the chosen item and opens a menu of the others.
public final class PopupButton: Widget {
    public var items: [MenuItem]
    public var selected: Int
    public init(_ frame: IRect, items: [MenuItem], selected: Int) {
        self.items = items; self.selected = selected; super.init(frame)
    }
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        c.draw(t.popupButton(width: frame.w, state: state), at: frame.x, frame.y)
        let tx = frame.x + 8
        var x = tx
        if items.indices.contains(selected), let sw = items[selected].swatch {
            c.fill(x, frame.y + 4, 12, 11, .black); c.fill(x + 1, frame.y + 5, 10, 9, sw); x += 17
        }
        let title = items.indices.contains(selected) ? items[selected].title : ""
        c.text(title, in: IRect(x, frame.y + 1, frame.w - (x - frame.x) - t.popupArrowWidth - 4, 16), t.popupTextColor(state))
    }
    public override func mouseDown(_ x: Int, _ y: Int, panel: DialogPanel) -> Bool {
        guard enabled, !items.isEmpty else { return false }
        pressed = true
        panel.redraw()
        let (wx, wy) = panel.fromContent(frame.x, frame.maxY - 1)
        let menu = MenuPanel(desk: panel.desk, items: items, checked: selected) { [weak self, weak panel] _ in
            self?.pressed = false
            panel?.redraw()
        }
        menu.minWidth = frame.w
        panel.desk.popUp(menu, from: panel, x: wx, y: wy)
        return false
    }
}

/// A list of names in a sunken box, one selected.
public final class ListBox: Widget {
    public var rows: [String]
    public var selected: Int?
    public var dimmed: Set<Int> = []
    public var action: (Int) -> Void
    public var doubleAction: (Int) -> Void = { _ in }
    var scroll = 0
    let rowH = 18
    public init(_ frame: IRect, rows: [String], selected: Int?, action: @escaping (Int) -> Void) {
        self.rows = rows; self.selected = selected; self.action = action; super.init(frame)
    }
    var visibleRows: Int { max(1, (frame.h - 4) / rowH) }
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        let ch = t.chrome
        c.fill(frame.x, frame.y, frame.w, frame.h, t.content)
        c.fill(frame.x, frame.y, frame.w, 1, ch.shadow); c.fill(frame.x, frame.y, 1, frame.h, ch.shadow)
        c.fill(frame.x, frame.maxY - 1, frame.w, 1, ch.light); c.fill(frame.maxX - 1, frame.y, 1, frame.h, ch.light)
        c.frameRect(frame.x + 1, frame.y + 1, frame.w - 2, frame.h - 2, ch.outline)
        let needsBar = rows.count > visibleRows
        let innerW = frame.w - 4 - (needsBar ? 15 : 0)
        for i in 0..<visibleRows {
            let r = i + scroll
            guard r < rows.count else { break }
            let y = frame.y + 2 + i * rowH
            let sel = r == selected
            if sel { c.fill(frame.x + 2, y, innerW, rowH, active ? t.selection : t.highlight) }
            let ink = sel ? (active ? t.selectionText : t.text) : (dimmed.contains(r) ? t.dimText : t.text)
            c.text(rows[r], in: IRect(frame.x + 8, y + 1, innerW - 10, 16), ink)
        }
        if needsBar {
            let len = frame.h - 2
            let th = Double(scroll) / Double(max(1, rows.count - visibleRows))
            c.draw(t.scrollBar(vertical: true, length: len, thumb: th, active: active), at: frame.maxX - 17, frame.y + 1)
        }
    }
    public override func mouseDown(_ x: Int, _ y: Int, panel: DialogPanel) -> Bool {
        if rows.count > visibleRows && x >= frame.maxX - 17 {
            // the scroll bar: top half scrolls up, bottom half down
            scroll = y < frame.y + frame.h / 2 ? max(0, scroll - visibleRows) : min(rows.count - visibleRows, scroll + visibleRows)
            return false
        }
        let r = (y - frame.y - 2) / rowH + scroll
        guard r >= 0 && r < rows.count else { return false }
        if panel.lastClicks == 2 && r == selected { doubleAction(r); return false }
        selected = r
        action(r)
        return false
    }
    func scrollBy(_ n: Int) {
        scroll = min(max(0, rows.count - visibleRows), max(0, scroll + n))
    }
    func reveal() {
        guard let s = selected else { return }
        if s < scroll { scroll = s }
        if s >= scroll + visibleRows { scroll = s - visibleRows + 1 }
    }
}

public final class ProgressWidget: Widget {
    public var value: Double?
    public var phase = 0
    public override func draw(_ c: inout Bitmap, _ t: Theme, active: Bool) {
        c.draw(t.progressBar(width: frame.w, value: value, phase: phase), at: frame.x, frame.y)
    }
    public override func hit(_ x: Int, _ y: Int) -> Bool { false }
}

/// A line of editable text (for renaming), drawn by the panel that owns it.
public struct TextEdit {
    public var text: String
    public var caret: Int
    public var anchor: Int                         // selection is anchor..<caret either way round

    public init(_ text: String, selecting r: Range<Int>? = nil) {
        self.text = text
        let r = r ?? 0..<text.count
        anchor = r.lowerBound; caret = r.upperBound
    }

    public var selection: Range<Int> { min(anchor, caret)..<max(anchor, caret) }

    func index(_ i: Int) -> String.Index { text.index(text.startIndex, offsetBy: i) }

    mutating func replaceSelection(_ s: String) {
        let r = selection
        text.replaceSubrange(index(r.lowerBound)..<index(r.upperBound), with: s)
        caret = r.lowerBound + s.count; anchor = caret
    }

    /// Returns false for keys it doesn't use (Return, Escape…).
    public mutating func key(_ e: KeyEvent) -> Bool {
        let shift = e.mods.contains(.shift)
        switch e.key {
        case .char(let s):
            if e.mods.contains(.command) {
                if s.lowercased() == "a" { anchor = 0; caret = text.count; return true }
                return false
            }
            let clean = s.filter { $0 != "\r" && $0 != "\n" && $0 != "\t" }
            guard !clean.isEmpty else { return false }
            replaceSelection(clean)
        case .backspace:
            if selection.isEmpty && caret > 0 { anchor = caret - 1 }
            replaceSelection("")
        case .forwardDelete:
            if selection.isEmpty && caret < text.count { anchor = caret + 1 }
            replaceSelection("")
        case .left:
            if !selection.isEmpty && !shift { caret = selection.lowerBound } else { caret = max(0, caret - 1) }
            if !shift { anchor = caret }
        case .right:
            if !selection.isEmpty && !shift { caret = selection.upperBound } else { caret = min(text.count, caret + 1) }
            if !shift { anchor = caret }
        case .home, .up: caret = 0; if !shift { anchor = caret }
        case .end, .down: caret = text.count; if !shift { anchor = caret }
        default: return false
        }
        return true
    }

    /// Draws the box with text, selection and caret. Returns its width.
    public func draw(_ c: inout Bitmap, x: Int, y: Int, minWidth: Int, theme t: Theme) {
        let w = max(minWidth, font.width(text) + 8)
        c.fill(x, y, w, 17, .white)
        c.frameRect(x, y, w, 17, .black)
        let pre = String(text.prefix(selection.lowerBound))
        let selText = String(text.dropFirst(selection.lowerBound).prefix(selection.count))
        let sx = x + 4 + (pre.isEmpty ? 0 : font.width(pre) + font.tracking)
        if !selection.isEmpty {
            c.fill(sx - 1, y + 1, font.width(selText) + 2, 15, t.highlight)
        }
        c.text(text, x + 4, y + 1, .black)
        if selection.isEmpty {
            let cx = x + 4 + (caret == 0 ? 0 : font.width(String(text.prefix(caret))) + 1) - 1
            c.fill(max(x + 2, cx), y + 2, 1, 13, .black)
        }
    }
}
