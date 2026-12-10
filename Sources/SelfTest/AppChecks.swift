import Foundation
import ThemeKit
import FMCore
import FMUI

/// Stands in for the Mac app: keeps window positions, runs delayed work on
/// request, and draws everything onto one picture of a screen.
final class TestHost: DeskHost {
    var positions: [ObjectIdentifier: (x: Int, y: Int)] = [:]
    var order: [Panel] = []
    var pending: [(Double, () -> Void)] = []
    var pasteboard: [URL] = []
    var opened: [URL] = []
    var dragged: [URL] = []
    var beeps = 0
    var next = (x: 30, y: 40)
    let screenSize = (w: 1000, h: 640)

    func show(_ panel: Panel, placement: Placement) {
        order.append(panel)
        let s = panel.size
        switch placement {
        case .cascade:
            positions[ObjectIdentifier(panel)] = next
            next = (next.x + 24, next.y + 24)
        case .centered(let over):
            if let o = over, let p = positions[ObjectIdentifier(o)] {
                positions[ObjectIdentifier(panel)] = (p.x + (o.size.w - s.w) / 2, p.y + 40)
            } else {
                positions[ObjectIdentifier(panel)] = ((screenSize.w - s.w) / 2, (screenSize.h - s.h) / 3)
            }
        case .attached(let parent, let x, let y):
            let p = positions[ObjectIdentifier(parent)] ?? (0, 0)
            positions[ObjectIdentifier(panel)] = (p.x + x, p.y + y)
        }
        if !panel.isMenu { for q in order where q !== panel { q.setActive(false) }; panel.setActive(true) }
    }
    func close(_ panel: Panel) {
        order.removeAll { $0 === panel }
        if let last = order.last(where: { !$0.isMenu }), !last.active, !panel.isMenu { last.setActive(true) }
    }
    func redraw(_ panel: Panel) {}
    func resize(_ panel: Panel) {}
    func bringToFront(_ panel: Panel) {
        order.removeAll { $0 === panel }; order.append(panel); panel.setActive(true)
    }
    var minimized: [Panel] = []
    func minimize(_ panel: Panel) -> Bool { minimized.append(panel); return true }
    func dragWindow(_ panel: Panel) {}
    func beginFileDrag(_ urls: [URL], from panel: Panel, image: Bitmap, x: Int, y: Int) { dragged = urls }
    func openInDefaultApp(_ url: URL) { opened.append(url) }
    func writePasteboard(_ urls: [URL]) { pasteboard = urls }
    func readPasteboard() -> [URL] { pasteboard }
    func beep() { beeps += 1 }
    func after(_ seconds: Double, _ f: @escaping () -> Void) { pending.append((seconds, f)) }
    func scaleChanged() {}
    func menuStateChanged() {}

    /// Runs delayed work that's due within `upTo` seconds (not the 2-second poll).
    func runPending(upTo: Double = 1) {
        let due = pending.filter { $0.0 <= upTo }
        pending.removeAll { $0.0 <= upTo }
        for d in due { d.1() }
    }

    func position(_ p: Panel) -> (x: Int, y: Int) { positions[ObjectIdentifier(p)] ?? (0, 0) }

    /// Clicks at a point of a panel, in window coordinates.
    func click(_ p: Panel, _ x: Int, _ y: Int, clicks: Int = 1, mods: Mods = [], right: Bool = false) {
        p.mouseDown(x: x, y: y, clicks: clicks, mods: mods, right: right)
        p.mouseUp(x: x, y: y, mods: mods)
    }

    func type(_ p: Panel, _ s: String) { for ch in s { p.keyDown(KeyEvent(.char(String(ch)))) } }

    func screen(_ theme: Theme) -> Bitmap {
        var img = Bitmap(width: screenSize.w, height: screenSize.h, fill: RGB(0x66, 0x66, 0x99).argb)
        if let p = QuickDraw.ppat(theme.fork["ppat", 16]?.data ?? []) { img.tile(p, 0, 0, img.width, img.height) }
        for p in order { let pos = position(p); img.draw(p.render(), at: pos.x, pos.y) }
        return img
    }
}

var shotsDir: URL? = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1]) : nil

