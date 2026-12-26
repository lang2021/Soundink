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
./script/package_app.sh "$app" "$(swift build --show-bin-path)/SoundCanvas"
if [[ ${1:-} == --install && ! -e "$HOME/.local/bin/soundcanvas" ]]; then
    ln -s "$app/Contents/MacOS/SoundCanvas" "$HOME/.local/bin/soundcanvas"
fi
if [[ ${SOUNDCANVAS_NO_OPEN:-0} != 1 ]]; then open "$app"; fi
