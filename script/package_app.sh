#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:?Expected output .app path}"
executable="${2:?Expected built SoundCanvas executable}"
version="$(plutil -extract version raw Sidebar/package.json)"
build="$(plutil -extract macBuild raw Sidebar/package.json)"
revision="${3:-development}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[1-9][0-9]*$ ]]
[[ "$revision" == development || "$revision" =~ ^[0-9a-f]{40}$ ]]
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Refiner/refine.py Assets/AppIcon.icns Sidebar/dist/Sidebar.html Sidebar/dist/Manuscript.html Sidebar/dist/Mermaid.js Sidebar/dist/Sidebar-Licenses.txt "$app/Contents/Resources/"
test -s Sidebar/dist/reference/production.html
ditto Sidebar/dist/reference "$app/Contents/Resources/ReferenceWeb"
cp "$executable" "$app/Contents/MacOS/SoundCanvas"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleExecutable</key><string>SoundCanvas</string>
<key>CFBundleIdentifier</key><string>local.soundcanvas.diary</string>
<key>CFBundleName</key><string>Soundink</string>
<key>CFBundleDisplayName</key><string>Soundink</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>SoundCanvasRevision</key><string>$revision</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSEnvironment</key><dict>
    <key>MallocLargeCache</key><string>0</string>
</dict>
<key>CFBundleDocumentTypes</key>
<array><dict>
    <key>CFBundleTypeName</key><string>Markdown</string>
    <key>CFBundleTypeRole</key><string>Editor</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>net.daringfireball.markdown</string></array>
    <key>CFBundleTypeExtensions</key><array><string>md</string><string>markdown</string></array>
</dict></array>
<key>UTImportedTypeDeclarations</key>
<array><dict>
    <key>UTTypeIdentifier</key><string>net.daringfireball.markdown</string>
    <key>UTTypeDescription</key><string>Markdown</string>
    <key>UTTypeConformsTo</key><array><string>public.plain-text</string></array>
    <key>UTTypeTagSpecification</key><dict>
        <key>public.filename-extension</key><array><string>md</string><string>markdown</string></array>
        <key>public.mime-type</key><string>text/markdown</string>
    </dict>
</dict></array>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSMicrophoneUsageDescription</key><string>录制语音日记并在本机转录。</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
