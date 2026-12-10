#!/bin/bash
# Builds Y2KFM.app in the build folder. Run it from this folder:  ./build-app.sh
# Needs only Apple's Command Line Tools (xcode-select --install); the full Xcode app is not required.
set -euo pipefail
cd "$(dirname "$0")"

echo "Building Y2KFM (release)…"
swift build -c release --product Y2KFM
BIN="$(swift build -c release --show-bin-path)/Y2KFM"

APP="build/Y2KFM.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Y2KFM"
cp "Themes/Studio Gray.sit" "$APP/Contents/Resources/Studio Gray.sit"
cp "Resources/Y2KFM.icns" "$APP/Contents/Resources/Y2KFM.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Y2KFM</string>
    <key>CFBundleDisplayName</key><string>Y2KFM</string>
    <key>CFBundleIdentifier</key><string>org.y2kfm.Y2KFM</string>
    <key>CFBundleExecutable</key><string>Y2KFM</string>
    <key>CFBundleIconFile</key><string>Y2KFM</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.2</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSDesktopFolderUsageDescription</key><string>Y2KFM shows the files in your Desktop folder.</string>
    <key>NSDocumentsFolderUsageDescription</key><string>Y2KFM shows the files in your Documents folder.</string>
    <key>NSDownloadsFolderUsageDescription</key><string>Y2KFM shows the files in your Downloads folder.</string>
    <key>NSRemovableVolumesUsageDescription</key><string>Y2KFM shows the files on removable disks.</string>
    <key>NSNetworkVolumesUsageDescription</key><string>Y2KFM shows the files on network disks.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Kaleidoscope Scheme</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSHandlerRank</key><string>Alternate</string>
            <key>CFBundleTypeExtensions</key><array><string>sit</string><string>hqx</string></array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# An ad-hoc signature lets the app run on this Mac.
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "(codesign skipped)"

echo
echo "Done: $APP"
echo "Open it with:  open \"$APP\""
