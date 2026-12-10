#if os(macOS)
import AppKit
import ThemeKit
import FMCore
import FMUI

/// Shows FMUI's panels as borderless Mac windows. Every window is the
/// panel's picture, scaled up by the Window size setting.
final class AppHost: DeskHost {
    unowned let desk: Desk
    var windows: [ObjectIdentifier: PanelWindow] = [:]
    var menuMonitors: [Any] = []
    var lastCascade: NSPoint?

    init(desk: Desk) { self.desk = desk }

    var scale: CGFloat { CGFloat(desk.settings.scale) }

    func window(_ p: Panel) -> PanelWindow? { windows[ObjectIdentifier(p)] }

    // MARK: DeskHost (called on the main thread)

    func show(_ panel: Panel, placement: Placement) {
        MainActor.assumeIsolated { self.showWindow(panel, placement) }
    }

    func close(_ panel: Panel) {
        MainActor.assumeIsolated {
            guard let w = self.window(panel) else { return }
            if panel.isMenu { self.removeMenuMonitors() }
            self.windows[ObjectIdentifier(panel)] = nil
            w.panelView?.panel = nil
            w.orderOut(nil)
            // hand the keyboard to the window below
            if !panel.isMenu, NSApp.keyWindow == nil || NSApp.keyWindow === w,
               let next = NSApp.orderedWindows.first(where: { ($0 as? PanelWindow)?.canBecomeKey == true && $0.isVisible }) {
                next.makeKeyAndOrderFront(nil)
            }
        }
    }

    func redraw(_ panel: Panel) {
        MainActor.assumeIsolated {
            guard let w = self.window(panel) else { return }
            if w.title != panel.title { w.title = panel.title }
            w.contentView?.needsDisplay = true
        }
    }

    func resize(_ panel: Panel) {
        MainActor.assumeIsolated { self.fit(panel) }
    }

    func bringToFront(_ panel: Panel) {
        MainActor.assumeIsolated { self.window(panel)?.makeKeyAndOrderFront(nil) }
    }

    func minimize(_ panel: Panel) -> Bool {
        MainActor.assumeIsolated {
            guard let w = self.window(panel), !panel.isMenu else { return false }
            w.miniaturize(nil)
            return true
        }
    }

    func dragWindow(_ panel: Panel) {
        MainActor.assumeIsolated {
            guard let w = self.window(panel), let e = NSApp.currentEvent else { return }
            w.performDrag(with: e)
        }
    }

    func beginFileDrag(_ urls: [URL], from panel: Panel, image: Bitmap, x: Int, y: Int) {
        MainActor.assumeIsolated {
            guard let v = self.window(panel)?.panelView, let e = NSApp.currentEvent else { return }
            v.startDrag(urls, image: image, x: x, y: y, event: e)
        }
    }

    func openInDefaultApp(_ url: URL) {
        MainActor.assumeIsolated { _ = NSWorkspace.shared.open(url) }
    }

    func writePasteboard(_ urls: [URL]) {
        MainActor.assumeIsolated {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects(urls.map { $0 as NSURL })
        }
    }

    func readPasteboard() -> [URL] {
        MainActor.assumeIsolated {
            let objs = NSPasteboard.general.readObjects(forClasses: [NSURL.self],
                                                        options: [.urlReadingFileURLsOnly: true])
            return (objs as? [URL]) ?? []
        }
    }

    func beep() { MainActor.assumeIsolated { NSSound.beep() } }

    func after(_ seconds: Double, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { f() }
    }

    func scaleChanged() {
        MainActor.assumeIsolated {
            for p in self.desk.panels { self.fit(p) }
        }
    }

    func menuStateChanged() {}

    var screenSize: (w: Int, h: Int) {
        MainActor.assumeIsolated {
            let f = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let s = CGFloat(self.desk.settings.scale)
            return (w: Int(f.width / s), h: Int(f.height / s))
        }
    }

    // MARK: windows

