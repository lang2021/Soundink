#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} == --install ]]; then
    SOUNDCANVAS_NO_OPEN=1 python3 -B script/cd.py deploy
    app="$HOME/Applications/Soundink.app"
else
    mkdir -p .build
    preview="$(mktemp -d "$PWD/.build/preview.XXXXXX")"
    trap 'rm -rf "$preview"' EXIT
    app="$preview/Soundink Preview.app"
    ./script/prepare_vad.sh
    ./script/build_sidebar.sh
    swift build
    ./script/package_app.sh "$app" "$(swift build --show-bin-path)/SoundCanvas"
    plutil -replace CFBundleIdentifier -string local.soundcanvas.preview "$app/Contents/Info.plist"
    plutil -replace CFBundleName -string "Soundink Preview" "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "Soundink Preview" "$app/Contents/Info.plist"
    plutil -remove CFBundleDocumentTypes "$app/Contents/Info.plist"
    codesign --force --sign - "$app"
    if [[ ${SOUNDCANVAS_NO_OPEN:-0} != 1 ]]; then open -n -W "$app"; fi
    exit 0
fi
if [[ ${SOUNDCANVAS_NO_OPEN:-0} != 1 ]]; then open "$app"; fi
