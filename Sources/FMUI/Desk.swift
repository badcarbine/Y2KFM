import Foundation
import ThemeKit
import FMCore

/// The app's state: the theme, settings, open windows, clipboard and undo.
public final class Desk {
    public weak var host: DeskHost?
    public private(set) var theme: Theme
    public private(set) var settings: Settings
    public let library: ThemeLibrary
    public private(set) var panels: [Panel] = []
    public private(set) var menu: MenuPanel?
    var undoStack: [UndoRecord] = []
    var cutURLs: [URL] = []                 // what Cut put on the clipboard
    var internalClipboard: [URL] = []
    let defaults: UserDefaults
    public var settingsDefaults: UserDefaults { defaults }
    var polling = false

    public init(library: ThemeLibrary, defaults: UserDefaults = .standard) {
        self.library = library
        self.defaults = defaults
        settings = Settings.load(defaults)
        if let t = try? library.load(settings.themeID) {
            theme = t
        } else if let t = try? library.load(ThemeLibrary.builtInID) {
            theme = t
            settings.themeID = ThemeLibrary.builtInID
        } else {
            // no theme at all: an empty scheme still draws plain Platinum windows
            theme = Theme(name: "Plain", fork: try! ResourceFork(Desk.emptyFork))
        }
        theme.accentIndex = settings.accents[settings.themeID] ?? 0
    }

    /// A resource fork with no resources.
    static let emptyFork: [UInt8] = {
        var b = [UInt8](repeating: 0, count: 256 + 30)
        func put32(_ at: Int, _ v: Int) { for i in 0..<4 { b[at + i] = UInt8(v >> (8 * (3 - i)) & 0xFF) } }
        put32(0, 256); put32(4, 256); put32(8, 0); put32(12, 30)
        // map: header copy (16), next map (4), ref (2), attrs (2), type list offset 28, name list offset 30
        b[256 + 24] = 0; b[256 + 25] = 28; b[256 + 26] = 0; b[256 + 27] = 30
        b[256 + 28] = 0xFF; b[256 + 29] = 0xFF        // no types
        return b
    }()

    /// Opens the first window.
    public func start(at url: URL? = nil) {
        openBrowser(url ?? FileManager.default.homeDirectoryForCurrentUser)
        startPolling()
    }

    // MARK: windows

    public func show(_ p: Panel, placement: Placement) {
        panels.append(p)
        host?.show(p, placement: placement)
    }

    public func close(_ p: Panel) {
        guard let i = panels.firstIndex(where: { $0 === p }) else { return }
        panels.remove(at: i)
        p.didClose()
        host?.close(p)
        host?.menuStateChanged()
    }

    /// The front window that takes commands (not a menu).
    public var keyPanel: Panel? { panels.last { $0.active && !$0.isMenu } }

    /// A dialog everything else waits for.
    public var modal: Panel? { panels.last { $0.isModal } }

    func panelBecameActive(_ p: Panel) {
        for q in panels where q !== p && q.active && !q.isMenu { q.setActive(false) }
        host?.menuStateChanged()
    }

    public func popUp(_ m: MenuPanel, from p: Panel, x: Int, y: Int) {
        if let old = menu { old.finish(nil) }
        menu = m
        m.openedAt = Date()
        show(m, placement: .attached(to: p, x: x, y: y))
    }

    func closeMenu(_ m: MenuPanel) {
        if menu === m { menu = nil }
        close(m)
    }

    public var browsers: [BrowserPanel] { panels.compactMap { $0 as? BrowserPanel }.filter { !($0 is ChooserPanel) } }

    @discardableResult
    public func openBrowser(_ url: URL, from: BrowserPanel? = nil) -> BrowserPanel {
        if let existing = browsers.first(where: { $0.folder == url.canonical }) {
            host?.bringToFront(existing)
            return existing
        }
        let b = BrowserPanel(desk: self, folder: url)
        show(b, placement: .cascade)
        return b
    }

    // MARK: settings and themes

    public func update(_ change: (inout Settings) -> Void) {
        let old = settings
        change(&settings)
        guard settings != old else { return }
        settings.save(defaults)
        if settings.scale != old.scale || settings.smooth != old.smooth { host?.scaleChanged() }
        if settings.showHidden != old.showHidden || settings.showExtensions != old.showExtensions {
            for b in browsers { b.reload() }
        }
        host?.menuStateChanged()
        for sp in panels.compactMap({ $0 as? SettingsPanel }) where !sp.isDragging { sp.rebuild() }
        redrawAll()
    }