func shot(_ host: TestHost, _ desk: Desk, _ name: String, scale: Double = 2) {
    guard let dir = shotsDir else { return }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let img = host.screen(desk.theme)
    try? Data(PNG.encode(img.scaled(by: scale))).write(to: dir.appendingPathComponent(name + ".png"))
}

/// A folder of sample files, and a Desk showing it.
struct AppFixture {
    let root: URL
    let docs: URL
    let host = TestHost()
    let desk: Desk

    init() throws {
        let fm = FileManager.default
        root = fm.temporaryDirectory.appendingPathComponent("y2kfm-check-\(UUID().uuidString)")
        docs = root.appendingPathComponent("Documents")
        try fm.createDirectory(at: docs.appendingPathComponent("Holiday Photos"), withIntermediateDirectories: true)
        try fm.createDirectory(at: docs.appendingPathComponent("Projects/Website"), withIntermediateDirectories: true)
        try fm.createDirectory(at: docs.appendingPathComponent("Y2KFM.app/Contents"), withIntermediateDirectories: true)
        for (n, size) in [("Notes.txt", 2_000), ("Report 1999.pdf", 230_000), ("Budget.xls", 41_000),
                          (".hidden settings", 100), ("Holiday Photos/Beach.jpg", 1_400_000),
                          ("Holiday Photos/Sunset.jpg", 980_000), ("Projects/Plan.txt", 5_000)] {
            try Data(repeating: 65, count: size).write(to: docs.appendingPathComponent(n))
        }
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let lib = ThemeLibrary(folder: root.appendingPathComponent("Library"),
                               builtIn: repo.appendingPathComponent("Themes/Studio Gray.sit"))
        let defaults = UserDefaults(suiteName: "y2kfm-check-\(UUID().uuidString)")!
        desk = Desk(library: lib, defaults: defaults)
        desk.host = host
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }
}

struct AppChecks {
    func testBrowsing() throws {
        let f = try AppFixture()
        defer { f.cleanUp() }
        let b = f.desk.openBrowser(f.docs)
        check(b.items.map(\.name) == ["Budget.xls", "Holiday Photos", "Notes.txt", "Projects", "Report 1999.pdf", "Y2KFM.app"],
              "\(b.items.map(\.name))")
        check(b.items.first { $0.name == "Y2KFM.app" }?.iconKind == .application)
        check(b.title == "Documents")
        f.desk.perform(.showHidden)
        check(b.items.count == 7)
        f.desk.perform(.showHidden)
        check(b.items.count == 6)
        // extensions hidden
        f.desk.perform(.showExtensions)
        check(b.items[2].displayName(showExtension: f.desk.settings.showExtensions) == "Notes")
        f.desk.perform(.showExtensions)
        // double-click a folder: same window by default
        let (x, y) = iconCenter(b, "Holiday Photos")
        f.host.click(b, x, y, clicks: 1); f.host.click(b, x, y, clicks: 2)
        check(b.folder.lastPathComponent == "Holiday Photos")
        check(b.items.count == 2)
        f.desk.perform(.back)
        check(b.folder.lastPathComponent == "Documents")
        check(b.selection.isEmpty)
        // the toolbar: Forward, then Up; a pressed button looks pressed
        func toolCenter(_ i: Int) -> (Int, Int) { let r = b.toolRect(i); return b.fromContent(r.x + r.w / 2, r.y + r.h / 2) }
        let (fx, fy) = toolCenter(1)
        let before = b.render()
        b.mouseDown(x: fx, y: fy, clicks: 1, mods: [])
        check(b.render().pixels != before.pixels, "Forward button changes when pressed")
        b.mouseUp(x: fx, y: fy, mods: [])
        check(b.folder.lastPathComponent == "Holiday Photos", "toolbar Forward")
        let (ux, uy) = toolCenter(2)
        f.host.click(b, ux, uy)
        check(b.folder.lastPathComponent == "Documents", "toolbar Up")
        let (bx, by) = toolCenter(0)
        f.host.click(b, bx, by)
        check(b.folder.lastPathComponent == "Holiday Photos", "toolbar Back")
        f.host.click(b, ux, uy)
        // the title bar boxes: each changes when pressed; collapse minimizes, close closes
        let l = b.frameLayout()
        for box in [l.closeBox, l.zoomBox, l.collapseBox] {
            guard let r = box else { check(false, "box missing"); continue }
            let img0 = b.render()
            b.mouseDown(x: r.x + r.w / 2, y: r.y + r.h / 2, clicks: 1, mods: [])
            check(b.render().pixels != img0.pixels, "box changes when pressed")
            b.mouseDragged(x: r.x + r.w + 40, y: r.y + 60, mods: [])     // slide off: nothing happens
            b.mouseUp(x: r.x + r.w + 40, y: r.y + 60, mods: [])
        }
        check(f.desk.browsers.contains { $0 === b }, "sliding off a box does nothing")
        if let r = l.collapseBox { f.host.click(b, r.x + r.w / 2, r.y + r.h / 2) }
        check(f.host.minimized.last === b, "collapse box minimizes")
        f.desk.update { $0.collapseRollsUp = true }
        if let r = l.collapseBox { f.host.click(b, r.x + r.w / 2, r.y + r.h / 2) }
        check(b.collapsed, "collapse box rolls up when Settings says so")
        if let r = b.frameLayout().collapseBox { f.host.click(b, r.x + r.w / 2, r.y + r.h / 2) }
        check(!b.collapsed)
        f.desk.update { $0.collapseRollsUp = false }
        // double-click a file: opens in its app
        let (nx, ny) = iconCenter(b, "Notes.txt")
        f.host.click(b, nx, ny, clicks: 2)
        check(f.host.opened.last?.lastPathComponent == "Notes.txt")
        // open folders in new windows
        f.desk.update { $0.openFoldersInNewWindows = true }
        f.host.click(b, x, y, clicks: 2)
        check(f.desk.browsers.count == 2)
        // typing selects
        f.host.bringToFront(b)
        f.host.type(b, "re")
        check(b.selection.first?.lastPathComponent == "Report 1999.pdf")
        f.host.runPending()
        shot(f.host, f.desk, "app-icons")
    }

