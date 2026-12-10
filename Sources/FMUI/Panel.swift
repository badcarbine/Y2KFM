import Foundation
import ThemeKit

let font = PixelFont.millennium

/// A themed window. Subclasses draw the content and handle its events; this
/// class draws the frame and handles the title bar, boxes and grow box.
/// All coordinates are scheme pixels from the window's top-left corner.
open class Panel {
    public weak var desk: Desk!
    public var kind: WindowKind
    public var title: String { didSet { if title != oldValue { redraw() } } }
    public internal(set) var contentW: Int
    public internal(set) var contentH: Int
    public var minW = 160, minH = 90
    public internal(set) var active = false
    public internal(set) var collapsed = false
    public var resizable = true
    public var zoomable = true
    public var closable = true
    /// Menus have no frame and close when clicked outside.
    open var isMenu: Bool { false }
    /// A dialog that must be answered before other windows are used.
    open var isModal: Bool { false }

    var theme: Theme { desk.theme }

    public init(desk: Desk, kind: WindowKind, title: String, width: Int, height: Int) {
        self.desk = desk
        self.kind = kind
        self.title = title
        contentW = width
        contentH = height
    }

    // MARK: picture

    public func frameLayout() -> FrameLayout {
        theme.frame(kind, contentWidth: contentW, contentHeight: collapsed ? 0 : contentH, active: active,
                    titleWidth: title.isEmpty ? 0 : font.width(title), collapsed: collapsed).1
    }

    /// The window's size, its drop shadow included.
    public var size: (w: Int, h: Int) {
        let l = frameLayout()
        return (l.width, l.height)
    }

    public var contentBackground: RGB { kind == .document ? theme.content : theme.dialogBackground }

    open func render() -> Bitmap {
        let (frame, l) = theme.frame(kind, contentWidth: contentW, contentHeight: collapsed ? 0 : contentH,
                                     active: active, titleWidth: title.isEmpty ? 0 : font.width(title),
                                     collapsed: collapsed)
        var img = frame
        if !title.isEmpty {
            font.draw(title, into: &img, in: l.title, color: l.titleColor, centered: true)
        }
        if let p = pressedBox, p.inside {
            let r = p.which == 0 ? l.closeBox : (p.which == 1 ? l.collapseBox : l.zoomBox)
            if let r = r {
                if let b = theme.pressedWindowBox(p.which, utility: kind == .utility) {
                    img.draw(b, at: r.x, r.y)
                } else {
                    // schemes without a pressed picture: darken the box
                    for y in r.y..<min(r.maxY, img.height) { for x in r.x..<min(r.maxX, img.width) {
                        let v = img[x, y]
                        if v >> 24 == 0 { continue }
                        let rr = (v >> 16 & 0xFF) * 3 / 5, gg = (v >> 8 & 0xFF) * 3 / 5, bb = (v & 0xFF) * 3 / 5
                        img[x, y] = (v & 0xFF00_0000) | rr << 16 | gg << 8 | bb
                    } }
                }
            }
        }
        if !collapsed && contentW > 0 && contentH > 0 {
            var c = Bitmap(width: contentW, height: contentH, fill: contentBackground.argb)
            drawContent(&c)
            img.draw(c, at: l.content.x, l.content.y)
        }
        return img
    }

    /// Draw the content, (0, 0) its top-left corner.
    open func drawContent(_ c: inout Bitmap) {}

    public func redraw() { desk?.host?.redraw(self) }

    // MARK: size

    public func setContentSize(_ w: Int, _ h: Int) {
        let nw = max(minW, w), nh = max(minH, h)
        guard nw != contentW || nh != contentH else { return }
        contentW = nw; contentH = nh
        contentResized()
        desk?.host?.resize(self)
    }

    open func contentResized() {}

    /// The size Zoom switches to; nil for no zoom.
    open func idealContentSize() -> (Int, Int)? { nil }
    var unzoomedSize: (Int, Int)?

