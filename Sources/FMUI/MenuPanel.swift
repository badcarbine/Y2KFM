import Foundation
import ThemeKit

public struct MenuItem {
    public var title: String
    public var enabled = true
    public var checked = false
    public var swatch: RGB?
    public var action: (() -> Void)?
    public var isSeparator: Bool { title == "-" }
    public init(_ title: String, enabled: Bool = true, checked: Bool = false, swatch: RGB? = nil,
                action: (() -> Void)? = nil) {
        self.title = title; self.enabled = enabled; self.checked = checked; self.swatch = swatch; self.action = action
    }
    public static let separator = MenuItem("-", enabled: false)
}

/// A pop-up or contextual menu in the theme's menu colours.
public final class MenuPanel: Panel {
    public var items: [MenuItem]
    var hover: Int?
    var openedAt = Date()
    var moved = false
    public var minWidth = 0
    let onClose: (Int?) -> Void
    var closed = false

    public override var isMenu: Bool { true }

    /// `checked`: an item to tick. `onClose` gets the chosen item, or nil.
    public init(desk: Desk, items: [MenuItem], checked: Int? = nil, onClose: @escaping (Int?) -> Void = { _ in }) {
        var its = items
        if let c = checked, its.indices.contains(c) { its[c].checked = true }
        self.items = its
        self.onClose = onClose
        super.init(desk: desk, kind: .dialog, title: "", width: 0, height: 0)
        resizable = false; zoomable = false; closable = false
        minW = 0; minH = 0
        measure()
    }

    static let itemH = 18, sepH = 9

    func measure() {
        let hasSwatch = items.contains { $0.swatch != nil }
        let tw = items.map { font.width($0.title) }.max() ?? 40
        contentW = max(minWidth, tw + 34 + (hasSwatch ? 18 : 0))
        contentH = items.reduce(0) { $0 + ($1.isSeparator ? MenuPanel.sepH : MenuPanel.itemH) } + 4
    }

    public override var size: (w: Int, h: Int) { measure(); return (contentW + 2, contentH + 2) }

    public override func render() -> Bitmap {
        measure()
        let mc = theme.menuColors
        let w = contentW, h = contentH
        var img = Bitmap(width: w + 2, height: h + 2)
        img.fill(2, 2, w, h, RGB(0x33, 0x33, 0x33))           // shadow
        img.fill(0, 0, w, h, .black)
        img.fill(1, 1, w - 2, h - 2, mc.background)
        var y = 2
        let hasSwatch = items.contains { $0.swatch != nil }
        for (i, it) in items.enumerated() {
            if it.isSeparator { img.fill(1, y + 4, w - 2, 1, mc.disabled); y += MenuPanel.sepH; continue }
            let hl = hover == i && it.enabled
            if hl { img.fill(1, y, w - 2, MenuPanel.itemH, mc.highlight) }
            let ink = !it.enabled ? mc.disabled : (hl ? mc.highlightText : mc.text)
            if it.checked { img.text("✓", 4, y + 1, ink) }
            var x = 16
            if let sw = it.swatch {
                img.fill(x, y + 3, 12, 12, .black); img.fill(x + 1, y + 4, 10, 10, sw); x += 18
            }
            _ = hasSwatch
            img.text(it.title, in: IRect(x, y + 1, w - x - 6, 16), ink)
            y += MenuPanel.itemH
        }
        return img
    }

    func item(at x: Int, _ y: Int) -> Int? {
        guard x >= 0 && x < contentW else { return nil }
        var top = 2
        for (i, it) in items.enumerated() {
            let h = it.isSeparator ? MenuPanel.sepH : MenuPanel.itemH
            if y >= top && y < top + h { return it.isSeparator || !it.enabled ? nil : i }
            top += h
        }
        return nil
    }

    func inside(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < contentW && y < contentH }

    /// Every mouse event goes to an open menu, wherever it happens; (x, y)
    /// is in the menu's coordinates.
    public func track(x: Int, y: Int, down: Bool, up: Bool) {
        if down && !inside(x, y) { finish(nil); return }
        let h = item(at: x, y)
        if h != hover { hover = h; moved = true; redraw() }
        if up {
            if let h = h { finish(h); return }
            // a quick click that opened the menu leaves it open
            if Date().timeIntervalSince(openedAt) > 0.4 && !inside(x, y) { finish(nil) }
        }
    }

    public override func keyDown(_ e: KeyEvent) -> Bool {
        let choices = items.indices.filter { !items[$0].isSeparator && items[$0].enabled }
        switch e.key {
        case .escape: finish(nil)
        case .returnKey: finish(hover)
        case .down: hover = choices.first { $0 > (hover ?? -1) } ?? choices.first; redraw()
        case .up: hover = choices.last { $0 < (hover ?? items.count) } ?? choices.last; redraw()
        default: break
        }
        return true
    }

    public func finish(_ i: Int?) {
        guard !closed else { return }
        closed = true
        desk.closeMenu(self)
        onClose(i)
        if let i = i { items[i].action?() }
    }
}