    func testListView() throws {
        let f = try AppFixture()
        defer { f.cleanUp() }
        let b = f.desk.openBrowser(f.docs)
        f.desk.perform(.asList)
        check(b.mode == .list)
        // the disclosure triangle opens a folder in place
        let row = b.visible.firstIndex { $0.name == "Holiday Photos" }!
        let (wx, wy) = b.fromContent(8, 27 + 21 + 17 + 2 + row * 19 + 9)
        f.host.click(b, wx, wy)
        check(b.visible.count == 8, "\(b.visible.count)")
        // sort by size from the header
        let (hx, hy) = b.fromContent(b.nameWidth + 170 + 20, 27 + 21 + 8)
        f.host.click(b, hx, hy)
        check(b.sortKey == .size)
        check(b.items.first?.name == "Report 1999.pdf", "\(b.items.first?.name ?? "")")
        f.host.click(b, b.fromContent(b.nameWidth + 20, 27 + 21 + 8).0, b.fromContent(0, 27 + 21 + 8).1)   // back to date
        f.desk.perform(.sortByName)
        let photos = b.visible.firstIndex { $0.name == "Beach.jpg" }!
        let (px, py) = b.fromContent(60 + 16, 27 + 21 + 17 + 2 + photos * 19 + 9)
        f.host.click(b, px, py)
        // drag the Name column's border to widen it; the sort doesn't change
        let w0 = b.nameWidth, asc = b.sortAscending
        let (bx, by) = b.fromContent(w0, 27 + 21 + 8)
        check(b.pointer(x: bx, y: by) == .resizeColumn, "resize pointer on the border")
        b.mouseDown(x: bx, y: by, clicks: 1, mods: [])
        b.mouseDragged(x: bx + 60, y: by, mods: [])
        b.mouseUp(x: bx + 60, y: by, mods: [])
        check(b.nameWidth == w0 + 60, "name column \(b.nameWidth)")
        check(f.desk.settings.columnWidths["name"] == w0 + 60)
        check(b.sortKey == .name && b.sortAscending == asc, "resizing doesn't sort")
        // double-click the Date column's border: it fits its longest entry
        let (kx, ky) = b.fromContent(b.nameWidth + 170, 27 + 21 + 8)
        b.mouseDown(x: kx, y: ky, clicks: 2, mods: [])
        b.mouseUp(x: kx, y: ky, mods: [])
        check(f.desk.settings.columnWidths["date"].map { $0 < 170 } ?? false, "Date fitted: \(f.desk.settings.columnWidths)")
        // a narrow date column shows the date without the time
        f.desk.update { $0.columnWidths["date"] = 100 }
        shot(f.host, f.desk, "app-list")
    }

