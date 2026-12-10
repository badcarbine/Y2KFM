// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Y2KFM",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Y2KFM", targets: ["Y2KFM"]),
        .library(name: "ThemeKit", targets: ["ThemeKit"]),
        .executable(name: "y2kfm-preview", targets: ["ThemePreview"]),
        .executable(name: "y2kfm-selftest", targets: ["SelfTest"]),
    ],
    targets: [
        // Kaleidoscope schemes: unpacking, resources, images and drawing.
        // Plain Swift (no AppKit), so it builds and is tested on Linux too.
        .target(name: "ThemeKit"),
        // Files, settings, file operations and the theme list. Plain Swift.
        .target(name: "FMCore", dependencies: ["ThemeKit"]),
        // The themed windows, controls, menus and dialogs, drawn to bitmaps.
        // Plain Swift too: the Mac app only shows its pictures and passes on
        // mouse and keyboard events.
        .target(name: "FMUI", dependencies: ["ThemeKit", "FMCore"]),
        // The Mac app: real windows, the menu bar, drag and drop, the Trash.
        .executableTarget(name: "Y2KFM", dependencies: ["FMUI", "FMCore", "ThemeKit"]),
        // Renders a scheme's windows and controls to PNG files.
        .executableTarget(name: "ThemePreview", dependencies: ["ThemeKit"]),
        // Checks the engine and the app's logic, and can draw the app's
        // windows to PNG: swift run y2kfm-selftest [screenshot-folder].
        // A plain program rather than a test target, because swift test
        // needs the full Xcode app on a Mac.
        .executableTarget(name: "SelfTest", dependencies: ["ThemeKit", "FMCore", "FMUI"]),
    ]
)