    @MainActor
    func showWindow(_ panel: Panel, _ placement: Placement) {
        let s = panel.size
        let size = NSSize(width: CGFloat(s.w) * scale, height: CGFloat(s.h) * scale)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var topLeft: NSPoint
        switch placement {
        case .cascade:
            if let last = lastCascade, desk.browsers.count > 1 {
                topLeft = NSPoint(x: last.x + 22, y: last.y - 22)
                if topLeft.y - size.height < screen.minY || topLeft.x + size.width > screen.maxX {
                    topLeft = NSPoint(x: screen.minX + 30, y: screen.maxY - 30)
                }
            } else {
                topLeft = NSPoint(x: screen.minX + 30, y: screen.maxY - 30)
            }
            lastCascade = topLeft
        case .centered(let over):
            if let o = over, let ow = window(o) {
                topLeft = NSPoint(x: ow.frame.midX - size.width / 2, y: ow.frame.maxY - 40 * scale)
            } else {
                topLeft = NSPoint(x: screen.midX - size.width / 2, y: screen.maxY - (screen.height - size.height) / 3)
            }
        case .attached(let parent, let x, let y):
            let pf = window(parent)?.frame ?? .zero
            topLeft = NSPoint(x: pf.minX + CGFloat(x) * scale, y: pf.maxY - CGFloat(y) * scale)
        }
        // keep it on the screen
        topLeft.x = min(max(screen.minX, topLeft.x), max(screen.minX, screen.maxX - size.width))
        topLeft.y = max(min(screen.maxY, topLeft.y), min(screen.maxY, screen.minY + size.height))

        let w = PanelWindow(contentRect: NSRect(x: topLeft.x, y: topLeft.y - size.height,
                                                width: size.width, height: size.height),
                            styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.acceptsMouseMovedEvents = true
        w.title = panel.title
        w.isMenu = panel.isMenu
        let v = PanelView(frame: NSRect(origin: .zero, size: size))
        v.panel = panel
        v.host = self
        w.contentView = v
        w.delegate = v
        w.initialFirstResponder = v
        w.makeFirstResponder(v)
        windows[ObjectIdentifier(panel)] = w
        if panel.isMenu {
            w.level = .popUpMenu
            w.orderFront(nil)
            installMenuMonitors(panel as! MenuPanel, w)
        } else {
            if panel.isModal { w.level = .modalPanel }
            w.makeKeyAndOrderFront(nil)
        }
    }

    /// Resizes a window to its panel, keeping the top-left corner still.
    @MainActor
    func fit(_ panel: Panel) {
        guard let w = window(panel) else { return }
        let s = panel.size
        let size = NSSize(width: CGFloat(s.w) * scale, height: CGFloat(s.h) * scale)
        let top = w.frame.maxY
        w.setFrame(NSRect(x: w.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
        w.contentView?.needsDisplay = true
    }

    // MARK: menus

    /// While a menu is open every mouse event goes to it, wherever it happens.
    @MainActor
    func installMenuMonitors(_ menu: MenuPanel, _ w: PanelWindow) {
        removeMenuMonitors()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown,
                                           .rightMouseUp, .rightMouseDragged, .otherMouseDown, .mouseMoved,
                                           .keyDown, .scrollWheel]
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self, weak menu] e in
            let used = MainActor.assumeIsolated { self?.routeToMenu(menu, e) ?? false }
            return used ? nil : e
        }) { menuMonitors.append(m) }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak menu] _ in
            menu?.finish(nil)
        }) { menuMonitors.append(g) }
    }

    /// Gives an event to the open menu; true means the menu used it.
    @MainActor
    func routeToMenu(_ menu: MenuPanel?, _ e: NSEvent) -> Bool {
            guard let menu = menu, let mw = self.window(menu) else { return false }
            if e.type == .keyDown {
                _ = menu.keyDown(EventMap.keyEvent(e))
                return true
            }
            if e.type == .scrollWheel { return true }
            let screenPoint = e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? NSEvent.mouseLocation
            let s = self.scale
            let x = Int(floor((screenPoint.x - mw.frame.minX) / s))
            let y = Int(floor((mw.frame.maxY - screenPoint.y) / s))
            let down = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(e.type)
            let up = [.leftMouseUp, .rightMouseUp].contains(e.type)
            menu.track(x: x, y: y, down: down, up: up)
            return true
    }

    @MainActor
    func removeMenuMonitors() {
        for m in menuMonitors { NSEvent.removeMonitor(m) }
        menuMonitors = []
    }
}