    func testFileOperations() throws {
        let f = try AppFixture()
        defer { f.cleanUp() }
        let b = f.desk.openBrowser(f.docs)
        let fm = FileManager.default
        // new folder, renamed by typing
        f.desk.perform(.newFolder)
        check(fm.fileExists(atPath: f.docs.appendingPathComponent("untitled folder").path))
        check(b.editing != nil)
        b.keyDown(KeyEvent(.char("a"), .command))
        f.host.type(b, "Letters")
        b.keyDown(KeyEvent(.returnKey))
        check(fm.fileExists(atPath: f.docs.appendingPathComponent("Letters").path))
        check(b.selection.first?.lastPathComponent == "Letters")
        // undo the rename, then the new folder
        f.desk.perform(.undo)
        check(fm.fileExists(atPath: f.docs.appendingPathComponent("untitled folder").path))
        // duplicate
        b.select([f.docs.appendingPathComponent("Notes.txt")])
        f.desk.perform(.duplicate)
        check(fm.fileExists(atPath: f.docs.appendingPathComponent("Notes copy.txt").path))
        check(b.selection.first?.lastPathComponent == "Notes copy.txt")
        // rename with extensions hidden keeps the extension
        f.desk.update { $0.showExtensions = false }
        b.startRename()
        // during a rename the menu bar's Select All selects the name, and file Copy is off
        check(!f.desk.canPerform(.copy), "file copy off while renaming")
        f.desk.perform(.selectAll)
        check(b.editing != nil, "still renaming after Select All")
        f.host.type(b, "Memo")
        b.keyDown(KeyEvent(.returnKey))
        check(fm.fileExists(atPath: f.docs.appendingPathComponent("Memo.txt").path))
        f.desk.update { $0.showExtensions = true }
        // a clashing name is refused with an alert
        b.select([f.docs.appendingPathComponent("Memo.txt")])
        b.startRename()
        b.keyDown(KeyEvent(.char("a"), .command))
        f.host.type(b, "Budget.xls")
        b.keyDown(KeyEvent(.returnKey))
        check(f.desk.panels.contains { $0 is AlertPanel })
        shot(f.host, f.desk, "app-alert")
        (f.desk.panels.last as? AlertPanel)?.keyDown(KeyEvent(.returnKey))
        f.host.runPending()
        check(!f.desk.panels.contains { $0 is AlertPanel })
        // copy and paste a folder into another, through the background job
        b.select([f.docs.appendingPathComponent("Projects")])
        f.desk.perform(.copy)
        let target = f.docs.appendingPathComponent("Holiday Photos")
        f.desk.transfer(f.host.readPasteboard(), to: target, move: false)
        spin { fm.fileExists(atPath: target.appendingPathComponent("Projects/Website").path) }
        check(fm.fileExists(atPath: target.appendingPathComponent("Projects/Plan.txt").path))
        // the job finishes on the main thread
        spin { f.desk.canPerform(.undo) && f.desk.undoTitle == "Undo Copy" }
        check(f.desk.undoTitle == "Undo Copy", f.desk.undoTitle)
        // FileJob on its own: a clash, kept both
        let job = FileJob(sources: [f.docs.appendingPathComponent("Notes.txt")], destination: f.docs, isMove: false)
        _ = job
        let src = f.docs.appendingPathComponent("Holiday Photos/Beach.jpg")
        let job2 = FileJob(sources: [src], destination: target, isMove: false)
        var asked = 0
        _ = try job2.run(progress: { _ in }, conflict: { _ in asked += 1; return (.keepBoth, false) })
        check(asked == 1)
        check(fm.fileExists(atPath: target.appendingPathComponent("Beach 2.jpg").path))
        // moving a folder into itself is refused
        let job3 = FileJob(sources: [f.docs.appendingPathComponent("Projects")],
                           destination: f.docs.appendingPathComponent("Projects/Website"), isMove: true)
        check((try? job3.run(progress: { _ in }, conflict: { _ in (.stop, false) })) == nil)
    }