    public func useTheme(_ id: String) {
        do {
            let t = try library.load(id)
            t.accentIndex = settings.accents[id] ?? 0
            theme = t
            update { $0.themeID = id }
            themeChanged()
        } catch {
            alert("The theme couldn't be read.", detail: "\(error)")
        }
    }

    public func useAccent(_ i: Int) {
        theme.accentIndex = i
        update { $0.accents[$0.themeID] = i }
        themeChanged()
    }

    func themeChanged() {
        // frames can change size between themes
        for p in panels { p.themeChanged(); p.contentResized(); host?.resize(p) }
        redrawAll()
    }

    func redrawAll() { for p in panels { host?.redraw(p) } }

    /// Adds a theme file and switches to it.
    public func addTheme(_ url: URL) {
        do {
            let ids = try library.add(url)
            if let id = ids.first { useTheme(id) }
            for s in panels.compactMap({ $0 as? SettingsPanel }) { s.reloadThemes() }
        } catch {
            alert("“\(url.lastPathComponent)” isn't a theme Y2KFM can read.",
                  detail: "Themes are Kaleidoscope schemes, in .sit or .sit.hqx files. (\(error))")
        }
    }

    public func showSettings() {
        if let s = panels.first(where: { $0 is SettingsPanel }) { host?.bringToFront(s); return }
        show(SettingsPanel(desk: self), placement: .centered(over: nil))
    }

    public func chooseTheme() {
        if let c = panels.first(where: { $0 is ChooserPanel }) { host?.bringToFront(c); return }
        let start = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        let c = ChooserPanel(desk: self, folder: FileManager.default.fileExists(atPath: start.path)
                             ? start : FileManager.default.homeDirectoryForCurrentUser)
        show(c, placement: .centered(over: nil))
    }

    // MARK: alerts

    public func alert(_ message: String, detail: String? = nil, over: Panel? = nil) {
        let a = AlertPanel(desk: self, message: message, detail: detail, buttons: [("OK", .default)]) { _, _ in }
        show(a, placement: .centered(over: over ?? keyPanel))
    }

    // MARK: commands

    public func canPerform(_ c: Command) -> Bool {
        if modal != nil { return false }
        switch c {
        case .newWindow, .settings, .openTheme, .showHidden, .showExtensions,
             .goHome, .goComputer, .goApplications, .goDesktop, .goDocuments, .goDownloads:
            return true
        case .undo: return !undoStack.isEmpty
        case .minimize: return keyPanel != nil
        default: return keyPanel?.canPerform(c) ?? false
        }
    }

    public var undoTitle: String { undoStack.last.map { "Undo " + $0.actionName } ?? "Undo" }

