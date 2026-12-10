import Foundation
import ThemeKit
import FMCore

/// A folder window, in icon or list view.
open class BrowserPanel: Panel {
    public private(set) var folder: URL
    public internal(set) var mode: ViewMode
    public internal(set) var sortKey: SortKey
    public internal(set) var sortAscending: Bool
    public internal(set) var items: [FileItem] = []
    public internal(set) var selection: Set<URL> = []
    var children: [URL: [FileItem]] = [:]
    var expanded: Set<URL> = []
    var rows: [(item: FileItem, depth: Int)] = []
    var anchor: URL?
    var scrollX = 0, scrollY = 0
    var backStack: [URL] = [], forwardStack: [URL] = []
    var available: Int64?
    var stamp: [URL: Date] = [:]
    public internal(set) var editing: (url: URL, edit: TextEdit)?
    var dropTarget: URL?
    var loadError: String?

    // mouse state
    enum Part { case body, vbar, hbar, header(Int), toolbar }
    var down: (x: Int, y: Int, item: URL?, onName: Bool, wasOnlySelected: Bool)?
    var marquee: (x0: Int, y0: Int, x1: Int, y1: Int, base: Set<URL>)?
    var scrollPress: (vertical: Bool, part: Int, grab: Int)?   // part: 1 back, 2 forward, 3 thumb, 4 page back, 5 page forward
    var renameTicket = 0
    var typed = "", typedAt = Date.distantPast

    // geometry
    let toolbarH = 27, placardH = 21, headerH = 17
    /// The toolbar's Back, Forward and Enclosing Folder buttons; pressed one, and whether the mouse is on it.
    var toolPress: (i: Int, inside: Bool)?
    static let toolCommands: [Command] = [.back, .forward, .enclosing]
    public func toolRect(_ i: Int) -> IRect { IRect(6 + i * 33 + (i == 2 ? 6 : 0), 3, 30, 20) }
    let cellW = 80, cellH = 66, rowH = 19
    /// Column widths: dragged by the user (kept in Settings), else these defaults.
    /// While a border is being dragged the new width lives in `liveWidths`.
    var liveWidths: [String: Int] = [:]
    var columnResize: (key: String, startX: Int, startW: Int)?
    static let columnKeys = ["name", "date", "size", "kind"]
    static let columnMin = ["name": 80, "date": 60, "size": 40, "kind": 50]
    func storedWidth(_ k: String) -> Int? { liveWidths[k] ?? desk.settings.columnWidths[k] }
    var dateW: Int { storedWidth("date") ?? 170 }
    var sizeW: Int { storedWidth("size") ?? 70 }
    var kindW: Int { storedWidth("kind") ?? 130 }

    public init(desk: Desk, folder: URL) {
        self.folder = folder.canonical
        mode = desk.settings.defaultView
        sortKey = desk.settings.sortKey
        sortAscending = desk.settings.sortAscending
        let big = mode == .list
        super.init(desk: desk, kind: .document, title: BrowserPanel.title(for: folder),
                   width: big ? 540 : 440, height: big ? 327 : 287)
        minW = 200; minH = 150
        reload()
    }

    open var windowTitle: String { BrowserPanel.title(for: folder) }

    static func title(for u: URL) -> String {
        let n = FileManager.default.displayName(atPath: u.path)
        return n.isEmpty || n == "/" ? "Computer" : n
    }

    // MARK: layout

    open var footerH: Int { 0 }
    var bodyTop: Int { toolbarH + placardH + (mode == .list ? headerH : 0) }
    var bodyW: Int { max(1, contentW - 15) }
    var bodyH: Int { max(1, contentH - footerH - 15 - bodyTop) }
    var columns: Int { max(1, (bodyW - 8) / cellW) }
    var nameW: Int { storedWidth("name") ?? max(180, bodyW - (dateW + sizeW + kindW)) }
    public var nameWidth: Int { nameW }
    var docW: Int { mode == .icons ? bodyW : nameW + dateW + sizeW + kindW }
    var docH: Int {
        mode == .icons ? (items.count + columns - 1) / columns * cellH + 8 : rows.count * rowH + 4
    }
    var vbar: IRect { IRect(contentW - 15, bodyTop - 1, 16, contentH - footerH - 15 - (bodyTop - 1) + 1) }
    var hbar: IRect { IRect(-1, contentH - footerH - 15, contentW - 15 + 2, 16) }
    open override var growBoxRect: IRect? { IRect(contentW - 15, contentH - footerH - 15, 15, 15) }

    /// The order items appear in.
    public var visible: [FileItem] { mode == .icons ? items : rows.map(\.item) }

    func clampScroll() {
        scrollY = max(0, min(scrollY, docH - bodyH))
        scrollX = max(0, min(scrollX, docW - bodyW))
    }

    open override func contentResized() { clampScroll() }

    // MARK: loading

    open func filter(_ items: [FileItem]) -> [FileItem] { items }

    func list(_ u: URL) -> [FileItem] {
        let raw = (try? Listing.items(in: u, showHidden: desk.settings.showHidden)) ?? []
        return Listing.sorted(filter(raw), by: sortKey, ascending: sortAscending)
    }

