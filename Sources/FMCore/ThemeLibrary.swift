import Foundation
import ThemeKit

/// The themes the user has opened, kept in the app's own folder, plus the
/// built-in one.
public final class ThemeLibrary {
    public static let builtInID = "builtin"

    public struct Entry: Codable, Equatable {
        public var id: String
        public var name: String
        public var file: String          // the scheme's resource fork, in the library folder
        public var added: Date
    }

    public let folder: URL
    let builtIn: URL?
    public private(set) var entries: [Entry] = []

    /// `builtIn` is the Studio Gray archive inside the app.
    public init(folder: URL, builtIn: URL?) {
        self.folder = folder
        self.builtIn = builtIn
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let d = try? Data(contentsOf: indexURL), let e = try? JSONDecoder().decode([Entry].self, from: d) {
            entries = e.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.file).path) }
        }
    }

    /// The usual place: ~/Library/Application Support/Y2KFM/Themes on a Mac.
    public static var defaultFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".y2kfm")
        return base.appendingPathComponent("Y2KFM/Themes")
    }

    var indexURL: URL { folder.appendingPathComponent("themes.json") }

    func saveIndex() {
        if let d = try? JSONEncoder().encode(entries) { try? d.write(to: indexURL, options: .atomic) }
    }

    /// The built-in theme first, then the others in the order they were added.
    public var all: [(id: String, name: String)] {
        [(ThemeLibrary.builtInID, builtInName)] + entries.map { ($0.id, $0.name) }
    }

    public var builtInName: String { "Studio Gray" }

    public func load(_ id: String) throws -> Theme {
        if id == ThemeLibrary.builtInID {
            guard let u = builtIn else { throw ArchiveError.notAScheme }
            let files = try SchemeArchive.schemes(in: [UInt8](try Data(contentsOf: u)), fileName: u.lastPathComponent)
            guard let f = files.first else { throw ArchiveError.notAScheme }
            return try Theme(file: f)
        }
        guard let e = entries.first(where: { $0.id == id }) else { throw ArchiveError.notAScheme }
        let bytes = [UInt8](try Data(contentsOf: folder.appendingPathComponent(e.file)))
        return Theme(name: e.name, fork: try ResourceFork(bytes))
    }

    /// Reads a .sit or .sit.hqx and adds every scheme in it. Returns their
    /// ids. A scheme already in the list (same name) is replaced.
    @discardableResult
    public func add(_ url: URL) throws -> [String] {
        let bytes = [UInt8](try Data(contentsOf: url))
        let files = try SchemeArchive.schemes(in: bytes, fileName: url.lastPathComponent)
        guard !files.isEmpty else { throw ArchiveError.notAScheme }
        var ids: [String] = []
        for f in files {
            _ = try Theme(file: f)                          // make sure it reads
            let name = f.name.isEmpty ? url.deletingPathExtension().lastPathComponent : f.name
            if let old = entries.firstIndex(where: { $0.name == name }) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(entries[old].file))
                entries.remove(at: old)
            }
            let id = UUID().uuidString
            let file = id + ".rsrc"
            try Data(f.fork).write(to: folder.appendingPathComponent(file))
            entries.append(Entry(id: id, name: name, file: file, added: Date()))
            ids.append(id)
        }
        saveIndex()
        return ids
    }

    public func remove(_ id: String) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(entries[i].file))
        entries.remove(at: i)
        saveIndex()
    }

    /// Whether a file looks like a theme archive.
    public static func isThemeFile(_ url: URL) -> Bool {
        let n = url.lastPathComponent.lowercased()
        return n.hasSuffix(".sit") || n.hasSuffix(".hqx") || n.hasSuffix(".sea") || n.hasSuffix(".bin")
            || n.hasSuffix(".rsrc")
    }
}
