// A Kaleidoscope scheme, ready to draw with.
//
// Two kinds of scheme exist:
//  - Kaleidoscope 2 schemes draw each window from a picture of a whole window
//    ('cicn') plus a layout ('wnd#') saying which parts stretch.
//  - Kaleidoscope 1 schemes (Studio Gray is one) give the pieces: close box,
//    grow box, title-bar "racing stripes", and the title bar's colours
//    ('clut' -14336 / -14335). Y2KFM builds the frame around them.

public enum WindowKind: CaseIterable {
    case document, dialog, alert, utility
}

public enum ControlState {
    case normal, pressed, disabled
}

/// One of the scheme's accent colours (Kaleidoscope 1.7's "highlight colours").
public struct Accent {
    public let name: String
    /// The menu highlight: the colour of a chosen menu item and of thumbs.
    public let color: RGB
    /// Text on that colour.
    public let textColor: RGB
    let menuID: Int
    let progressID: Int?
    let thumbBaseID: Int?
    let patternID: Int?
}

public final class Theme {
    public let name: String
    public let fork: ResourceFork
    public let isLayoutScheme: Bool         // Kaleidoscope 2 ('wnd#' layouts)
    public private(set) var accents: [Accent] = []
    /// Index into `accents`.
    public var accentIndex = 0

    // colours used by everything drawn
    public private(set) var content = RGB.white          // window background
    public private(set) var text = RGB.black
    public private(set) var dimText = RGB(128, 128, 128)
    public private(set) var dialogBackground = RGB(221, 221, 221)

    var images: [String: Bitmap] = [:]
    var layouts: [Int: WindowLayout] = [:]

    public convenience init(file: SchemeFile) throws {
        try self.init(name: file.name, fork: ResourceFork(file.fork))
    }

    public init(name: String, fork: ResourceFork) {
        self.name = Theme.cleanName(name)
        self.fork = fork
        var layoutScheme = false
        if let res = fork["wnd#", -14336], let layout = WindowLayout(res.data),
           let active = Theme.cicn(fork, -14335) ?? Theme.cicn(fork, -14336),
           layout.fits(active.width, active.height) {
            layoutScheme = true
            layouts[-14336] = layout
            if let res = fork["wnd#", -14332], let rolled = WindowLayout(res.data),
               let pic = Theme.cicn(fork, -14331) ?? Theme.cicn(fork, -14332), rolled.fits(pic.width, pic.height) {
                layouts[-14332] = rolled
            }
        }
        isLayoutScheme = layoutScheme
        findAccents()
        findColors()
    }

    static func cleanName(_ s: String) -> String {
        var n = s
        for suffix in [".sit", ".hqx", ".bin", ".rsrc"] where n.lowercased().hasSuffix(suffix) {
            n.removeLast(suffix.count)
        }
        // schemes are often named "D' Name" or "• Name" so they sort first
        for prefix in ["D' ", "D'", "\u{2022} ", "\u{2022}"] where n.hasPrefix(prefix) {
            n.removeFirst(prefix.count)
        }
        return n.trimmingCharacters(in: " ")
    }

    // MARK: resources

    static func cicn(_ fork: ResourceFork, _ id: Int) -> Bitmap? {
        fork["cicn", id].flatMap { QuickDraw.cicn($0.data) }
    }

    public func cicn(_ id: Int) -> Bitmap? {
        let key = "cicn\(id)"
        if let b = images[key] { return b }
        guard let b = Theme.cicn(fork, id) else { return nil }
        images[key] = b
        return b
    }

    public func ppat(_ id: Int) -> Bitmap? {
        let key = "ppat\(id)"
        if let b = images[key] { return b }
        guard let b = fork["ppat", id].flatMap({ QuickDraw.ppat($0.data) }) else { return nil }
        images[key] = b
        return b
    }

    func clut(_ id: Int) -> [RGB]? {
        fork["clut", id].map { QuickDraw.clut($0.data) }
    }

    /// A piece's "corner": how many columns at each side stay fixed when it
    /// is stretched ('cinf' byte 0). Kaleidoscope 2 only.
    func corner(_ id: Int, default d: Int) -> Int {
        guard let b = fork["cinf", id]?.data, b.count >= 1 else { return d }
        return b.u8(0)
    }

    // MARK: accents

    private func findAccents() {
        // Kaleidoscope 1.7: eight original colours, then ten added in 1.7.3
        let groups: [(menu: Int, progress: Int, thumbs: Int, pattern: Int, n: Int)] = [
            (-12287, -10223, -10208, -10064, 8),
            (-12256, -10080, -9472, -10080, 10),
        ]
        for g in groups {
            for i in 0..<g.n {
                let menuID = g.menu + i
                guard let res = fork["cicn", menuID], let img = QuickDraw.cicn(res.data) else { continue }
                var name = res.name
                for s in [" Menu Highlight", " Highlight"] where name.hasSuffix(s) { name.removeLast(s.count) }
                if name.isEmpty { name = "Colour \(accents.count + 1)" }
                // the piece is a tiny menu item: highlight fill round its text colour
                let color = img.color(1, 0) ?? img.average ?? RGB(0x33, 0x33, 0x99)
                let textColor = img.color(img.width / 2, img.height / 2) ?? .white
                accents.append(Accent(
                    name: name, color: color, textColor: textColor, menuID: menuID,
                    progressID: isLayoutScheme ? nil : g.progress + i,
                    thumbBaseID: fork.has("cicn", g.thumbs + 4 * i) ? g.thumbs + 4 * i : nil,
                    patternID: fork.has("ppat", g.pattern + i) ? g.pattern + i : nil))
            }
        }
        // Mac OS 8's own default was Lavender
        if let i = accents.firstIndex(where: { $0.name.lowercased() == "lavender" }) { accentIndex = i }
    }