    public func reload() {
        do {
            let raw = try Listing.items(in: folder, showHidden: desk.settings.showHidden)
            items = Listing.sorted(filter(raw), by: sortKey, ascending: sortAscending)
            loadError = nil
        } catch {
            items = []
            loadError = "This folder can't be opened. On a Mac, Y2KFM may need permission: System Settings ▸ Privacy & Security ▸ Files and Folders."
        }
        expanded = expanded.filter { FileManager.default.fileExists(atPath: $0.path) }
        children = [:]
        for e in expanded { children[e] = list(e) }
        selection = Set(selection.map(\.canonical))
        rebuildRows()
        let present = Set(visible.map(\.url))
        selection = selection.filter { present.contains($0) }
        available = Listing.availableSpace(at: folder)
        stamp = [:]
        for u in [folder] + Array(expanded) { stamp[u] = BrowserPanel.modDate(u) }
        clampScroll()
        title = windowTitle
        redraw()
    }

    static func modDate(_ u: URL) -> Date? {
        (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    func reloadIfChanged() {
        if editing != nil { return }
        for (u, d) in stamp where BrowserPanel.modDate(u) != d { reload(); return }
    }

    func rebuildRows() {
        rows = []
        func add(_ list: [FileItem], _ depth: Int) {
            for it in list {
                rows.append((it, depth))
                if it.isDirectory, expanded.contains(it.url), let c = children[it.url] { add(c, depth + 1) }
            }
        }
        add(items, 0)
    }

    // MARK: navigation

    public func navigate(to raw: URL, remember: Bool = true, select rawSel: URL? = nil) {
        let u = raw.canonical, select = rawSel?.canonical
        guard u != folder else { return }
        commitRename()
        if remember { backStack.append(folder); forwardStack = [] }
        folder = u
        selection = select.map { [$0] } ?? []
        expanded = []
        scrollX = 0; scrollY = 0
        reload()
        if let s = select { reveal(s) }
        desk.host?.menuStateChanged()
    }

    func open(_ it: FileItem, newWindow: Bool = false) {
        if it.isDirectory {
            if newWindow || desk.settings.openFoldersInNewWindows { desk.openBrowser(it.url, from: self) }
            else { navigate(to: it.url) }
        } else {
            openFile(it)
        }
    }

    open func openFile(_ it: FileItem) { desk.host?.openInDefaultApp(it.url) }

    func goEnclosing() {
        let parent = folder.deletingLastPathComponent()
        guard parent.path != folder.path else { desk.host?.beep(); return }
        if desk.settings.openFoldersInNewWindows && !(self is ChooserPanel) {
            let b = desk.openBrowser(parent, from: self)
            b.select([folder])
        } else {
            navigate(to: parent, select: folder)
        }
    }

    public func select(_ raw: [URL]) {
        let urls = raw.map(\.canonical)
        selection = Set(urls)
        anchor = urls.last
        if let u = urls.last { reveal(u) }
        redraw()
        desk.host?.menuStateChanged()
    }

    // MARK: item geometry (document coordinates)

    func iconCell(_ i: Int) -> IRect { IRect(4 + (i % columns) * cellW, 6 + (i / columns) * cellH, cellW, cellH) }

    func iconRect(_ i: Int) -> IRect {
        let c = iconCell(i)
        return IRect(c.x + (cellW - 32) / 2, c.y + 2, 32, 32)
    }

    func labelRect(_ i: Int, _ it: FileItem) -> IRect {
        let c = iconCell(i)
        let name = font.truncated(it.displayName(showExtension: desk.settings.showExtensions), to: cellW - 6)
        let w = font.width(name) + 4
        return IRect(c.x + (cellW - w) / 2, c.y + 37, w, 15)
    }

    func rowRect(_ i: Int) -> IRect { IRect(0, 2 + i * rowH, docW, rowH) }

    func nameRect(_ i: Int) -> IRect {
        let r = rows[i]
        let name = r.item.displayName(showExtension: desk.settings.showExtensions)
        let x = 41 + r.depth * 16
        return IRect(x, 2 + i * rowH + 2, min(font.width(name) + 6, nameW - x - 4), 15)
    }

    func index(of u: URL) -> Int? { visible.firstIndex { $0.url == u } }

    /// The item under a point of the document, and whether it's on its name.
    func item(atDoc x: Int, _ y: Int) -> (Int, onName: Bool)? {
        if mode == .icons {
            for (i, it) in items.enumerated() {
                if iconRect(i).contains(x, y) { return (i, false) }
                if labelRect(i, it).contains(x, y) { return (i, true) }
            }
            return nil
        }
        let i = (y - 2) / rowH
        guard y >= 2, i >= 0, i < rows.count, x < docW else { return nil }
        return (i, nameRect(i).contains(x, y))
    }

    func itemRect(_ i: Int) -> IRect { mode == .icons ? iconCell(i) : rowRect(i) }

    func reveal(_ u: URL) {
        guard let i = index(of: u) else { return }
        let r = itemRect(i)
        if r.y < scrollY { scrollY = r.y - 2 }
        if r.maxY > scrollY + bodyH { scrollY = r.maxY - bodyH + 2 }
        clampScroll()
    }

    // MARK: drawing

    open override func drawContent(_ c: inout Bitmap) {
        let t = theme
        let ink = active ? t.text : t.dimText
        drawToolbar(&c, ink)
        // the info placard
        c.draw(t.placard(width: contentW, height: placardH - 1, active: active), at: 0, toolbarH)
        let info = loadError == nil
            ? "\(Format.items(items.count)), \(available.map { Format.size($0) } ?? "—") available" : "Can't open"
        c.text(info, in: IRect(4, toolbarH + 2, contentW - 8, 16), ink, centered: true)
        c.fill(0, toolbarH + placardH - 1, contentW, 1, active ? t.chrome.outline : RGB(0x88, 0x88, 0x88))

        if mode == .list { drawHeader(&c, ink) }

        var body = Bitmap(width: bodyW, height: bodyH, fill: t.content.argb)
        if let e = loadError {
            var y = 10
            for line in wrap(e, width: bodyW - 20) { body.text(line, 10, y, t.dimText); y += 16 }
        } else if mode == .icons { drawIcons(&body) } else { drawList(&body) }
        // the drop target: the window itself
        if let d = dropTarget, d == folder {
            body.frameRect(0, 0, bodyW, bodyH, t.selection); body.frameRect(1, 1, bodyW - 2, bodyH - 2, t.selection)
        }
        if let m = marquee {
            body.dottedRect(min(m.x0, m.x1) - scrollX, min(m.y0, m.y1) - scrollY,
                            abs(m.x1 - m.x0) + 1, abs(m.y1 - m.y0) + 1, .black)
        }
        c.draw(body, at: 0, bodyTop)

        // scroll bars overlap the content's edge; the grow box in the corner
        let vb = vbar, hb = hbar
        let vt: Double? = docH > bodyH ? Double(scrollY) / Double(docH - bodyH) : nil
        let ht: Double? = docW > bodyW ? Double(scrollX) / Double(docW - bodyW) : nil
        let vp = scrollPress.map { $0.vertical && $0.part <= 3 ? $0.part : 0 } ?? 0
        let hp = scrollPress.map { !$0.vertical && $0.part <= 3 ? $0.part : 0 } ?? 0
        c.draw(t.scrollBar(vertical: true, length: vb.h, thumb: vt, active: active, pressedPart: vp), at: vb.x, vb.y)
        c.draw(t.scrollBar(vertical: false, length: hb.w, thumb: ht, active: active, pressedPart: hp), at: hb.x, hb.y)
        if let gb = t.growBox(active: active), let g = growBoxRect { c.draw(gb, at: g.x, g.y) }
        drawFooter(&c)
    }

    open func drawFooter(_ c: inout Bitmap) {}

    /// The toolbar: Back, Forward and Enclosing Folder buttons, then where this folder is.
    func drawToolbar(_ c: inout Bitmap, _ ink: RGB) {
        let t = theme
        c.draw(t.placard(width: contentW, height: toolbarH - 1, active: active), at: 0, 0)
        c.fill(0, toolbarH - 1, contentW, 1, active ? t.chrome.outline : RGB(0x88, 0x88, 0x88))
        for i in 0..<3 {
            let r = toolRect(i)
            let enabled = canPerform(BrowserPanel.toolCommands[i]) && active
            let state: ControlState = !enabled ? .disabled : (toolPress.map { $0.i == i && $0.inside } ?? false) ? .pressed : .normal
            c.draw(t.pushButton(width: r.w, height: r.h, state: state), at: r.x, r.y)
            let col = t.buttonTextColor(state)
            let cx = r.x + r.w / 2, cy = r.y + r.h / 2
            switch i {
            case 0:     // ◀
                for k in 0..<5 { c.fill(cx - 3 + k, cy - k, 1, k * 2 + 1, col) }
            case 1:     // ▶
                for k in 0..<5 { c.fill(cx + 2 - k, cy - k, 1, k * 2 + 1, col) }
            default:    // ▲ on a stem: up a folder
                for k in 0..<5 { c.fill(cx - k, cy - 5 + k, k * 2 + 1, 1, col) }
                c.fill(cx - 1, cy, 3, 5, col)
            }
        }
        // the folder's path, home shortened to ~
        let x = toolRect(2).maxX + 10
        var path = folder.path
        let home = FileManager.default.homeDirectoryForCurrentUser.canonical.path
        if path == home { path = "~" } else if path.hasPrefix(home + "/") { path = "~" + path.dropFirst(home.count) }
        let room = contentW - x - 6
        if room > 20 {
            // too long: drop leading folders, so the end of the path stays
            var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            var shown = path
            while font.width(shown) > room && parts.count > 2 {
                parts.removeFirst()
                shown = "…/" + parts.joined(separator: "/")
            }
            c.text(font.truncated(shown, to: room), in: IRect(x, 6, room, 16), active ? ink : theme.dimText)
        }
    }

    open override func contentPointer(x: Int, y: Int) -> PointerShape {
        if columnResize != nil { return .resizeColumn }
        if case .header(let hx)? = part(x, y), columnBorder(at: hx) != nil { return .resizeColumn }
        return .arrow
    }

    func columnWidth(_ k: String) -> Int {
        switch k { case "name": return nameW; case "date": return dateW; case "size": return sizeW; default: return kindW }
    }

    /// The column whose right border is at x (document coordinates), give or take 3 pixels.
    func columnBorder(at x: Int) -> String? {
        var edge = 0
        for k in BrowserPanel.columnKeys {
            edge += columnWidth(k)
            if abs(x - edge) <= 3 { return k }
        }
        return nil
    }

    func setColumnWidth(_ k: String, _ w: Int) {
        // fixing the name column's width keeps it from following the window
        let name = nameW
        desk.update {
            $0.columnWidths[k] = w
            if k != "name" && $0.columnWidths["name"] == nil { $0.columnWidths["name"] = name }
        }
        liveWidths = [:]
        clampScroll()
        redraw()
    }

    /// Makes a column just wide enough for its longest entry.
    func fitColumn(_ k: String) {
        let show = desk.settings.showExtensions
        let now = Date()
        var w: Int
        switch k {
        case "name":
            w = rows.map { r -> Int in
                let it = r.item
                return 41 + r.depth * 16 + font.width(it.displayName(showExtension: show)) + 12
            }.max() ?? 180
        case "date": w = rows.map { font.width(Format.date($0.item.modified, withTime: true, now: now)) + 14 }.max() ?? 170
        case "size": w = rows.map { font.width(Format.size($0.item.size)) + 16 }.max() ?? 70
        default: w = rows.map { font.width($0.item.kindName) + 14 }.max() ?? 130
        }
        let header = ["name": "Name", "date": "Date Modified", "size": "Size", "kind": "Kind"][k] ?? ""
        w = max(w, font.width(header) + (k == "name" ? 30 : 12), BrowserPanel.columnMin[k] ?? 40)
        setColumnWidth(k, w)
    }

    func drawHeader(_ c: inout Bitmap, _ ink: RGB) {
        let t = theme
        let cols: [(String, SortKey, Int)] = [("Name", .name, nameW), ("Date Modified", .modified, dateW),
                                              ("Size", .size, sizeW), ("Kind", .kind, kindW)]
        var x = -scrollX
        for (i, col) in cols.enumerated() {
            let w = i == cols.count - 1 ? max(col.2, contentW - 15 - x) : col.2
            c.draw(t.listHeader(width: w, height: headerH, selected: col.1 == sortKey), at: x, toolbarH + placardH)
            let tx = i == 0 ? x + 24 : x + 5
            c.text(col.0, in: IRect(tx, toolbarH + placardH + 1, w - (tx - x) - 4, 15), ink)
            x += w
        }
    }

    func icon(_ it: FileItem, small: Bool, selected: Bool) -> Bitmap? {
        let k = it.iconKind
        var b = selected ? theme.selectedIcon(k, small: small) : theme.icon(k, small: small)
        if it.isHidden, let x = b { b = x.faded(toward: theme.content, 110) }
        return b
    }

    func drawIcons(_ c: inout Bitmap) {
        let t = theme
        let showExt = desk.settings.showExtensions
        for (i, it) in items.enumerated() {
            let cell = iconCell(i)
            guard cell.maxY - scrollY >= 0, cell.y - scrollY < bodyH else { continue }
            let sel = selection.contains(it.url) || dropTarget == it.url
            let ir = iconRect(i)
            if let b = icon(it, small: false, selected: sel) {
                c.draw(b, at: ir.x - scrollX + (32 - b.width) / 2, ir.y - scrollY + (32 - b.height) / 2)
            }
            if let e = editing, e.url == it.url {
                let w = max(cellW - 6, font.width(e.edit.text) + 8)
                e.edit.draw(&c, x: cell.x - scrollX + (cellW - w) / 2, y: cell.y + 36 - scrollY, minWidth: w, theme: t)
                continue
            }
            let lr = labelRect(i, it)
            let name = font.truncated(it.displayName(showExtension: showExt), to: cellW - 6)
            let selected = selection.contains(it.url)
            if selected {
                c.fill(lr.x - scrollX, lr.y - scrollY, lr.w, lr.h, active ? .black : t.dimText)
            }
            let ink = selected ? RGB.white : (it.isHidden || !active ? t.dimText : t.text)
            c.text(name, lr.x + 2 - scrollX, lr.y - scrollY, ink)
        }
    }

    func drawList(_ c: inout Bitmap) {
        let t = theme
        let showExt = desk.settings.showExtensions
        let now = Date()
        for (i, r) in rows.enumerated() {
            let y = 2 + i * rowH - scrollY
            guard y + rowH >= 0, y < bodyH else { continue }
            let it = r.item
            let ox = -scrollX + r.depth * 16
            if it.isDirectory {
                let tri = t.disclosureTriangle(open: expanded.contains(it.url))
                c.draw(tri, at: ox + 5, y + (rowH - tri.height) / 2)
            }
            let sel = selection.contains(it.url) || dropTarget == it.url
            if let b = icon(it, small: true, selected: sel) { c.draw(b, at: ox + 20, y + 1) }
            let ink = it.isHidden || !active ? t.dimText : t.text
            if let e = editing, e.url == it.url {
                e.edit.draw(&c, x: ox + 39, y: y + 1, minWidth: 120, theme: t)
            } else {
                let nr = nameRect(i)
                let name = font.truncated(it.displayName(showExtension: showExt), to: nr.w - 6)
                if selection.contains(it.url) {
                    c.fill(nr.x - scrollX, y + 2, font.width(name) + 6, 15, active ? t.highlight : t.chrome.light)
                }
                c.text(name, nr.x + 3 - scrollX, y + 3, selection.contains(it.url) && active ? .black : ink)
            }
            var x = nameW - scrollX
            c.text(Format.date(it.modified, withTime: dateW >= 160, now: now), in: IRect(x + 5, y + 2, dateW - 10, 15), ink)
            x += dateW
            let size = Format.size(it.size)
            c.text(size, x + sizeW - 8 - font.width(size), y + 2, ink)
            x += sizeW
            c.text(it.kindName, in: IRect(x + 5, y + 2, kindW - 8, 15), ink)
        }
    }

    // MARK: mouse

    func part(_ x: Int, _ y: Int) -> Part? {
        if vbar.contains(x, y) && y < vbar.maxY - 1 { return .vbar }
        if hbar.contains(x, y) && x < hbar.maxX - 1 { return .hbar }
        if y < toolbarH { return .toolbar }
        if mode == .list && y >= toolbarH + placardH && y < toolbarH + placardH + headerH { return .header(x + scrollX) }
        if y >= bodyTop && y < bodyTop + bodyH && x < bodyW { return .body }
        return nil
    }

    open override func contentMouseDown(x: Int, y: Int, clicks: Int, mods: Mods, right: Bool) {
        let rightClick = right || mods.contains(.control)
        guard let p = part(x, y) else { return }
        switch p {
        case .vbar: scrollBarDown(vertical: true, x - vbar.x, y - vbar.y)
        case .hbar: scrollBarDown(vertical: false, x - hbar.x, y - hbar.y)
        case .header(let hx):
            // on a column's right border: drag to resize, double-click to fit the column
            if !rightClick, let k = columnBorder(at: hx) {
                if clicks == 2 { fitColumn(k); return }
                columnResize = (k, hx, columnWidth(k))
                return
            }
            headerClick(hx)
        case .toolbar:
            if rightClick { return }
            for i in 0..<3 where toolRect(i).contains(x, y) && canPerform(BrowserPanel.toolCommands[i]) {
                toolPress = (i, true); redraw()
            }
        case .body: bodyDown(x, y - bodyTop, clicks: clicks, mods: mods, right: rightClick)
        }
    }

    func headerClick(_ x: Int) {
        let key: SortKey = x < nameW ? .name : x < nameW + dateW ? .modified : x < nameW + dateW + sizeW ? .size : .kind
        setSort(key, ascending: key == sortKey ? !sortAscending : true)
    }

    func setSort(_ key: SortKey, ascending: Bool) {
        sortKey = key; sortAscending = ascending
        desk.update { $0.sortKey = key; $0.sortAscending = ascending }
        reload()
    }

    func bodyDown(_ x: Int, _ y: Int, clicks: Int, mods: Mods, right: Bool) {
        let dx = x + scrollX, dy = y + scrollY
        if editing != nil {
            if let e = editing, let i = index(of: e.url), item(atDoc: dx, dy)?.0 == i { return }
            commitRename()
        }
        renameTicket += 1
        let vis = visible
        // list view: the disclosure triangle
        if mode == .list, !right, let (i, _) = item(atDoc: dx, dy) {
            let r = rows[i]
            if r.item.isDirectory && dx >= r.depth * 16 + 2 && dx < r.depth * 16 + 18 {
                toggleExpanded(r.item.url, recursive: mods.contains(.option)); return
            }
        }
        if let (i, onName) = item(atDoc: dx, dy) {
            let u = vis[i].url
            let wasOnly = selection == [u]
            if right {
                if !selection.contains(u) { selection = [u]; anchor = u }
                redraw()
                contextMenu(x, y + bodyTop)
                return
            }
            if clicks >= 2 && !mods.contains(.shift) {
                selection.insert(u)
                openSelection(newWindow: mods.contains(.command))
                return
            }
            if mods.contains(.command) || (mods.contains(.shift) && mode == .icons) {
                if selection.contains(u) { selection.remove(u) } else { selection.insert(u) }
                anchor = u
            } else if mods.contains(.shift), let a = anchor, let ai = index(of: a) {
                let lo = min(ai, i), hi = max(ai, i)
                selection = Set(vis[lo...hi].map(\.url))
            } else if !selection.contains(u) {
                selection = [u]; anchor = u
            }
            down = (dx, dy, u, onName, wasOnly)
        } else {
            if right { selection = []; redraw(); contextMenu(x, y + bodyTop); return }
            let base = mods.contains(.shift) || mods.contains(.command) ? selection : []
            selection = base
            marquee = (dx, dy, dx, dy, base)
            down = nil
        }
        redraw()
        desk.host?.menuStateChanged()
    }

    open override func contentMouseDragged(x: Int, y: Int, mods: Mods) {
        if let r = columnResize {
            liveWidths[r.key] = max(BrowserPanel.columnMin[r.key] ?? 40, r.startW + (x + scrollX - r.startX))
            clampScroll()
            redraw()
            return
        }
        if var p = toolPress {
            let inside = toolRect(p.i).contains(x, y)
            if inside != p.inside { p.inside = inside; toolPress = p; redraw() }
            return
        }
        if let s = scrollPress { scrollBarDrag(s, x, y); return }
        let dx = x + scrollX, dy = y - bodyTop + scrollY
        if var m = marquee {
            m.x1 = dx; m.y1 = dy
            marquee = m
            let r = IRect(min(m.x0, m.x1), min(m.y0, m.y1), abs(m.x1 - m.x0) + 1, abs(m.y1 - m.y0) + 1)
            var s = m.base
            for (i, it) in visible.enumerated() {
                let ir = mode == .icons ? iconRect(i) : nameRect(i)
                let hit = !(ir.maxX <= r.x || ir.x >= r.maxX || ir.maxY <= r.y || ir.y >= r.maxY)
                    || (mode == .icons && { let l = labelRect(i, it); return !(l.maxX <= r.x || l.x >= r.maxX || l.maxY <= r.y || l.y >= r.maxY) }())
                if hit { if m.base.contains(it.url) { s.remove(it.url) } else { s.insert(it.url) } }
            }
            selection = s
            // scroll when the mouse is above or below the body
            if y < bodyTop { scrollY = max(0, scrollY - 8) } else if y > bodyTop + bodyH { scrollY += 8; clampScroll() }
            redraw()
            return
        }
        if let d = down, d.item != nil, abs(dx - d.x) + abs(dy - d.y) > 3 {
            down = nil
            renameTicket += 1
            startFileDrag(dx, dy)
        }
    }

    open override func contentMouseUp(x: Int, y: Int, mods: Mods) {
        if let r = columnResize {
            columnResize = nil
            if let w = liveWidths[r.key] { setColumnWidth(r.key, w) }
            return
        }
        if let p = toolPress {
            toolPress = nil
            redraw()
            if p.inside { perform(BrowserPanel.toolCommands[p.i]) }
            return
        }
        if scrollPress != nil { scrollPress = nil; redraw(); return }
        if marquee != nil { marquee = nil; redraw(); desk.host?.menuStateChanged(); return }
        guard let d = down else { return }
        down = nil
        // clicking the name of the only selected item starts renaming, after a pause
        if let u = d.item, d.onName, d.wasOnlySelected, canRename {
            renameTicket += 1
            let ticket = renameTicket
            desk.host?.after(0.8) { [weak self] in
                guard let self = self, self.renameTicket == ticket, self.selection == [u], self.active else { return }
                self.startRename()
            }
        }
    }

    func startFileDrag(_ dx: Int, _ dy: Int) {
        let urls = visible.map(\.url).filter { selection.contains($0) }
        guard let first = urls.first, let i = index(of: first) else { return }
        let it = visible[i]
        guard let img = icon(it, small: mode == .list, selected: false) else { return }
        let r = mode == .icons ? iconRect(i) : IRect(20 + rows[i].depth * 16, 2 + i * rowH + 1, 16, 16)
        let (wx, wy) = fromContent(r.x - scrollX, r.y - scrollY + bodyTop)
        desk.host?.beginFileDrag(urls, from: self, image: img.translucent(), x: wx, y: wy)
    }

    // MARK: scroll bars

    func scrollBarDown(vertical v: Bool, _ x: Int, _ y: Int) {
        let r = v ? vbar : hbar
        let len = v ? r.h : r.w
        let pos = v ? y : x
        let canScroll = v ? docH > bodyH : docW > bodyW
        guard canScroll, active else { return }
        let g = theme.scrollBarGeometry(vertical: v, length: len)
        let ts = g.thumbLength
        let frac = v ? Double(scrollY) / Double(max(1, docH - bodyH)) : Double(scrollX) / Double(max(1, docW - bodyW))
        let tp = g.thumbStart(frac)
        let part: Int
        if g.back.contains(pos) { part = 1 }
        else if g.forward.contains(pos) { part = 2 }
        else if pos >= tp && pos < tp + ts { part = 3 }
        else { part = pos < tp ? 4 : 5 }
        scrollPress = (v, part, pos - tp)
        if part != 3 { repeatScroll(first: true) }
        redraw()
    }

    func scrollStep(_ v: Bool, _ part: Int) {
        let line = mode == .icons ? 16 : rowH
        let page = (v ? bodyH : bodyW) - line
        let d = [0, -line, line, 0, -page, page][part]
        if v { scrollY += d } else { scrollX += d }
        clampScroll()
        redraw()
    }

    func repeatScroll(first: Bool) {
        guard let s = scrollPress, s.part != 3 else { return }
        scrollStep(s.vertical, s.part)
        desk.host?.after(first ? 0.35 : 0.06) { [weak self] in self?.repeatScroll(first: false) }
    }

    func scrollBarDrag(_ s: (vertical: Bool, part: Int, grab: Int), _ x: Int, _ y: Int) {
        guard s.part == 3 else { return }
        let r = s.vertical ? vbar : hbar
        let len = s.vertical ? r.h : r.w
        let pos = s.vertical ? y - r.y : x - r.x
        let g = theme.scrollBarGeometry(vertical: s.vertical, length: len)
        let room = max(1, g.travel.count - g.thumbLength)
        let frac = min(1, max(0, Double(pos - s.grab - g.travel.lowerBound) / Double(room)))
        if s.vertical { scrollY = Int(frac * Double(max(0, docH - bodyH))) }
        else { scrollX = Int(frac * Double(max(0, docW - bodyW))) }
        clampScroll()
        redraw()
    }

    open override func contentScroll(dx: Double, dy: Double) {
        scrollY -= Int(dy.rounded())
        scrollX -= Int(dx.rounded())
        clampScroll()
        redraw()
    }

    // MARK: list view folders

    func toggleExpanded(_ u: URL, recursive: Bool = false) {
        if expanded.contains(u) {
            expanded.remove(u)
            if recursive { expanded = expanded.filter { !$0.path.hasPrefix(u.path + "/") } }
            selection = selection.filter { !$0.path.hasPrefix(u.path + "/") }
        } else {
            expanded.insert(u)
            children[u] = list(u)
            stamp[u] = BrowserPanel.modDate(u)
            if recursive {
                for c in children[u] ?? [] where c.isDirectory { expanded.insert(c.url); children[c.url] = list(c.url) }
            }
        }
        rebuildRows()
        clampScroll()
        redraw()
    }

    // MARK: renaming

    var canRename: Bool { selection.count == 1 && !(self is ChooserPanel) }

    public func startRename() {
        guard canRename, let u = selection.first, let i = index(of: u) else { return }
        let it = visible[i]
        let shown = it.displayName(showExtension: desk.settings.showExtensions)
        let ext = it.url.pathExtension
        // select the name without its extension, as the Finder does
        let stem = desk.settings.showExtensions && !ext.isEmpty && !it.isDirectory && shown.count > ext.count + 1
            ? shown.count - ext.count - 1 : shown.count
        editing = (u, TextEdit(shown, selecting: 0..<stem))
        reveal(u)
        redraw()
    }

    public func commitRename() {
        guard let e = editing else { return }
        editing = nil
        guard let it = visible.first(where: { $0.url == e.url }) else { redraw(); return }
        var newName = e.edit.text
        if !desk.settings.showExtensions && !it.isDirectory && !it.url.pathExtension.isEmpty
            && it.displayName(showExtension: false) != it.name {
            newName += "." + it.url.pathExtension
        }
        guard newName != it.name else { redraw(); return }
        do {
            let r = try FileOps.rename(it.url, to: newName)
            desk.record(r)
            if case .renamed(_, let to) = r { reload(); select([to]) }
        } catch {
            redraw()
            desk.alert("\(error)", over: self)
        }
    }

    func cancelRename() { editing = nil; redraw() }

    // MARK: keyboard

    open override func keyDown(_ e: KeyEvent) -> Bool {
        if var ed = editing {
            switch e.key {
            case .returnKey, .tab: commitRename(); return true
            case .escape: cancelRename(); return true
            default:
                if ed.edit.key(e) { editing = ed; redraw(); return true }
                return false
            }
        }
        if e.mods.contains(.command) {
            switch e.key {
            case .down: openSelection(newWindow: e.mods.contains(.option)); return true
            case .up: goEnclosing(); return true
            case .backspace: perform(.moveToTrash); return true
            default: return false
            }
        }
        let vis = visible
        let cur = selection.isEmpty ? nil : vis.lastIndex { selection.contains($0.url) }
        func pick(_ i: Int) {
            guard !vis.isEmpty else { return }
            let j = min(vis.count - 1, max(0, i))
            if e.mods.contains(.shift) { selection.insert(vis[j].url) } else { selection = [vis[j].url] }
            anchor = vis[j].url
            reveal(vis[j].url)
            redraw()
            desk.host?.menuStateChanged()
        }
        switch e.key {
        case .returnKey: startRename(); return true
        case .up: pick(cur.map { $0 - (mode == .icons ? columns : 1) } ?? vis.count - 1)
        case .down: pick(cur.map { $0 + (mode == .icons ? columns : 1) } ?? 0)
        case .left:
            if mode == .icons { pick(cur.map { $0 - 1 } ?? 0) }
            else if let c = cur, vis[c].isDirectory, expanded.contains(vis[c].url) { toggleExpanded(vis[c].url) }
            else if let c = cur, rows[c].depth > 0 {
                // to the enclosing folder in the list
                let parent = vis[c].url.deletingLastPathComponent()
                if let p = index(of: parent) { pick(p) }
            }
        case .right:
            if mode == .icons { pick(cur.map { $0 + 1 } ?? 0) }
            else if let c = cur, vis[c].isDirectory, !expanded.contains(vis[c].url) { toggleExpanded(vis[c].url) }
        case .tab, .backTab:
            // the next name in alphabetical order
            let names = vis.enumerated().sorted { $0.element.name.localizedStandardCompare($1.element.name) == .orderedAscending }
            let pos = cur.flatMap { c in names.firstIndex { $0.offset == c } } ?? -1
            let n = names.count
            guard n > 0 else { return true }
            pick(names[((e.key == .tab ? pos + 1 : pos - 1) % n + n) % n].offset)
        case .home: scrollY = 0; redraw()
        case .end: scrollY = docH; clampScroll(); redraw()
        case .pageUp: scrollY -= bodyH; clampScroll(); redraw()
        case .pageDown: scrollY += bodyH; clampScroll(); redraw()
        case .char(let s) where !s.isEmpty && !e.mods.contains(.control):
            // typing selects the item whose name starts with what was typed
            if Date().timeIntervalSince(typedAt) > 1 { typed = "" }
            typed += s.lowercased()
            typedAt = Date()
            let names = vis.enumerated().map { ($0.offset, $0.element.displayName(showExtension: desk.settings.showExtensions).lowercased()) }
            if let m = names.filter({ $0.1 >= typed }).min(by: { $0.1 < $1.1 }) { pick(m.0) }
        default: return false
        }
        return true
    }

    // MARK: drag and drop

    func dropFolder(atContent x: Int, _ y: Int, urls raw: [URL]) -> URL? {
        let urls = raw.map(\.canonical)
        guard y >= bodyTop && y < bodyTop + bodyH && x < bodyW else { return nil }
        if let (i, _) = item(atDoc: x + scrollX, y - bodyTop + scrollY) {
            let it = visible[i]
            if it.isDirectory && !urls.contains(it.url) { return it.url }
        }
        return folder
    }

    open override func dragOver(x: Int, y: Int, urls: [URL]) -> Bool {
        let (cx, cy) = toContent(x, y)
        let t = dropFolder(atContent: cx, cy, urls: urls)
        if t != dropTarget { dropTarget = t; redraw() }
        return t != nil
    }

    open override func dragExited() {
        if dropTarget != nil { dropTarget = nil; redraw() }
    }

    open override func drop(x: Int, y: Int, urls: [URL], copy: Bool) -> Bool {
        let (cx, cy) = toContent(x, y)
        let target = dropFolder(atContent: cx, cy, urls: urls)
        dropTarget = nil
        redraw()
        guard let dest = target, let first = urls.first else { return false }
        let move = !copy && FileOps.sameVolume(first, dest)
        desk.transfer(urls, to: dest, move: move) { [weak self] made in
            guard let self = self, dest == self.folder else { return }
            self.select(made)
        }
        return true
    }

    // MARK: menus and commands

    func selectedURLs() -> [URL] { visible.map(\.url).filter { selection.contains($0) } }

    func openSelection(newWindow: Bool) {
        let sel = visible.filter { selection.contains($0.url) }
        if sel.count == 1 { open(sel[0], newWindow: newWindow); return }
        for it in sel { open(it, newWindow: true) }
    }

    func contextMenu(_ x: Int, _ y: Int) {
        let (wx, wy) = fromContent(x, y)
        var items: [MenuItem] = []
        let has = !selection.isEmpty
        if has {
            items = [
                MenuItem("Open") { [weak self] in self?.openSelection(newWindow: false) },
                MenuItem("Open in New Window", enabled: selectedURLs().count == 1 && visible.first { selection.contains($0.url) }?.isDirectory == true) {
                    [weak self] in self?.openSelection(newWindow: true) },
                .separator,
                MenuItem("Rename", enabled: canRename) { [weak self] in self?.startRename() },
                MenuItem("Duplicate") { [weak self] in self?.perform(.duplicate) },
                MenuItem("Copy") { [weak self] in self?.perform(.copy) },
                MenuItem("Cut") { [weak self] in self?.perform(.cut) },
                .separator,
                MenuItem("Move to Trash") { [weak self] in self?.perform(.moveToTrash) },
            ]
        } else {
            items = [
                MenuItem("New Folder") { [weak self] in self?.perform(.newFolder) },
                MenuItem("Paste", enabled: desk.hasClipboard) { [weak self] in self?.perform(.paste) },
                .separator,
                MenuItem("as Icons", checked: mode == .icons) { [weak self] in self?.perform(.asIcons) },
                MenuItem("as List", checked: mode == .list) { [weak self] in self?.perform(.asList) },
                .separator,
                MenuItem("Show Hidden Files", checked: desk.settings.showHidden) { [weak self] in self?.desk.perform(.showHidden) },
                MenuItem("Show File Extensions", checked: desk.settings.showExtensions) { [weak self] in self?.desk.perform(.showExtensions) },
            ]
        }
        desk.popUp(MenuPanel(desk: desk, items: items), from: self, x: wx, y: wy)
    }

    open override func canPerform(_ c: Command) -> Bool {
        let has = !selection.isEmpty
        if editing != nil {
            // While a name is being edited, the edit owns Select All and file Cut/Copy/Paste stay off.
            switch c {
            case .selectAll, .closeWindow: return true
            case .cut, .copy, .paste, .duplicate, .moveToTrash, .open, .openInNewWindow: return false
            default: break
            }
        }
        switch c {
        case .closeWindow: return true
        case .open, .copy, .cut, .duplicate, .moveToTrash: return has
        case .openInNewWindow: return has && visible.contains { selection.contains($0.url) && $0.isDirectory }
        case .rename: return canRename
        case .newFolder, .selectAll, .asIcons, .asList, .sortByName, .sortByDate, .sortBySize, .sortByKind: return true
        case .paste: return desk.hasClipboard
        case .back: return !backStack.isEmpty
        case .forward: return !forwardStack.isEmpty
        case .enclosing: return folder.path != "/"
        default: return false
        }
    }

    open override func perform(_ c: Command) {
        if c == .selectAll, var e = editing {
            e.edit.anchor = 0
            e.edit.caret = e.edit.text.count
            editing = e
            redraw()
            return
        }
        if editing != nil, [.cut, .copy, .paste].contains(c) { return }
        commitRename()
        switch c {
        case .closeWindow: requestClose()
        case .open: openSelection(newWindow: false)
        case .openInNewWindow: openSelection(newWindow: true)
        case .rename: startRename()
        case .selectAll: selection = Set(visible.map(\.url)); redraw()
        case .asIcons, .asList:
            mode = c == .asIcons ? .icons : .list
            desk.update { $0.defaultView = self.mode }
            scrollX = 0; scrollY = 0
            clampScroll()
            redraw()
        case .sortByName: setView(.list); setSort(.name, ascending: true)
        case .sortByDate: setView(.list); setSort(.modified, ascending: true)
        case .sortBySize: setView(.list); setSort(.size, ascending: true)
        case .sortByKind: setView(.list); setSort(.kind, ascending: true)
        case .back:
            guard let u = backStack.popLast() else { return }
            forwardStack.append(folder)
            navigate(to: u, remember: false)
        case .forward:
            guard let u = forwardStack.popLast() else { return }
            backStack.append(folder)
            navigate(to: u, remember: false)
        case .enclosing: goEnclosing()
        case .newFolder:
            do {
                let u = try FileOps.newFolder(in: folder)
                desk.record(.created([u]))
                reload(); select([u]); startRename()
            } catch { desk.alert("\(error)", over: self) }
        case .duplicate:
            do {
                let made = try FileOps.duplicate(selectedURLs())
                desk.record(.created(made))
                reload(); select(made)
            } catch { desk.alert("\(error)", over: self) }
        case .moveToTrash: desk.trash(selectedURLs())
        case .copy: desk.copyToClipboard(selectedURLs(), cut: false)
        case .cut: desk.copyToClipboard(selectedURLs(), cut: true)
        case .paste: desk.paste(into: folder) { [weak self] made in self?.select(made) }
        default: break
        }
        desk.host?.menuStateChanged()
    }

    func setView(_ m: ViewMode) {
        if mode != m { perform(m == .icons ? .asIcons : .asList) }
    }

    open override func activeChanged() {
        if !active { commitRename(); renameTicket += 1 }
        else { reloadIfChanged() }
    }

    // MARK: zoom

    open override func idealContentSize() -> (Int, Int)? {
        let screen = desk.host?.screenSize ?? (w: 1200, h: 800)
        let maxW = screen.w - 60, maxH = screen.h - 80
        if mode == .icons {
            let n = max(1, items.count)
            let cols = min(max(3, Int(Double(n).squareRoot().rounded(.up))), max(1, (maxW - 23) / cellW))
            let rws = (n + cols - 1) / cols
            return (min(maxW, cols * cellW + 8 + 15), min(maxH, rws * cellH + 8 + bodyTop + 15 + footerH))
        }
        return (min(maxW, nameW + dateW + sizeW + kindW + 15), min(maxH, rows.count * rowH + 4 + bodyTop + 15 + footerH))
    }
}