    open func zoom() {
        if let u = unzoomedSize, let ideal = idealContentSize(), ideal == (contentW, contentH) {
            setContentSize(u.0, u.1); unzoomedSize = nil
        } else if let ideal = idealContentSize() {
            unzoomedSize = (contentW, contentH)
            setContentSize(ideal.0, ideal.1)
        }
    }

    /// The collapse box minimizes to the Dock, or rolls the window up if Settings says so.
    open func collapseBoxClicked() {
        if desk.settings.collapseRollsUp || collapsed || !(desk.host?.minimize(self) ?? false) { toggleCollapsed() }
    }

    open func toggleCollapsed() {
        collapsed.toggle()
        desk?.host?.resize(self)
    }

    // MARK: activation

    public func setActive(_ a: Bool) {
        guard a != active else { return }
        active = a
        if a { desk?.panelBecameActive(self) }
        activeChanged()
        redraw()
    }

    open func activeChanged() {}

    /// The theme or its accent colour changed.
    open func themeChanged() {}

    /// Close boxes, Close Window and Escape in dialogs come here.
    open func requestClose() { desk.close(self) }
    open func didClose() {}

    // MARK: mouse

    struct PressedBox { var which: Int; var inside: Bool }
    var pressedBox: PressedBox?
    var growing: (x: Int, y: Int, w: Int, h: Int)?
    var contentTracking = false

    /// The grow box, in content coordinates; nil for none.
    open var growBoxRect: IRect? { resizable ? IRect(contentW - 15, contentH - 15, 15, 15) : nil }

    func boxRect(_ which: Int, _ l: FrameLayout) -> IRect? {
        which == 0 ? l.closeBox : (which == 1 ? l.collapseBox : l.zoomBox)
    }

    public func mouseDown(x: Int, y: Int, clicks: Int, mods: Mods, right: Bool = false) {
        let l = frameLayout()
        for which in 0..<3 {
            if let r = boxRect(which, l), r.contains(x, y) {
                if which == 0 && !closable { return }
                pressedBox = PressedBox(which: which, inside: true); redraw(); return
            }
        }
        let c = l.content
        if !collapsed && c.contains(x, y) {
            let cx = x - c.x, cy = y - c.y
            if !right, let g = growBoxRect, g.contains(cx, cy) {
                growing = (x, y, contentW, contentH); return
            }
            contentTracking = true
            contentMouseDown(x: cx, y: cy, clicks: clicks, mods: mods, right: right)
            return
        }
        // the frame: double-click the title bar to collapse, as Mac OS 8 did
        if clicks == 2 && l.titleBar.contains(x, y) && kind != .alert { toggleCollapsed(); return }
        desk?.host?.dragWindow(self)
    }

    public func mouseDragged(x: Int, y: Int, mods: Mods) {
        let l = frameLayout()
        if var p = pressedBox {
            let inside = boxRect(p.which, l)?.contains(x, y) ?? false
            if inside != p.inside { p.inside = inside; pressedBox = p; redraw() }
            return
        }
        if let g = growing {
            setContentSize(g.w + x - g.x, g.h + y - g.y)
            return
        }
        if contentTracking { contentMouseDragged(x: x - l.content.x, y: y - l.content.y, mods: mods) }
    }

    public func mouseUp(x: Int, y: Int, mods: Mods) {
        let l = frameLayout()
        if let p = pressedBox {
            pressedBox = nil
            redraw()
            if p.inside {
                switch p.which {
                case 0: requestClose()
                case 1: collapseBoxClicked()
                default: zoom()
                }
            }
            return
        }
        if growing != nil { growing = nil; return }
        if contentTracking {
            contentTracking = false
            contentMouseUp(x: x - l.content.x, y: y - l.content.y, mods: mods)
        }
    }

    /// The pointer over a point of the window (window coordinates).
    public func pointer(x: Int, y: Int) -> PointerShape {
        let c = frameLayout().content
        guard !collapsed, c.contains(x, y) else { return .arrow }
        return contentPointer(x: x - c.x, y: y - c.y)
    }
    open func contentPointer(x: Int, y: Int) -> PointerShape { .arrow }

