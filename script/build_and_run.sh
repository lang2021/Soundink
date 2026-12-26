#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/SoundCanvas.app"
if [[ ${1:-} == --install ]]; then
    app="$HOME/Applications/SoundCanvas.app"
    mkdir -p "$HOME/.local/bin"
fi
./script/prepare_vad.sh
./script/build_sidebar.sh
swift build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Sidebar/dist/Sidebar.html Sidebar/dist/Sidebar-Licenses.txt "$app/Contents/Resources/"
cp "$(swift build --show-bin-path)/SoundCanvas" "$app/Contents/MacOS/SoundCanvas"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>SoundCanvas</string>
<key>CFBundleIdentifier</key><string>local.soundcanvas.diary</string>
<key>CFBundleName</key><string>SoundCanvas</string>
<key>CFBundleShortVersionString</key><string>0.7.10</string>
<key>CFBundleVersion</key><string>20</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSMicrophoneUsageDescription</key><string>录制语音日记并在本机转录。</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify "$app"
if [[ ${1:-} == --install && ! -e "$HOME/.local/bin/soundcanvas" ]]; then
    ln -s "$app/Contents/MacOS/SoundCanvas" "$HOME/.local/bin/soundcanvas"
fi
if [[ ${SOUNDCANVAS_NO_OPEN:-0} != 1 ]]; then open "$app"; fi
