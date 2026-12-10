// Finder icons from a theme. The scheme's own icon is used when it has one
// for the kind of item; everything else gets its generic document, folder or
// application icon.

public enum IconKind: Hashable, CaseIterable {
    case document, folder, application, stationery, preferences, deskAccessory, `extension`
    case trash, fullTrash, privateFolder, openFolder
    case systemFolder, appleMenuFolder, startupFolder, ownedFolder, dropFolder, sharedFolder
    case mountedFolder, controlPanelFolder, printMonitorFolder, preferencesFolder, extensionsFolder
    case fontsFolder, hardDisk, floppy, cdrom, ramDisk, fileServer, desktop

    /// The Mac OS resource ID for this icon ('ICN#' family).
    public var resourceID: Int {
        switch self {
        case .document: return -4000
        case .folder: return -3999
        case .openFolder: return -3997
        case .floppy: return -3998
        case .application: return -3996
        case .hardDisk: return -3995
        case .privateFolder: return -3994
        case .trash: return -3993
        case .desktop: return -3992
        case .deskAccessory: return -3991
        case .ramDisk: return -3988
        case .cdrom: return -3987
        case .stationery: return -3985
        case .fullTrash: return -3984
        case .systemFolder: return -3983
        case .appleMenuFolder: return -3982
        case .startupFolder: return -3981
        case .ownedFolder: return -3980
        case .dropFolder: return -3979
        case .sharedFolder: return -3978
        case .mountedFolder: return -3977
        case .controlPanelFolder: return -3976
        case .printMonitorFolder: return -3975
        case .preferencesFolder: return -3974
        case .extensionsFolder: return -3973
        case .fileServer: return -3972
        case .preferences: return -3971
        case .fontsFolder: return -3968
        case .extension: return -16415
        }
    }

    /// What to use when the theme has no icon of this kind.
    public var fallback: IconKind? {
        switch self {
        case .document, .folder, .application: return nil
        case .stationery, .preferences, .extension: return .document
        case .deskAccessory: return .application
        case .fullTrash: return .trash
        case .trash: return .folder
        case .hardDisk, .floppy, .cdrom, .ramDisk, .fileServer, .desktop: return .mountedFolder
        default: return .folder
        }
    }
}

extension Theme {
    /// The icon for `kind`, 32x32 (or 16x16 when `small`). Never nil for a
    /// theme that has the generic icons; nil only if it has none at all.
    public func icon(_ kind: IconKind, small: Bool = false) -> Bitmap? {
        var k: IconKind? = kind
        while let cur = k {
            if let img = rawIcon(cur.resourceID, small: small) { return img }
            k = cur.fallback
        }
        return nil
    }

    func rawIcon(_ id: Int, small: Bool) -> Bitmap? {
        let key = "icon\(id)\(small ? "s" : "")"
        if let img = images[key] { return img }
        var img = QuickDraw.icon(fork, id: id, small: small)
        if img == nil, small, let big = QuickDraw.icon(fork, id: id, small: false) {
            img = big.halved()
        }
        if let i = img { images[key] = i }
        return img
    }

    /// The icon with the selection darkening the Finder draws on a selected item.
    public func selectedIcon(_ kind: IconKind, small: Bool = false) -> Bitmap? {
        guard var img = icon(kind, small: small) else { return nil }
        for i in img.pixels.indices where img.pixels[i] >> 24 != 0 {
            let p = img.pixels[i]
            let c = RGB(UInt8(p >> 16 & 0xFF), UInt8(p >> 8 & 0xFF), UInt8(p & 0xFF)).mix(.black, 110)
            img.pixels[i] = p & 0xFF00_0000 | c.argb & 0x00FF_FFFF
        }
        return img
    }
}

extension Bitmap {
    /// Half the size, keeping hard edges: each 2x2 block becomes one pixel,
    /// opaque if at least two of its pixels are.
    public func halved() -> Bitmap {
        var out = Bitmap(width: max(1, width / 2), height: max(1, height / 2))
        for y in 0..<out.height {
            for x in 0..<out.width {
                var r = 0, g = 0, b = 0, n = 0
                for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    let p = self[min(width - 1, x * 2 + dx), min(height - 1, y * 2 + dy)]
                    if p >> 24 != 0 {
                        r += Int(p >> 16 & 0xFF); g += Int(p >> 8 & 0xFF); b += Int(p & 0xFF); n += 1
                    }
                }
                if n >= 2 { out[x, y] = RGB(UInt8(r / n), UInt8(g / n), UInt8(b / n)).argb }
            }
        }
        return out
    }
}

/// Which icon an item in the file system gets.
public enum FileIcon {
    /// - Parameters:
    ///   - path: the item's full path ("/Users/me/Documents").
    ///   - isDirectory: a folder (not a package).
    ///   - isPackage: an application or other bundle shown as one file.
    ///   - isVolume: the root of a mounted disk.
    ///   - home: the user's home folder.
    public static func kind(path: String, isDirectory: Bool, isPackage: Bool = false,
                            isVolume: Bool = false, isNetwork: Bool = false,
                            isRemovable: Bool = false, isEmptyTrash: Bool = true,
                            home: String) -> IconKind {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        let ext = name.contains(".") ? name.split(separator: ".").last!.lowercased() : ""
        if isVolume {
            if isNetwork { return .fileServer }
            if path == "/" { return .hardDisk }
            if ext == "dmg" || isRemovable { return .floppy }
            return .hardDisk
        }
        if isPackage || (isDirectory && ext == "app") {
            switch ext {
            case "app": return .application
            case "kext", "plugin", "bundle", "component", "prefpane", "appex", "qlgenerator", "mdimporter":
                return .extension
            default: return .document
            }
        }
        if isDirectory {
            let lib = home + "/Library"
            switch path {
            case "/System", "/System/Library": return .systemFolder
            case home + "/.Trash": return isEmptyTrash ? .trash : .fullTrash
            case home + "/Desktop": return .desktop
            case "/Users/Shared": return .sharedFolder
            case home + "/Public/Drop Box": return .dropFolder
            case home + "/Public": return .sharedFolder
            case home: return .ownedFolder
            case "/Volumes": return .mountedFolder
            case lib + "/Preferences", "/Library/Preferences": return .preferencesFolder
            case lib + "/Fonts", "/Library/Fonts", "/System/Library/Fonts": return .fontsFolder
            case "/Library/Extensions", "/System/Library/Extensions": return .extensionsFolder
            case lib + "/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons",
                 "/Library/StartupItems": return .startupFolder
            case lib + "/PreferencePanes", "/Library/PreferencePanes", "/System/Library/PreferencePanes":
                return .controlPanelFolder
            case "/Library/Printers": return .printMonitorFolder
            case "/Applications", "/System/Applications": return .appleMenuFolder
            default: return .folder
            }
        }
        if path.hasPrefix(home + "/Library/Preferences/") || path.hasPrefix("/Library/Preferences/") {
            return .preferences
        }
        switch ext {
        case "plist" where path.contains("/Preferences/"): return .preferences
        case "kext", "plugin", "dylib", "so": return .extension
        case "command", "tool": return .application
        default: break
        }
        return .document
    }
}