    public func perform(_ c: Command) {
        guard modal == nil else { host?.beep(); return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        func go(_ u: URL) {
            if let b = keyPanel as? BrowserPanel, !(b is ChooserPanel), !settings.openFoldersInNewWindows { b.navigate(to: u) }
            else { openBrowser(u) }
        }
        if c == .minimize {
            if let p = keyPanel, !(host?.minimize(p) ?? false) { p.toggleCollapsed() }
            return
        }
        switch c {
        case .newWindow: openBrowser(home)
        case .settings: showSettings()
        case .openTheme: chooseTheme()
        case .showHidden: update { $0.showHidden.toggle() }
        case .showExtensions: update { $0.showExtensions.toggle() }
        case .undo: undo()
        case .goHome: go(home)
        case .goComputer: go(URL(fileURLWithPath: "/"))
        case .goApplications: go(URL(fileURLWithPath: "/Applications"))
        case .goDesktop: go(home.appendingPathComponent("Desktop"))
        case .goDocuments: go(home.appendingPathComponent("Documents"))
        case .goDownloads: go(home.appendingPathComponent("Downloads"))
        default: keyPanel?.perform(c)
        }
        host?.menuStateChanged()
    }

    /// Whether a menu item shows a tick.
    public func isChecked(_ c: Command) -> Bool {
        switch c {
        case .showHidden: return settings.showHidden
        case .showExtensions: return settings.showExtensions
        default:
            guard let b = keyPanel as? BrowserPanel else { return false }
            switch c {
            case .asIcons: return b.mode == .icons
            case .asList: return b.mode == .list
            case .sortByName: return b.mode == .list && b.sortKey == .name
            case .sortByDate: return b.mode == .list && b.sortKey == .modified
            case .sortBySize: return b.mode == .list && b.sortKey == .size
            case .sortByKind: return b.mode == .list && b.sortKey == .kind
            default: return false
            }
        }
    }

    // MARK: file operations

    func record(_ r: UndoRecord?) {
        if let r = r { undoStack.append(r); if undoStack.count > 50 { undoStack.removeFirst() } }
        host?.menuStateChanged()
    }

    func undo() {
        guard let r = undoStack.popLast() else { return }
        do { _ = try FileOps.undo(r) } catch { alert("That couldn't be undone.", detail: "\(error)") }
        refreshBrowsers()
        host?.menuStateChanged()
    }

    public func refreshBrowsers() { for b in panels.compactMap({ $0 as? BrowserPanel }) { b.reload() } }

    /// Copies or moves files into a folder in the background, with a
    /// progress window for long jobs and a question for each name clash.
    public func transfer(_ urls: [URL], to folder: URL, move: Bool, then: (([URL]) -> Void)? = nil) {
        let urls = urls.map(\.canonical).filter { $0 != folder.canonical }
        guard !urls.isEmpty else { return }
        let job = FileJob(sources: urls, destination: folder, isMove: move)
        let state = TransferState()
        host?.after(0.6) { [weak self] in
            guard let self = self, !state.finished else { return }
            let p = ProgressPanel(desk: self, verb: job.verb) { job.cancel() }
            state.progress = p
            self.show(p, placement: .centered(over: self.keyPanel))
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                state.result = try job.run(progress: { j in
                    let name = j.currentName, done = j.done, total = j.total
                    DispatchQueue.main.async { state.progress?.update(name: name, done: done, total: total) }
                }, conflict: { c in
                    self?.askSync(c) ?? (.stop, false)
                })
            } catch { state.failure = error }
            DispatchQueue.main.async {
                guard let self = self else { return }
                state.finished = true
                if let p = state.progress { self.close(p) }
                self.record(state.result)
                self.refreshBrowsers()
                if let f = state.failure { self.alert("The \(move ? "move" : "copy") couldn't be finished.", detail: "\(f)") }
                var made: [URL] = []
                switch state.result {
                case .moved(let pairs)?: made = pairs.map(\.to)
                case .created(let u)?: made = u
                default: break
                }
                then?(made)
            }
        }
    }

    /// What a transfer shares between its background work and the main thread.
    final class TransferState {
        var progress: ProgressPanel?
        var finished = false
        var result: UndoRecord?
        var failure: Error?
    }

    /// Asks about a name clash from the background job, and waits.
    func askSync(_ c: Conflict) -> (ConflictChoice, applyToAll: Bool) {
        let sem = DispatchSemaphore(value: 0)
        var answer: (ConflictChoice, Bool) = (.stop, false)
        DispatchQueue.main.async {
            let name = c.destination.lastPathComponent
            let a = AlertPanel(desk: self,
                               message: "An item named “\(name)” already exists in this location. Do you want to replace it with the one you're \(c.isMove ? "moving" : "copying")?",
                               buttons: [("Replace", .default), ("Keep Both", .normal), ("Skip", .normal), ("Stop", .cancel)],
                               checkBox: "Apply to all") { i, all in
                answer = ([ConflictChoice.replace, .keepBoth, .skip, .stop][i], all)
                sem.signal()
            }
            self.show(a, placement: .centered(over: self.keyPanel))
        }
        sem.wait()
        return answer
    }

    public func trash(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        do { record(.trashed(try FileOps.moveToTrash(urls))) }
        catch { alert("\(error)") }
        refreshBrowsers()
    }

    // MARK: clipboard

    public func copyToClipboard(_ urls: [URL], cut: Bool) {
        internalClipboard = urls
        cutURLs = cut ? urls : []
        host?.writePasteboard(urls)
    }

    public func paste(into folder: URL, then: (([URL]) -> Void)? = nil) {
        var urls = host?.readPasteboard() ?? []
        if urls.isEmpty { urls = internalClipboard }
        guard !urls.isEmpty else { host?.beep(); return }
        let isCut = !cutURLs.isEmpty && Set(urls) == Set(cutURLs)
        transfer(urls, to: folder, move: isCut, then: then)
        if isCut { cutURLs = []; internalClipboard = [] }
    }

    public var hasClipboard: Bool { !(host?.readPasteboard() ?? []).isEmpty || !internalClipboard.isEmpty }

    // MARK: keeping windows up to date

    /// Looks for changes made by other apps every couple of seconds.
    func startPolling() {
        guard !polling else { return }
        polling = true
        func tick() {
            for b in panels.compactMap({ $0 as? BrowserPanel }) { b.reloadIfChanged() }
            host?.after(2, tick)
        }
        host?.after(2, tick)
    }
}
