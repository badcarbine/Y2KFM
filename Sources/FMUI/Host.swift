import Foundation
import ThemeKit

/// Where a new window goes.
public enum Placement {
    case cascade                                   // a new browser window, below and right of the last
    case centered(over: Panel?)                    // dialogs: over a window, or the screen
    case attached(to: Panel, x: Int, y: Int)       // menus: top-left at a point in another window
}

/// What the Mac app (or a test) does for the panels. Sizes and points are in
/// scheme pixels: one pixel of the theme's pictures.
public protocol DeskHost: AnyObject {
    func show(_ panel: Panel, placement: Placement)
    func close(_ panel: Panel)
    /// The panel's picture changed; same size.
    func redraw(_ panel: Panel)
    /// The panel's size changed. Keep its top-left corner where it is.
    func resize(_ panel: Panel)
    func bringToFront(_ panel: Panel)
    /// Minimize the window to the Dock. False if the host can't.
    func minimize(_ panel: Panel) -> Bool
    /// Called from a mouse-down in the title bar: move the window with the mouse.
    func dragWindow(_ panel: Panel)
    /// Called from a mouse-dragged: start dragging files, so they can be dropped
    /// on another window or on the Finder. (x, y) is where the image's
    /// top-left corner goes, in the panel.
    func beginFileDrag(_ urls: [URL], from panel: Panel, image: Bitmap, x: Int, y: Int)
    func openInDefaultApp(_ url: URL)
    func writePasteboard(_ urls: [URL])
    func readPasteboard() -> [URL]
    func beep()
    /// Runs `f` on the main thread after a delay.
    func after(_ seconds: Double, _ f: @escaping () -> Void)
    /// The window size setting changed: re-fit every window.
    func scaleChanged()
    /// Undo's name, or what the View menu ticks, changed.
    func menuStateChanged()
    /// The screen's size in scheme pixels.
    var screenSize: (w: Int, h: Int) { get }
}

/// The mouse pointer a panel wants over a point.
public enum PointerShape { case arrow, resizeColumn }

public struct Mods: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = Mods(rawValue: 1)
    public static let command = Mods(rawValue: 2)
    public static let option = Mods(rawValue: 4)
    public static let control = Mods(rawValue: 8)
}

public enum Key: Equatable {
    case up, down, left, right, returnKey, escape, tab, backTab, backspace, forwardDelete
    case home, end, pageUp, pageDown
    case char(String)
}

public struct KeyEvent {
    public var key: Key
    public var mods: Mods
    public init(_ key: Key, _ mods: Mods = []) { self.key = key; self.mods = mods }
}

/// Commands from the menu bar.
public enum Command: String, CaseIterable {
    case newWindow, newFolder, open, openInNewWindow, closeWindow, duplicate, rename, moveToTrash
    case undo, cut, copy, paste, selectAll, minimize
    case asIcons, asList, sortByName, sortByDate, sortBySize, sortByKind
    case showHidden, showExtensions
    case back, forward, enclosing, goHome, goComputer, goApplications, goDesktop, goDocuments, goDownloads
    case settings, openTheme
}