/// NSEvent to FMUI's own mouse and key types.
enum EventMap {
    static func mods(_ f: NSEvent.ModifierFlags) -> Mods {
        var m: Mods = []
        if f.contains(.shift) { m.insert(.shift) }
        if f.contains(.command) { m.insert(.command) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.control) { m.insert(.control) }
        return m
    }

    static func keyEvent(_ e: NSEvent) -> KeyEvent {
        let m = mods(e.modifierFlags)
        switch e.keyCode {
        case 126: return KeyEvent(.up, m)
        case 125: return KeyEvent(.down, m)
        case 123: return KeyEvent(.left, m)
        case 124: return KeyEvent(.right, m)
        case 36, 76: return KeyEvent(.returnKey, m)
        case 53: return KeyEvent(.escape, m)
        case 48: return KeyEvent(m.contains(.shift) ? .backTab : .tab, m)
        case 51: return KeyEvent(.backspace, m)
        case 117: return KeyEvent(.forwardDelete, m)
        case 115: return KeyEvent(.home, m)
        case 119: return KeyEvent(.end, m)
        case 116: return KeyEvent(.pageUp, m)
        case 121: return KeyEvent(.pageDown, m)
        default:
            let chars = m.contains(.command) ? (e.charactersIgnoringModifiers ?? "") : (e.characters ?? "")
            return KeyEvent(.char(chars), m)
        }
    }

}

/// A borderless window holding one panel.
final class PanelWindow: NSWindow {
    var isMenu = false
    override var canBecomeKey: Bool { !isMenu }
    override var canBecomeMain: Bool { !isMenu }
    var panelView: PanelView? { contentView as? PanelView }
}

/// Draws a panel's picture and passes it the mouse, keyboard and drags.
final class PanelView: NSView, NSWindowDelegate, NSDraggingSource {
    var panel: Panel?
    weak var host: AppHost?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var scale: CGFloat { CGFloat(panel?.desk.settings.scale ?? 2) }

    override func draw(_ dirtyRect: NSRect) {
        guard let p = panel, let img = PanelView.nsImage(p.render()) else { return }
        NSGraphicsContext.current?.imageInterpolation = p.desk.settings.smooth ? .high : .none
        img.draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    }

