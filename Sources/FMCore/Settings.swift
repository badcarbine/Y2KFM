import Foundation

public enum ViewMode: String, Codable {
    case icons, list
}

/// Everything the Settings window changes, kept in the user's defaults.
public struct Settings: Codable, Equatable {
    public var themeID = ThemeLibrary.builtInID
    public var accents: [String: Int] = [:]      // accent per theme id
    public var scale = 2.0                       // window size, 1.0 = one scheme pixel per point
    public var smooth = false                    // smooth scaling instead of sharp pixels
    public var openFoldersInNewWindows = false
    public var showHidden = false
    public var showExtensions = true
    public var defaultView = ViewMode.icons
    public var sortKey = SortKey.name
    public var sortAscending = true

    public init() {}

    public static let scales: [Double] = stride(from: 1.0, through: 4.0, by: 0.25).map { $0 }

    static let key = "Y2KFMSettings"

    public static func load(_ d: UserDefaults = .standard) -> Settings {
        guard let data = d.data(forKey: key), let s = try? JSONDecoder().decode(Settings.self, from: data) else {
            return Settings()
        }
        return s
    }

    public func save(_ d: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { d.set(data, forKey: Settings.key) }
    }

    // keep loading older settings when fields are added
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        themeID = (try? c.decode(String.self, forKey: .themeID)) ?? d.themeID
        accents = (try? c.decode([String: Int].self, forKey: .accents)) ?? d.accents
        scale = (try? c.decode(Double.self, forKey: .scale)) ?? d.scale
        smooth = (try? c.decode(Bool.self, forKey: .smooth)) ?? d.smooth
        openFoldersInNewWindows = (try? c.decode(Bool.self, forKey: .openFoldersInNewWindows)) ?? d.openFoldersInNewWindows
        showHidden = (try? c.decode(Bool.self, forKey: .showHidden)) ?? d.showHidden
        showExtensions = (try? c.decode(Bool.self, forKey: .showExtensions)) ?? d.showExtensions
        defaultView = (try? c.decode(ViewMode.self, forKey: .defaultView)) ?? d.defaultView
        sortKey = (try? c.decode(SortKey.self, forKey: .sortKey)) ?? d.sortKey
        sortAscending = (try? c.decode(Bool.self, forKey: .sortAscending)) ?? d.sortAscending
    }
}
