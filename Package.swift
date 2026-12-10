// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Y2KFM",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ThemeKit", targets: ["ThemeKit"]),
        .executable(name: "y2kfm-preview", targets: ["ThemePreview"]),
        .executable(name: "y2kfm-selftest", targets: ["SelfTest"]),
    ],
    targets: [
        // Kaleidoscope schemes: unpacking, resources, images and drawing.
        // Plain Swift (no AppKit), so it builds and is tested on Linux too.
        .target(name: "ThemeKit"),
        // Renders a scheme's windows and controls to PNG files.
        .executableTarget(name: "ThemePreview", dependencies: ["ThemeKit"]),
        // Checks the engine: swift run y2kfm-selftest. A plain program rather than
        // a test target, because swift test needs the full Xcode app on a Mac.
        .executableTarget(name: "SelfTest", dependencies: ["ThemeKit"]),
    ]
)
