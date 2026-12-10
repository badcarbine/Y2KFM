// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Y2KFM",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ThemeKit", targets: ["ThemeKit"]),
        .executable(name: "y2kfm-preview", targets: ["ThemePreview"]),
    ],
    targets: [
        // Kaleidoscope schemes: unpacking, resources, images and drawing.
        // Plain Swift (no AppKit), so it builds and is tested on Linux too.
        .target(name: "ThemeKit"),
        // Renders a scheme's windows and controls to PNG files.
        .executableTarget(name: "ThemePreview", dependencies: ["ThemeKit"]),
        .testTarget(
            name: "ThemeKitTests",
            dependencies: ["ThemeKit"]
        ),
    ]
)
