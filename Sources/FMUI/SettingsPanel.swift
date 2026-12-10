import Foundation
import ThemeKit
import FMCore

/// Y2KFM Settings: theme, accent colour, window size and the browsing options.
public final class SettingsPanel: DialogPanel {
    var themeIDs: [String] = []
    var list: ListBox!
    var removeButton: Button!

    public init(desk: Desk) {
        super.init(desk: desk, kind: .document, title: "Y2KFM Settings", width: 380, height: 406)
        rebuild()
    }

    func rebuild() {
        let d = desk!
        let s = d.settings
        let w = contentW
        widgets = []
        var y = 10
        widgets.append(Label("Theme:", IRect(14, y, 200, 16)))
        y += 20
        let all = d.library.all
        themeIDs = all.map(\.id)
        let names = all.map { $0.id == ThemeLibrary.builtInID ? $0.name + " (built in)" : $0.name }
        list = ListBox(IRect(14, y, w - 28, 94), rows: names, selected: themeIDs.firstIndex(of: s.themeID)) { [weak self] i in
            guard let self = self else { return }
            self.desk.useTheme(self.themeIDs[i])
        }
        list.reveal()
        widgets.append(list)
        y += 102
        widgets.append(Button("Open Theme…", IRect(14, y, 116, 20)) { [weak self] in self?.desk.chooseTheme() })
        removeButton = Button("Remove", IRect(142, y, 84, 20)) { [weak self] in self?.removeSelected() }
        removeButton.enabled = s.themeID != ThemeLibrary.builtInID
        widgets.append(removeButton)
        y += 36

        widgets.append(Label("Accent colour:", IRect(14, y + 1, 120, 16)))
        let t = d.theme
        let accents = t.accents.enumerated().map { (i, a) in
            MenuItem(a.name, swatch: a.color) { [weak self] in self?.desk.useAccent(i) }
        }
        let pop = PopupButton(IRect(140, y, w - 154, t.popupButton(width: 100, state: .normal).height),
                              items: accents.isEmpty ? [MenuItem("None in this theme")] : accents,
                              selected: accents.isEmpty ? 0 : min(t.accentIndex, accents.count - 1))
        pop.enabled = !accents.isEmpty
        widgets.append(pop)
        y += 32

        let pct = Int((s.scale * 100).rounded())
        widgets.append(Label("Window size: \(pct)%", IRect(14, y, w - 28, 16)))
        y += 18
        let idx = Settings.scales.firstIndex { abs($0 - s.scale) < 0.01 } ?? 1
        let slider = Slider(IRect(14, y, w - 28, 24), values: Settings.scales, index: idx) { [weak self] i in
            self?.desk.update { $0.scale = Settings.scales[i] }
            self?.rebuildSoon()
        }
        for (i, v) in Settings.scales.enumerated() where v == v.rounded() { slider.labels[i] = "\(Int(v * 100))%" }
        widgets.append(slider)
        y += 42
        widgets.append(Label("Sizes in steps of 50% stay sharpest on Retina screens.", IRect(14, y, w - 28, 16), color: t.dimText))
        y += 22
        widgets.append(RadioButton("Sharp pixels", IRect(14, y, 140, 18), value: !s.smooth) { [weak self] in
            self?.desk.update { $0.smooth = false }; self?.rebuild() })
        widgets.append(RadioButton("Smooth", IRect(170, y, 120, 18), value: s.smooth) { [weak self] in
            self?.desk.update { $0.smooth = true }; self?.rebuild() })
        y += 30

        widgets.append(CheckBox("Open folders in new windows", IRect(14, y, w - 28, 18), value: s.openFoldersInNewWindows) {
            [weak self] v in self?.desk.update { $0.openFoldersInNewWindows = v } })
        y += 22
        widgets.append(CheckBox("Show hidden files", IRect(14, y, w - 28, 18), value: s.showHidden) {
            [weak self] v in self?.desk.update { $0.showHidden = v } })
        y += 22
        widgets.append(CheckBox("Show file extensions", IRect(14, y, w - 28, 18), value: s.showExtensions) {
            [weak self] v in self?.desk.update { $0.showExtensions = v } })
        y += 22
        widgets.append(CheckBox("Collapse box rolls up the window", IRect(14, y, w - 28, 18), value: s.collapseRollsUp) {
            [weak self] v in self?.desk.update { $0.collapseRollsUp = v } })
        redraw()
    }

    /// Rebuilding mid-drag would drop the slider; wait for the mouse.
    func rebuildSoon() {
        if let sl = trackingWidget as? Slider {
            (widgets.first { ($0 as? Label)?.text.hasPrefix("Window size") == true } as? Label)?.text =
                "Window size: \(Int((Settings.scales[sl.index] * 100).rounded()))%"
            redraw()
        } else { rebuild() }
    }

    public override func contentMouseUp(x: Int, y: Int, mods: Mods) {
        let wasSlider = trackingWidget is Slider
        super.contentMouseUp(x: x, y: y, mods: mods)
        if wasSlider { rebuild() }
    }