    static func nsImage(_ b: Bitmap) -> NSImage? {
        guard b.width > 0, b.height > 0 else { return nil }
        let data = b.pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: data as CFData),
              let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGImage(width: b.width, height: b.height, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: b.width * 4, space: cs,
                               bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue
                                                        | CGImageAlphaInfo.first.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: b.width, height: b.height))
    }

    func point(_ e: NSEvent) -> (Int, Int) {
        let p = convert(e.locationInWindow, from: nil)
        return (Int(floor(p.x / scale)), Int(floor(p.y / scale)))
    }

    /// A modal dialog takes every click until it's answered.
    func blockedByModal() -> Bool {
        guard let p = panel, let m = p.desk.modal, m !== p else { return false }
        NSSound.beep()
        host?.window(m)?.makeKeyAndOrderFront(nil)
        return true
    }

    // MARK: mouse

    override func mouseDown(with e: NSEvent) {
        guard let p = panel, !blockedByModal() else { return }
        let (x, y) = point(e)
        p.mouseDown(x: x, y: y, clicks: e.clickCount, mods: EventMap.mods(e.modifierFlags))
    }

    override func mouseDragged(with e: NSEvent) {
        guard let p = panel else { return }
        let (x, y) = point(e)
        p.mouseDragged(x: x, y: y, mods: EventMap.mods(e.modifierFlags))
        updatePointer(p, x, y)
    }

    override func mouseMoved(with e: NSEvent) {
        guard let p = panel else { return }
        let (x, y) = point(e)
        updatePointer(p, x, y)
    }

    func updatePointer(_ p: Panel, _ x: Int, _ y: Int) {
        switch p.pointer(x: x, y: y) {
        case .resizeColumn: NSCursor.resizeLeftRight.set()
        case .arrow: NSCursor.arrow.set()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseUp(with e: NSEvent) {
        guard let p = panel else { return }
        let (x, y) = point(e)
        p.mouseUp(x: x, y: y, mods: EventMap.mods(e.modifierFlags))
    }

    override func rightMouseDown(with e: NSEvent) {
        guard let p = panel, !blockedByModal() else { return }
        window?.makeKeyAndOrderFront(nil)
        let (x, y) = point(e)
        p.mouseDown(x: x, y: y, clicks: 1, mods: EventMap.mods(e.modifierFlags), right: true)
    }

    override func rightMouseUp(with e: NSEvent) {
        guard let p = panel else { return }
        let (x, y) = point(e)
        p.mouseUp(x: x, y: y, mods: EventMap.mods(e.modifierFlags))
    }

    override func scrollWheel(with e: NSEvent) {
        guard let p = panel else { return }
        var dx = e.scrollingDeltaX, dy = e.scrollingDeltaY
        if !e.hasPreciseScrollingDeltas { dx *= 16; dy *= 16 } else { dx /= scale; dy /= scale }
        p.scrollWheel(dx: Double(dx), dy: Double(dy))
    }

    override func keyDown(with e: NSEvent) {
        guard let p = panel else { return }
        if !p.keyDown(EventMap.keyEvent(e)) { super.keyDown(with: e) }
    }

    // MARK: window activation

    func windowDidBecomeKey(_ notification: Notification) { panel?.setActive(true) }
    func windowDidResignKey(_ notification: Notification) { panel?.setActive(false) }

    // MARK: dragging files out

    func startDrag(_ urls: [URL], image: Bitmap, x: Int, y: Int, event: NSEvent) {
        guard let img = PanelView.nsImage(image) else { return }
        let s = scale
        var items: [NSDraggingItem] = []
        for (i, u) in urls.enumerated() {
            let item = NSDraggingItem(pasteboardWriter: u as NSURL)
            let r = NSRect(x: CGFloat(x) * s + CGFloat(i * 4) * s, y: CGFloat(y) * s + CGFloat(i * 4) * s,
                           width: CGFloat(image.width) * s, height: CGFloat(image.height) * s)
            item.setDraggingFrame(r, contents: i == 0 ? img : nil)
            items.append(item)
        }
        _ = beginDraggingSession(with: items, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        panel?.desk.refreshBrowsers()
    }

    // MARK: files dropped in

    func droppedURLs(_ info: NSDraggingInfo) -> [URL] {
        let objs = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (objs as? [URL]) ?? []
    }

    func operation(_ info: NSDraggingInfo, _ urls: [URL]) -> NSDragOperation {
        guard let p = panel, p.desk.modal == nil else { return [] }
        let pt = convert(info.draggingLocation, from: nil)
        let x = Int(floor(pt.x / scale)), y = Int(floor(pt.y / scale))
        guard p.dragOver(x: x, y: y, urls: urls) else { return [] }
        let allowed = info.draggingSourceOperationMask
        let wantsCopy = NSEvent.modifierFlags.contains(.option) || !allowed.contains(.move)
        if wantsCopy { return allowed.contains(.copy) ? .copy : .generic }
        if let b = p as? BrowserPanel, let first = urls.first, !FileOps.sameVolume(first, b.folder) { return .copy }
        return .move
    }

    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { operation(info, droppedURLs(info)) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { operation(info, droppedURLs(info)) }
    override func draggingExited(_ info: NSDraggingInfo?) { panel?.dragExited() }

    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        guard let p = panel else { return false }
        let urls = droppedURLs(info)
        let pt = convert(info.draggingLocation, from: nil)
        let op = operation(info, urls)
        return p.drop(x: Int(floor(pt.x / scale)), y: Int(floor(pt.y / scale)), urls: urls, copy: op == .copy)
    }
}
#endif
