import Foundation

/// What to do when an item with the same name is already where a copy or
/// move is going.
public enum ConflictChoice {
    case replace, keepBoth, skip, stop
}

public struct Conflict {
    public let source: URL
    public let destination: URL
    public let isMove: Bool
}

/// Something that can be undone, and how.
public enum UndoRecord {
    case moved([(from: URL, to: URL)])          // undo: move each back
    case renamed(from: URL, to: URL)
    case created([URL])                         // copies, duplicates, new folders: undo trashes them
    case trashed([(original: URL, inTrash: URL)])

    public var actionName: String {
        switch self {
        case .moved: return "Move"
        case .renamed: return "Rename"
        case .created(let u): return u.count == 1 && u[0].hasDirectoryPath ? "New Folder" : "Copy"
        case .trashed: return "Move to Trash"
        }
    }
}

public enum FileOpError: Error, CustomStringConvertible {
    case nameEmpty, nameHasColon, alreadyExists(String), intoItself(String), cannotTrash(String)
    case failed(String, Error)

    public var description: String {
        switch self {
        case .nameEmpty: return "A name can't be empty."
        case .nameHasColon: return "Names can't contain a colon (:)."
        case .alreadyExists(let n): return "The name “\(n)” is already taken. Please choose a different name."
        case .intoItself(let n): return "“\(n)” can't be moved or copied into itself."
        case .cannotTrash(let n): return "“\(n)” couldn't be moved to the Trash."
        case .failed(let n, let e): return "“\(n)” couldn't be handled: \((e as NSError).localizedDescription)"
        }
    }
}

public enum FileOps {
    static var fm: FileManager { .default }

    /// A free name in `folder`: `name` itself if it's free, else "name 2.ext",
    /// "name 3.ext"… With `copySuffix`: "name copy.ext", "name copy 2.ext"…
    public static func freeName(_ name: String, in folder: URL, copySuffix: Bool = false) -> URL {
        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
        let base = copySuffix ? stem + " copy" : stem
        func make(_ n: Int) -> URL {
            let b = n == 1 ? base : "\(base) \(n)"
            return folder.appendingPathComponent(ext.isEmpty ? b : b + "." + ext)
        }
        var n = 1
        while fm.fileExists(atPath: make(n).path) { n += 1 }
        return make(n)
    }

    /// Whether `a` and `b` are on the same disk (a drag between them moves).
    public static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        #if os(macOS)
        let k: Set<URLResourceKey> = [.volumeIdentifierKey]
        if let va = (try? a.resourceValues(forKeys: k))?.volumeIdentifier as? NSObject,
           let vb = (try? b.resourceValues(forKeys: k))?.volumeIdentifier as? NSObject {
            return va.isEqual(vb)
        }
        return true
        #else
        var sa = stat(), sb = stat()
        guard stat(a.path, &sa) == 0, stat(b.path, &sb) == 0 else { return true }
        return sa.st_dev == sb.st_dev
        #endif
    }

    public static func validate(newName: String) throws {
        if newName.trimmingCharacters(in: .whitespaces).isEmpty { throw FileOpError.nameEmpty }
        if newName.contains(":") || newName.contains("/") { throw FileOpError.nameHasColon }
    }

    public static func rename(_ url: URL, to newName: String) throws -> UndoRecord {
        try validate(newName: newName)
        let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
        if dest.path == url.path { return .renamed(from: url, to: url) }
        // a change of case only is allowed on case-insensitive disks
        if fm.fileExists(atPath: dest.path) && dest.path.lowercased() != url.path.lowercased() {
            throw FileOpError.alreadyExists(newName)
        }
        do { try fm.moveItem(at: url, to: dest) } catch { throw FileOpError.failed(url.lastPathComponent, error) }
        return .renamed(from: url, to: dest)
    }

    public static func newFolder(in folder: URL) throws -> URL {
        let u = freeName("untitled folder", in: folder)
        do { try fm.createDirectory(at: u, withIntermediateDirectories: false) }
        catch { throw FileOpError.failed(u.lastPathComponent, error) }
        return u
    }

    public static func duplicate(_ urls: [URL]) throws -> [URL] {
        var made: [URL] = []
        for u in urls {
            let d = freeName(u.lastPathComponent, in: u.deletingLastPathComponent(), copySuffix: true)
            do { try fm.copyItem(at: u, to: d) } catch { throw FileOpError.failed(u.lastPathComponent, error) }
            made.append(d)
        }
        return made
    }

    /// Moves to the Trash. `trash` does the real work (the system's Trash on a
    /// Mac); returns where each item went.
    public static func moveToTrash(_ urls: [URL]) throws -> [(original: URL, inTrash: URL)] {
        var done: [(URL, URL)] = []
        for u in urls {
            do { done.append((u, try trashOne(u))) } catch { throw FileOpError.cannotTrash(u.lastPathComponent) }
        }
        return done.map { (original: $0.0, inTrash: $0.1) }
    }

    static func trashOne(_ u: URL) throws -> URL {
        #if os(macOS)
        var result: NSURL?
        try fm.trashItem(at: u, resultingItemURL: &result)
        return (result as URL?) ?? u
        #else
        // Linux: the freedesktop.org Trash folder
        let trash = fm.homeDirectoryForCurrentUser.appendingPathComponent(".local/share/Trash/files")
        try fm.createDirectory(at: trash, withIntermediateDirectories: true)
        let d = freeName(u.lastPathComponent, in: trash)
        try fm.moveItem(at: u, to: d)
        return d
        #endif
    }

    /// Reverses `r`. Returns the record that would redo it.
    public static func undo(_ r: UndoRecord) throws -> UndoRecord {
        switch r {
        case .moved(let pairs):
            var back: [(URL, URL)] = []
            for p in pairs.reversed() where fm.fileExists(atPath: p.to.path) {
                let dest = fm.fileExists(atPath: p.from.path) ? freeName(p.from.lastPathComponent, in: p.from.deletingLastPathComponent()) : p.from
                try fm.moveItem(at: p.to, to: dest)
                back.append((p.to, dest))
            }
            return .moved(back.map { (from: $0.0, to: $0.1) })
        case .renamed(let from, let to):
            try fm.moveItem(at: to, to: from)
            return .renamed(from: to, to: from)
        case .created(let urls):
            return .trashed(try moveToTrash(urls.filter { fm.fileExists(atPath: $0.path) }))
        case .trashed(let pairs):
            var back: [(URL, URL)] = []
            for p in pairs where fm.fileExists(atPath: p.inTrash.path) {
                let dest = fm.fileExists(atPath: p.original.path)
                    ? freeName(p.original.lastPathComponent, in: p.original.deletingLastPathComponent()) : p.original
                try fm.moveItem(at: p.inTrash, to: dest)
                back.append((p.inTrash, dest))
            }
            return .moved(back.map { (from: $0.0, to: $0.1) })
        }
    }
}

