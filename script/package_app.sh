#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:?Expected output .app path}"
executable="${2:?Expected built SoundCanvas executable}"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Assets/AppIcon.icns Sidebar/dist/Sidebar.html Sidebar/dist/Sidebar-Licenses.txt "$app/Contents/Resources/"
cp "$executable" "$app/Contents/MacOS/SoundCanvas"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>SoundCanvas</string>
<key>CFBundleIdentifier</key><string>local.soundcanvas.diary</string>
<key>CFBundleName</key><string>SoundCanvas</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundleShortVersionString</key><string>0.9.3</string>
<key>CFBundleVersion</key><string>27</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSMicrophoneUsageDescription</key><string>录制语音日记并在本机转录。</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