    func testDialogs() throws {
        let f = try AppFixture()
        defer { f.cleanUp() }
        let b = f.desk.openBrowser(f.docs)
        f.desk.perform(.asList)
        // a contextual menu on a file
        let i = b.visible.firstIndex { $0.name == "Notes.txt" }!
        let (x, y) = b.fromContent(60, 27 + 21 + 17 + 2 + i * 19 + 9)
        b.mouseDown(x: x, y: y, clicks: 1, mods: [], right: true)
        check(f.desk.menu != nil)
        if let m = f.desk.menu {
            m.track(x: 20, y: 2 + 18 * 4 + 9 + 4, down: false, up: false)   // hover "Duplicate"
            shot(f.host, f.desk, "app-menu")
            m.finish(nil)
        }
        b.mouseUp(x: x, y: y, mods: [])
        check(f.desk.menu == nil)
        // the conflict question and the progress window
        let p = ProgressPanel(desk: f.desk, verb: "Copying") {}
        f.desk.show(p, placement: .centered(over: b))
        p.update(name: "Holiday Photos", done: 23, total: 61)
        let a = AlertPanel(desk: f.desk, message: "An item named “Notes.txt” already exists in this location. Do you want to replace it with the one you're copying?",
                           buttons: [("Replace", .default), ("Keep Both", .normal), ("Skip", .normal), ("Stop", .cancel)],
                           checkBox: "Apply to all") { _, _ in }
        f.desk.show(a, placement: .centered(over: nil))
        shot(f.host, f.desk, "app-conflict")
        check(!f.desk.canPerform(.newFolder))        // the question comes first
        a.keyDown(KeyEvent(.escape))
        f.host.runPending()
        f.desk.close(p)
    }

    func testSettingsAndThemes() throws {
        let f = try AppFixture()
        defer { f.cleanUp() }
        _ = f.desk.openBrowser(f.docs)
        f.desk.perform(.settings)
        guard let s = f.desk.panels.last as? SettingsPanel else { check(false, "no settings window"); return }
        check(f.desk.theme.name == "Studio Gray")
        // pick the Emerald accent from the pop-up
        let emerald = f.desk.theme.accents.firstIndex { $0.name == "Emerald" }!
        f.desk.useAccent(emerald)
        check(f.desk.settings.accents[ThemeLibrary.builtInID] == emerald)
        check(f.desk.theme.accent?.name == "Emerald")
        // add a theme from a file, as Open Theme… does
        let copy = f.root.appendingPathComponent("My Theme.sit")
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        try FileManager.default.copyItem(at: repo.appendingPathComponent("Themes/Studio Gray.sit"), to: copy)
        f.desk.addTheme(copy)
        check(f.desk.library.all.count == 2)
        check(f.desk.settings.themeID != ThemeLibrary.builtInID)
        f.desk.useTheme(ThemeLibrary.builtInID)
        // a broken file is refused
        try Data("not a theme".utf8).write(to: f.root.appendingPathComponent("broken.sit"))
        f.desk.addTheme(f.root.appendingPathComponent("broken.sit"))
        check(f.desk.panels.contains { $0 is AlertPanel })
        if let a = f.desk.panels.last as? AlertPanel { f.desk.close(a) }
        // the window size slider
        f.desk.update { $0.scale = 1.5 }
        check(Settings.load(f.desk.settingsDefaults).scale == 1.5)
        f.host.bringToFront(s)
        shot(f.host, f.desk, "app-settings")
        // the Open Theme dialog lists only folders and theme files
        f.desk.perform(.openTheme)
        if let c = f.desk.panels.last as? ChooserPanel {
            c.navigate(to: f.root)
            check(c.items.map(\.name).sorted() == ["Documents", "Library", "My Theme.sit", "broken.sit"], "\(c.items.map(\.name))")
            c.select([copy])
            shot(f.host, f.desk, "app-open-theme")
        } else { check(false, "no Open Theme window") }
    }

    func iconCenter(_ b: BrowserPanel, _ name: String) -> (Int, Int) {
        let i = b.items.firstIndex { $0.name == name }!
        let cols = max(1, (b.contentW - 15 - 8) / 80)
        return b.fromContent(4 + (i % cols) * 80 + 40, 27 + 21 + 6 + (i / cols) * 66 + 18)
    }

    /// Runs the main queue until `done` or two seconds pass.
    func spin(_ done: () -> Bool) {
        let end = Date().addingTimeInterval(2)
        while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
}