    func removeSelected() {
        guard let i = list.selected, themeIDs.indices.contains(i), themeIDs[i] != ThemeLibrary.builtInID else { return }
        let id = themeIDs[i]
        let name = desk.library.all[i].name
        let a = AlertPanel(desk: desk, message: "Remove the theme “\(name)” from Y2KFM?",
                           detail: "Its file on your disk isn't touched; you can open it again later.",
                           buttons: [("Remove", .default), ("Cancel", .cancel)]) { [weak self] b, _ in
            guard let self = self, b == 0 else { return }
            if self.desk.settings.themeID == id { self.desk.useTheme(ThemeLibrary.builtInID) }
            self.desk.library.remove(id)
            self.rebuild()
        }
        desk.show(a, placement: .centered(over: self))
    }

    func reloadThemes() { rebuild() }

    var isDragging: Bool { trackingWidget != nil }

    public override func themeChanged() { rebuild() }

    public override func contentScroll(dx: Double, dy: Double) {
        list.scrollBy(dy < 0 ? 1 : (dy > 0 ? -1 : 0))
        redraw()
    }

    public override func keyDown(_ e: KeyEvent) -> Bool {
        if e.key == .escape || (e.key == .char("w") && e.mods.contains(.command)) { requestClose(); return true }
        return super.keyDown(e)
    }
}

/// The Open Theme dialog: a browser window that shows theme files, with
/// Open and Cancel buttons.
public final class ChooserPanel: BrowserPanel {
    var buttons: [Button] = []
    var pressedButton: Button?

    public override init(desk: Desk, folder: URL) {
        super.init(desk: desk, folder: folder)
        mode = .list
        setContentSize(470, 330)
        layoutButtons()
    }

    public override var footerH: Int { 44 }

    public override var windowTitle: String { "Open Theme" }

    func layoutButtons() {
        let y = contentH - 31
        let open = Button("Open", IRect(contentW - 86, y, 72, 20), isDefault: true) { [weak self] in self?.choose() }
        let cancel = Button("Cancel", IRect(contentW - 176, y, 72, 20)) { [weak self] in self?.requestClose() }
        cancel.isCancel = true
        let up = Button("Enclosing Folder", IRect(14, y, 140, 20)) { [weak self] in self?.goEnclosing() }
        buttons = [up, cancel, open]
        updateButtons()
    }

    func updateButtons() {
        let sel = visible.filter { selection.contains($0.url) }
        buttons.last?.enabled = sel.count == 1
        buttons.first?.enabled = folder.path != "/"
    }

    public override func contentResized() {
        super.contentResized()
        layoutButtons()
    }

    public override func reload() {
        super.reload()
        updateButtons()
    }

    public override func filter(_ items: [FileItem]) -> [FileItem] {
        items.filter { $0.isDirectory || ThemeLibrary.isThemeFile($0.url) }
    }

    public override func drawFooter(_ c: inout Bitmap) {
        let y0 = contentH - footerH
        c.fill(0, y0 + 1, contentW, footerH - 1, theme.dialogBackground)
        updateButtons()
        for b in buttons { b.draw(&c, theme, active: active) }
    }

    public override func openFile(_ it: FileItem) { finish(it.url) }

    func choose() {
        let sel = visible.filter { selection.contains($0.url) }
        guard sel.count == 1 else { return }
        if sel[0].isDirectory { navigate(to: sel[0].url) } else { finish(sel[0].url) }
    }

    func finish(_ u: URL) {
        desk.close(self)
        desk.addTheme(u)
    }

    public override func contentMouseDown(x: Int, y: Int, clicks: Int, mods: Mods, right: Bool) {
        if y >= contentH - footerH {
            if let b = buttons.first(where: { $0.enabled && $0.hit(x, y) }) { b.pressed = true; pressedButton = b; redraw() }
            return
        }
        super.contentMouseDown(x: x, y: y, clicks: clicks, mods: mods, right: right)
        updateButtons()
    }

    public override func contentMouseDragged(x: Int, y: Int, mods: Mods) {
        if let b = pressedButton { let p = b.hit(x, y); if p != b.pressed { b.pressed = p; redraw() }; return }
        super.contentMouseDragged(x: x, y: y, mods: mods)
    }

    public override func contentMouseUp(x: Int, y: Int, mods: Mods) {
        if let b = pressedButton {
            pressedButton = nil
            let fire = b.pressed
            b.pressed = false; redraw()
            if fire { b.action() }
            return
        }
        super.contentMouseUp(x: x, y: y, mods: mods)
    }

    public override func keyDown(_ e: KeyEvent) -> Bool {
        switch e.key {
        case .returnKey: choose(); return true
        case .escape: requestClose(); return true
        default:
            let r = super.keyDown(e)
            updateButtons()
            return r
        }
    }

    public override var canRename: Bool { false }

    public override func canPerform(_ c: Command) -> Bool {
        [.closeWindow, .open, .enclosing, .back, .forward, .asIcons, .asList, .selectAll].contains(c) && super.canPerform(c)
    }

    public override func contextMenu(_ x: Int, _ y: Int) {}
}
