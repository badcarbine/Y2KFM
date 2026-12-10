import Foundation
import ThemeKit

/// A window of controls.
open class DialogPanel: Panel {
    public var widgets: [Widget] = []
    var trackingWidget: Widget?
    var lastClicks = 1

    public override init(desk: Desk, kind: WindowKind, title: String, width: Int, height: Int) {
        super.init(desk: desk, kind: kind, title: title, width: width, height: height)
        resizable = false; zoomable = false
        minW = 0; minH = 0
    }

    open override func drawContent(_ c: inout Bitmap) {
        for w in widgets where !w.hidden { w.draw(&c, theme, active: active) }
    }

    open override func contentMouseDown(x: Int, y: Int, clicks: Int, mods: Mods, right: Bool) {
        lastClicks = clicks
        guard let w = widgets.last(where: { !$0.hidden && $0.enabled && $0.hit(x, y) }) else { return }
        if w.mouseDown(x, y, panel: self) { trackingWidget = w }
        redraw()
    }

    open override func contentMouseDragged(x: Int, y: Int, mods: Mods) {
        guard let w = trackingWidget else { return }
        let was = w.pressed
        w.mouseDragged(x, y, panel: self)
        if was != w.pressed || w is Slider { redraw() }
    }

    open override func contentMouseUp(x: Int, y: Int, mods: Mods) {
        guard let w = trackingWidget else { return }
        trackingWidget = nil
        w.mouseUp(x, y, panel: self)
        redraw()
    }

    public var defaultButton: Button? {
        widgets.compactMap { $0 as? Button }.first { $0.isDefault && $0.enabled && !$0.hidden }
    }
    public var cancelButton: Button? {
        widgets.compactMap { $0 as? Button }.first { $0.isCancel && $0.enabled && !$0.hidden }
    }

    /// Return presses the default button and Escape the cancel button, with
    /// the button shown pressed for a moment, as the Mac did.
    open override func keyDown(_ e: KeyEvent) -> Bool {
        switch e.key {
        case .returnKey: flash(defaultButton); return true
        case .escape: if let c = cancelButton { flash(c) } else if closable { requestClose() }; return true
        case .char(".") where e.mods.contains(.command): flash(cancelButton); return true
        default: return false
        }
    }

    func flash(_ b: Button?) {
        guard let b = b else { return }
        b.pressed = true; redraw()
        desk.host?.after(0.1) { [weak self] in
            b.pressed = false; self?.redraw(); b.action()
        }
    }
}

/// An alert or question: a message, buttons, and optionally a check box.
public final class AlertPanel: DialogPanel {
    public enum Role { case normal, `default`, cancel }

    public override var isModal: Bool { true }
    var completion: (Int, Bool) -> Void
    var check: CheckBox?
    var done = false

    /// `buttons` go right to left, the first on the right, as on the Mac.
    public init(desk: Desk, title: String = "", message: String, detail: String? = nil,
                buttons: [(String, Role)], checkBox: String? = nil,
                completion: @escaping (_ button: Int, _ checked: Bool) -> Void) {
        self.completion = completion
        let w = 380
        let textW = w - 70
        let mh = Label.height(message, width: textW)
        let dh = detail.map { Label.height($0, width: textW) + 8 } ?? 0
        let ch = checkBox == nil ? 0 : 26
        let h = max(70, 14 + mh + dh) + ch + 50
        super.init(desk: desk, kind: title.isEmpty ? .alert : .dialog, title: title, width: w, height: h)
        closable = false
        var y = 14
        widgets.append(Label(message, IRect(58, y, textW, mh)))
        y += mh + 8
        if let d = detail { widgets.append(Label(d, IRect(58, y, textW, dh - 8))); y += dh }
        if let cb = checkBox {
            let c = CheckBox(cb, IRect(58, h - 72, textW, 18), value: false) { _ in }
            check = c
            widgets.append(c)
        }
        var bx = w - 16
        for (i, (t, role)) in buttons.enumerated() {
            let bw = Button.width(t)
            bx -= bw
            let b = Button(t, IRect(bx, h - 34, bw, 20), isDefault: role == .default) { [weak self] in self?.answer(i) }
            b.isCancel = role == .cancel
            widgets.append(b)
            bx -= 14
        }
    }

    public override func drawContent(_ c: inout Bitmap) {
        drawCaution(&c, x: 14, y: 14)
        super.drawContent(&c)
    }

    func drawCaution(_ c: inout Bitmap, x: Int, y: Int) {
        // a yellow warning triangle, 32 pixels
        for row in 0..<28 {
            let half = row / 2 + 1
            c.fill(x + 16 - half, y + 2 + row, half * 2, 1, .black)
            if row > 1 && row < 27 { c.fill(x + 17 - half, y + 2 + row, half * 2 - 2, 1, RGB(0xFF, 0xDD, 0x33)) }
        }
        c.fill(x + 15, y + 10, 2, 10, .black)
        c.fill(x + 15, y + 23, 2, 2, .black)
    }

    func answer(_ i: Int) {
        guard !done else { return }
        done = true
        desk.close(self)
        completion(i, check?.value ?? false)
    }
}

/// The window shown while files copy or move.
public final class ProgressPanel: DialogPanel {
    let job: FileJobView
    let label: Label, remaining: Label
    let bar: ProgressWidget

    public struct FileJobView {
        public var verb: String
        public var stop: () -> Void
    }

    public init(desk: Desk, verb: String, stop: @escaping () -> Void) {
        job = FileJobView(verb: verb, stop: stop)
        let w = 340, h = 108
        label = Label("\(verb)…", IRect(14, 12, w - 28, 16))
        bar = ProgressWidget(IRect(14, 34, w - 28, 14))
        bar.value = 0
        remaining = Label("", IRect(14, 54, w - 28, 16))
        super.init(desk: desk, kind: .dialog, title: verb == "Moving" ? "Move" : "Copy", width: w, height: h)
        closable = false
        let stopB = Button("Stop", IRect(w - 84, h - 30, 70, 20)) { stop() }
        stopB.isCancel = true
        widgets = [label, bar, remaining, stopB]
    }

    public func update(name: String, done: Int, total: Int) {
        label.text = "\(job.verb) “\(name)”…"
        bar.value = total > 0 ? Double(done) / Double(total) : nil
        remaining.text = "Items remaining: \(max(0, total - done))"
        redraw()
    }
}
