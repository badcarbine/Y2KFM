import Foundation
import ThemeKit

/// One file or folder as a browser window shows it.
public struct FileItem: Hashable {
    public let url: URL
    public let name: String              // the real name, extension included
    public let isDirectory: Bool         // a folder you can open in a window (not a package)
    public let isPackage: Bool           // an app or other bundle shown as one file
    public let isHidden: Bool
    public let isAlias: Bool             // a symbolic link
    public let isVolume: Bool
    public let size: Int64?              // nil for folders
    public let modified: Date?
    public let kindName: String

    public static func == (a: FileItem, b: FileItem) -> Bool { a.url == b.url }
    public func hash(into h: inout Hasher) { h.combine(url) }

    static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isPackageKey, .isHiddenKey, .isSymbolicLinkKey, .isVolumeKey,
        .fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey,
    ]

    public init(url raw: URL) {
        let url = raw.canonical
        self.url = url
        name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        let v = try? raw.resourceValues(forKeys: Set(FileItem.keys))
        let dir = v?.isDirectory ?? false
        var pkg = v?.isPackage ?? false
        #if !os(macOS)
        // Linux knows nothing of packages: treat .app folders as apps
        pkg = dir && url.pathExtension.lowercased() == "app"
        #endif
        if dir && url.pathExtension.lowercased() == "app" { pkg = true }
        isPackage = pkg
        isDirectory = dir && !pkg
        isHidden = (v?.isHidden ?? false) || name.hasPrefix(".")
        isAlias = v?.isSymbolicLink ?? false
        isVolume = v?.isVolume ?? (url.path == "/")
        size = dir && !pkg ? nil : Int64(v?.fileSize ?? 0)
        modified = v?.contentModificationDate
        if let k = v?.localizedTypeDescription, !k.isEmpty {
            kindName = k
        } else if isDirectory {
            kindName = "Folder"
        } else if pkg {
            kindName = "Application"
        } else {
            let e = url.pathExtension
            kindName = e.isEmpty ? "Document" : e.uppercased() + " document"
        }
    }

    /// The name shown, without its extension when extensions are hidden.
    public func displayName(showExtension: Bool) -> String {
        if showExtension || isDirectory { return name }
        let e = url.pathExtension
        guard !e.isEmpty, name.count > e.count + 1 else { return name }
        return String(name.dropLast(e.count + 1))
    }

    public var iconKind: IconKind {
        FileIcon.kind(path: url.path, isDirectory: isDirectory, isPackage: isPackage, isVolume: isVolume,
                      home: FileManager.default.homeDirectoryForCurrentUser.path)
    }
}

public enum SortKey: String, Codable, CaseIterable {
    case name, modified, size, kind
}

public enum Listing {
    /// The items in a folder, sorted. Hidden items only when asked for.
    public static func items(in folder: URL, showHidden: Bool) throws -> [FileItem] {
        var opts: FileManager.DirectoryEnumerationOptions = []
        if !showHidden { opts.insert(.skipsHiddenFiles) }
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: FileItem.keys,
                                                               options: opts)
        return urls.map(FileItem.init).filter { showHidden || !$0.isHidden }
    }

    public static func sorted(_ items: [FileItem], by key: SortKey, ascending: Bool) -> [FileItem] {
        func byName(_ a: FileItem, _ b: FileItem) -> Bool {
            a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        let s = items.sorted { a, b in
            switch key {
            case .name: return byName(a, b)
            case .modified:
                let da = a.modified ?? .distantPast, db = b.modified ?? .distantPast
                return da == db ? byName(a, b) : da > db          // newest first, as the Finder did
            case .size:
                let sa = a.size ?? -1, sb = b.size ?? -1
                return sa == sb ? byName(a, b) : sa > sb          // biggest first
            case .kind:
                let c = a.kindName.localizedStandardCompare(b.kindName)
                return c == .orderedSame ? byName(a, b) : c == .orderedAscending
            }
        }
        return ascending ? s : s.reversed()
    }

    /// Free space on the disk holding `url`, in bytes.
    public static func availableSpace(at url: URL) -> Int64? {
        #if os(macOS)
        if let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let n = v.volumeAvailableCapacityForImportantUsage { return n }
        #endif
        if let a = try? FileManager.default.attributesOfFileSystem(forPath: url.path),
           let n = a[.systemFreeSize] as? NSNumber { return n.int64Value }
        return nil
    }
}

/// Text in the classic Finder's style. Everything is kept to characters the
/// pixel font has.
public enum Format {
    public static func size(_ bytes: Int64?) -> String {
        guard let b = bytes else { return "—" }
        if b == 0 { return "zero K" }
        let k = Double(b) / 1024
        if k < 1000 { return "\(max(1, Int(k.rounded(.up)))) K" }
        let m = k / 1024
        if m < 1000 { return String(format: m < 10 ? "%.1f MB" : "%.0f MB", m) }
        let g = m / 1024
        if g < 1000 { return String(format: g < 10 ? "%.2f GB" : "%.1f GB", g) }
        return String(format: "%.2f TB", g / 1024)
    }

    static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, MMM d, yyyy"
        return f
    }()
    static let timeFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        return f
    }()

    /// "Tue, Dec 7, 1999, 2:35 PM", or "Today, 2:35 PM". Without the time
    /// when `withTime` is false.
    public static func date(_ d: Date?, withTime: Bool = true, now: Date = Date()) -> String {
        guard let d = d else { return "—" }
        let cal = Calendar.current
        var day = dayFormat.string(from: d)
        if cal.isDate(d, inSameDayAs: now) { day = "Today" }
        else if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { day = "Yesterday" }
        let s = withTime ? day + ", " + timeFormat.string(from: d) : day
        return s.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    public static func items(_ n: Int) -> String { n == 1 ? "1 item" : "\(n) items" }
}

extension URL {
    /// The same file always as the same URL: standardised, with no trailing
    /// slash, so URLs for one folder compare equal however they were made.
    public var canonical: URL {
        let p = standardizedFileURL.path
        return URL(fileURLWithPath: p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p, isDirectory: false)
    }
}
