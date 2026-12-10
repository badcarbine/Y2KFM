#if os(macOS)
import AppKit
import FMCore
import FMUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var desk: Desk!
    var host: AppHost!

    func applicationDidFinishLaunching(_ note: Notification) {
        let lib = ThemeLibrary(folder: ThemeLibrary.defaultFolder, builtIn: AppDelegate.builtInTheme())
        desk = Desk(library: lib)
        host = AppHost(desk: desk)
        desk.host = host
        NSApp.mainMenu = buildMenu()
        // inside the app bundle macOS shows the icon itself; for swift run, use the source copy
        if Bundle.main.url(forResource: "Y2KFM", withExtension: "icns") == nil {
            let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/Y2KFM.icns")
            if let img = NSImage(contentsOf: src) { NSApp.applicationIconImage = img }
        }
        desk.start()
        NSApp.activate()
    }

    /// Studio Gray: inside the app, or in the source folder for `swift run`.
    static func builtInTheme() -> URL? {
        if let u = Bundle.main.url(forResource: "Studio Gray", withExtension: "sit") { return u }
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Themes/Studio Gray.sit")
        return FileManager.default.fileExists(atPath: src.path) ? src : nil
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if desk.browsers.isEmpty { desk.perform(.newWindow) }
        return true
    }

    /// Theme files dropped on the app's icon, or opened with it.
    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls { desk.addTheme(u) }
    }

    func applicationDidResignActive(_ note: Notification) {
        desk.menu?.finish(nil)
    }

    // MARK: menu bar

    @objc func command(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let c = Command(rawValue: raw) else { return }
        desk.perform(c)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let raw = item.representedObject as? String, let c = Command(rawValue: raw) else { return true }
        if c == .undo { item.title = desk.undoTitle }
        item.state = desk.isChecked(c) ? .on : .off
        return desk.canPerform(c)
    }

    func item(_ title: String, _ c: Command, _ key: String = "", _ mods: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(command(_:)), keyEquivalent: key)
        i.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        i.representedObject = c.rawValue
        i.target = self
        return i
    }

    func buildMenu() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title)
            for i in items { m.addItem(i) }
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = m
            bar.addItem(holder)
            return m
        }
        let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        let backspace = "\u{8}"

        let about = NSMenuItem(title: "About Y2KFM", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let hideOthers = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        _ = menu("Y2KFM", [
            about, .separator(),
            item("Settings…", .settings, ","),
            item("Open Theme…", .openTheme),
            .separator(),
            NSMenuItem(title: "Hide Y2KFM", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            hideOthers,
            NSMenuItem(title: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: "Quit Y2KFM", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ])
        _ = menu("File", [
            item("New Window", .newWindow, "n"),
            item("New Folder", .newFolder, "n", [.command, .shift]),
            item("Open", .open, "o"),
            item("Open in New Window", .openInNewWindow, down, [.command, .option]),
            item("Close Window", .closeWindow, "w"),
            .separator(),
            item("Duplicate", .duplicate, "d"),
            item("Rename", .rename),
            item("Move to Trash", .moveToTrash, backspace),
        ])
        _ = menu("Edit", [
            item("Undo", .undo, "z"),
            .separator(),
            item("Cut", .cut, "x"),
            item("Copy", .copy, "c"),
            item("Paste", .paste, "v"),
            item("Select All", .selectAll, "a"),
        ])
        _ = menu("View", [
            item("as Icons", .asIcons, "1"),
            item("as List", .asList, "2"),
            .separator(),
            item("by Name", .sortByName),
            item("by Date Modified", .sortByDate),
            item("by Size", .sortBySize),
            item("by Kind", .sortByKind),
            .separator(),
            item("Show Hidden Files", .showHidden, ".", [.command, .shift]),
            item("Show File Extensions", .showExtensions),
        ])
        _ = menu("Go", [
            item("Back", .back, "["),
            item("Forward", .forward, "]"),
            item("Enclosing Folder", .enclosing, up),
            .separator(),
            item("Computer", .goComputer, "c", [.command, .shift]),
            item("Home", .goHome, "h", [.command, .shift]),
            item("Desktop", .goDesktop, "d", [.command, .shift]),
            item("Documents", .goDocuments, "o", [.command, .shift]),
            item("Downloads", .goDownloads, "l", [.command, .option]),
            item("Applications", .goApplications, "a", [.command, .shift]),
        ])
        let window = menu("Window", [
            item("Minimize", .minimize, "m"),
            .separator(),
            NSMenuItem(title: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: ""),
        ])
        NSApp.windowsMenu = window
        return bar
    }
}
#endif