    public var accent: Accent? {
        accents.indices.contains(accentIndex) ? accents[accentIndex] : nil
    }

    /// The colour of a selection: the accent, or the scheme's menu highlight.
    public var selection: RGB {
        if let a = accent { return a.color }
        // Kaleidoscope 2: the selected menu item's pattern or picture
        for img in [ppat(-12238), cicn(-12238), ppat(-12236), cicn(-12236), cicn(-12287)] {
            if let c = img?.average { return c }
        }
        return RGB(0x33, 0x33, 0x99)
    }

    public var selectionText: RGB {
        if let a = accent { return a.textColor }
        return selection.luma < 140 ? .white : .black
    }

    /// The lighter highlight for selected names and text (Mac OS 8's
    /// "highlight colour"), with black text on it.
    public var highlight: RGB {
        selection.mix(.white, 175)
    }

    // MARK: colours

    private func findColors() {
        if let d = fork["dctb", -14336]?.data ?? fork["actb", -14336]?.data {
            let t = QuickDraw.colorTable(d, 0).colors
            if let bg = t[0] { dialogBackground = bg }
        }
        if isLayoutScheme, let layout = layouts[-14336], let img = cicn(-14335) ?? cicn(-14336) {
            let c = layout.content
            if let px = img.color((c.left + c.right) / 2, (c.top + c.bottom) / 2) { content = px }
        }
        text = content.luma < 128 ? RGB(240, 240, 240) : .black
        dimText = text.mix(content, 110)
    }

    // MARK: title bar colours (Kaleidoscope 1)

    struct TitleColors {
        var frame: RGB, background: RGB, text: RGB, light: RGB, dark: RGB
    }

    func titleColors(active: Bool) -> TitleColors {
        if let t = clut(active ? -14336 : -14335), t.count >= 5 {
            return TitleColors(frame: t[0], background: t[1], text: t[2], light: t[3], dark: t[4])
        }
        let box = cicn(active ? -14332 : -14336)
        let bg = box?.color(1, (box?.height ?? 2) / 2) ?? (active ? RGB(0xCC, 0xCC, 0xCC) : RGB(0xEE, 0xEE, 0xEE))
        let fr = box?.color(0, 0) ?? .black
        return TitleColors(frame: fr, background: bg, text: active ? .black : RGB(0x80, 0x80, 0x80),
                           light: bg.mix(.white, 160), dark: bg.mix(.black, 110))
    }
}

/// A Kaleidoscope 2 window layout ('wnd#'): the content rectangle, the title
/// rectangle, and how the picture's rows and edges stretch.
struct WindowLayout {
    struct Rect { var top: Int, left: Int, bottom: Int, right: Int }
    var content = Rect(top: 0, left: 0, bottom: 0, right: 0)
    var title: Rect?
    /// The close, zoom and collapse boxes (parts 1, 2 and 3), where the scheme has them.
    var closeBox: Rect?, zoomBox: Rect?, collapseBox: Rect?
    var topList: [(part: Int, end: Int)] = []
    var bottomList: [(part: Int, end: Int)] = []
    var leftList: [(part: Int, end: Int)] = []

    init?(_ b: [UInt8]) {
        var p = 0
        let n = b.s16(p) + 1
        p += 2
        guard n > 0 else { return nil }
        var haveContent = false
        for _ in 0..<n {
            guard p + 10 <= b.count else { return nil }
            let part = b.s16(p)
            let r = Rect(top: b.s16(p + 2), left: b.s16(p + 4), bottom: b.s16(p + 6), right: b.s16(p + 8))
            if part == 0 { content = r; haveContent = true }
            if part == 4 { title = r }
            let real = r.bottom > r.top && r.right > r.left
            if part == 1 && real { closeBox = r }
            if part == 2 && real { zoomBox = r }
            if part == 3 && real { collapseBox = r }
            p += 10
        }
        guard haveContent else { return nil }
        var lists: [[(Int, Int)]] = []
        for _ in 0..<3 {
            guard p + 2 <= b.count else { return nil }
            let k = b.s16(p) + 1
            p += 2
            var l: [(Int, Int)] = []
            for _ in 0..<max(0, k) {
                guard p + 4 <= b.count else { return nil }
                l.append((b.s16(p), b.s16(p + 2)))
                p += 4
            }
            lists.append(l)
        }
        topList = lists[0].map { (part: $0.0, end: $0.1) }
        bottomList = lists[1].map { (part: $0.0, end: $0.1) }
        leftList = lists[2].map { (part: $0.0, end: $0.1) }
    }

    func fits(_ w: Int, _ h: Int) -> Bool {
        content.top >= 0 && content.left >= 0 && content.right > content.left &&
            content.bottom > content.top && content.right <= w && content.bottom <= h
    }
}

extension String {
    func trimmingCharacters(in set: Character) -> String {
        var s = Substring(self)
        while s.first == set { s.removeFirst() }
        while s.last == set { s.removeLast() }
        return String(s)
    }
}