/// A copy or move of several items into a folder, run on a background
/// queue. It reports progress and asks what to do about name clashes.
public final class FileJob {
    public let sources: [URL]
    public let destination: URL
    public let isMove: Bool
    public private(set) var cancelled = false

    /// Total items (files and folders, counted inside folders) and done so far.
    public private(set) var total = 0
    public private(set) var done = 0
    public private(set) var currentName = ""

    public init(sources: [URL], destination: URL, isMove: Bool) {
        self.sources = sources
        self.destination = destination
        self.isMove = isMove
    }

    public func cancel() { cancelled = true }

    public var verb: String { isMove ? "Moving" : "Copying" }

    static func count(_ u: URL) -> Int {
        var n = 1
        if let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil) {
            for _ in e { n += 1 }
        }
        return n
    }

    /// Runs the job. `progress` and `conflict` are called on the thread that
    /// runs it. Returns what to undo it with, or nil when nothing happened.
    public func run(progress: (FileJob) -> Void, conflict: (Conflict) -> (ConflictChoice, applyToAll: Bool)) throws -> UndoRecord? {
        let fm = FileManager.default
        total = sources.reduce(0) { $0 + (isMove ? 1 : FileJob.count($1)) }
        var moved: [(from: URL, to: URL)] = []
        var created: [URL] = []
        var standing: ConflictChoice?
        func record() -> UndoRecord? {
            if isMove { return moved.isEmpty ? nil : .moved(moved) }
            return created.isEmpty ? nil : .created(created)
        }
        for src in sources {
            if cancelled { break }
            currentName = src.lastPathComponent
            progress(self)
            // into itself?
            let sp = src.standardizedFileURL.path, dp = destination.standardizedFileURL.path
            if dp == sp || dp.hasPrefix(sp + "/") { throw FileOpError.intoItself(src.lastPathComponent) }
            var dest = destination.appendingPathComponent(src.lastPathComponent)
            if isMove && src.deletingLastPathComponent().standardizedFileURL.path == dp {
                done += 1; continue                                   // already there
            }
            if fm.fileExists(atPath: dest.path) {
                let choice: ConflictChoice
                if let s = standing { choice = s } else {
                    let a = conflict(Conflict(source: src, destination: dest, isMove: isMove))
                    choice = a.0
                    if a.applyToAll { standing = a.0 }
                }
                switch choice {
                case .stop: cancelled = true; return record()
                case .skip: done += isMove ? 1 : FileJob.count(src); progress(self); continue
                case .keepBoth: dest = FileOps.freeName(src.lastPathComponent, in: destination)
                case .replace:
                    do { _ = try FileOps.trashOne(dest) } catch {
                        do { try fm.removeItem(at: dest) } catch { throw FileOpError.failed(dest.lastPathComponent, error) }
                    }
                }
            }
            do {
                if isMove {
                    try fm.moveItem(at: src, to: dest)
                    moved.append((from: src, to: dest))
                    done += 1
                } else {
                    try copyTree(src, dest)
                    created.append(dest)
                }
            } catch let e as FileOpError { throw e } catch {
                throw FileOpError.failed(src.lastPathComponent, error)
            }
            progress(self)
        }
        return record()
    }

    /// Copies item by item so progress moves and Stop works inside big folders.
    func copyTree(_ src: URL, _ dest: URL) throws {
        let fm = FileManager.default
        if cancelled { return }
        let v = try? src.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        if v?.isDirectory == true && v?.isSymbolicLink != true {
            try fm.createDirectory(at: dest, withIntermediateDirectories: false)
            done += 1
            for child in try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil) {
                if cancelled { return }
                currentName = child.lastPathComponent
                try copyTree(child, dest.appendingPathComponent(child.lastPathComponent))
            }
        } else {
            try fm.copyItem(at: src, to: dest)
            done += 1
        }
    }
}