    public func scrollWheel(dx: Double, dy: Double) {
        if !collapsed { contentScroll(dx: dx, dy: dy) }
    }

    open func contentMouseDown(x: Int, y: Int, clicks: Int, mods: Mods, right: Bool) {}
    open func contentMouseDragged(x: Int, y: Int, mods: Mods) {}
    open func contentMouseUp(x: Int, y: Int, mods: Mods) {}
    open func contentScroll(dx: Double, dy: Double) {}
    /// Return true when the key was used.
    @discardableResult open func keyDown(_ e: KeyEvent) -> Bool { false }

    /// Files dragged over the window: return whether they'd be accepted, and
    /// show where. (x, y) in window coordinates; nil when they leave.
    open func dragOver(x: Int, y: Int, urls: [URL]) -> Bool { false }
    open func dragExited() {}
    open func drop(x: Int, y: Int, urls: [URL], copy: Bool) -> Bool { false }

    /// Converts a point in the window to the content.
    public func toContent(_ x: Int, _ y: Int) -> (Int, Int) {
        let c = frameLayout().content
        return (x - c.x, y - c.y)
    }

    /// Where a point of the content is in the window.
    public func fromContent(_ x: Int, _ y: Int) -> (Int, Int) {
        let c = frameLayout().content
        return (x + c.x, y + c.y)
    }

    // MARK: commands

    open func canPerform(_ c: Command) -> Bool { c == .closeWindow && closable }
    open func perform(_ c: Command) {
        if c == .closeWindow && closable { requestClose() }
    }
}

// MARK: drawing helpers

extension Bitmap {
    /// Text in the pixel font, top of its line at y.
    @discardableResult
    mutating func text(_ s: String, _ x: Int, _ y: Int, _ c: RGB) -> Int {
        font.draw(s, into: &self, x: x, y: y, color: c)
    }

    mutating func text(_ s: String, in r: IRect, _ c: RGB, centered: Bool = false) {
        font.draw(s, into: &self, in: r, color: c, centered: centered)
    }

    /// A copy faded towards `bg`, for hidden files and disabled things.
    func faded(toward bg: RGB, _ amount: Int = 120) -> Bitmap {
        var out = self
        for i in 0..<out.pixels.count where out.pixels[i] >> 24 != 0 {
            out.pixels[i] = RGB(hex: out.pixels[i]).mix(bg, amount).argb
        }
        return out
    }

    /// Half see-through, for dragged icons.
    func translucent() -> Bitmap {
        var out = self
        for i in 0..<out.pixels.count where out.pixels[i] >> 24 != 0 {
            out.pixels[i] = out.pixels[i] & 0x00FF_FFFF | 0x8000_0000
        }
        return out
    }

    /// A rectangle drawn with dots, for the selection rectangle.
    mutating func dottedRect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: RGB) {
        guard w > 0, h > 0 else { return }
        for i in stride(from: 0, to: w, by: 2) { fill(x + i, y, 1, 1, c); fill(x + i, y + h - 1, 1, 1, c) }
        for i in stride(from: 0, to: h, by: 2) { fill(x, y + i, 1, 1, c); fill(x + w - 1, y + i, 1, 1, c) }
    }
}

/// Splits text into lines no wider than `width`.
func wrap(_ text: String, width: Int) -> [String] {
    var lines: [String] = []
    for para in text.components(separatedBy: "\n") {
        var line = ""
        for word in para.split(separator: " ", omittingEmptySubsequences: false).map(String.init) {
            let candidate = line.isEmpty ? word : line + " " + word
            if font.width(candidate) <= width || line.isEmpty {
                line = candidate
                // a single word too long for the line: break it
                while font.width(line) > width && line.count > 1 {
                    var head = line
                    while font.width(head) > width && head.count > 1 { head.removeLast() }
                    lines.append(head)
                    line = String(line.dropFirst(head.count))
                }
            } else {
                lines.append(line)
                line = word
            }
        }
        lines.append(line)
    }
    return lines
}
