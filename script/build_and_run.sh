#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} == --install ]]; then
    SOUNDCANVAS_NO_OPEN=1 python3 -B script/cd.py deploy
    app="$HOME/Applications/SoundCanvas.app"
else
    app="$PWD/dist/SoundCanvas.app"
    ./script/prepare_vad.sh
    ./script/build_sidebar.sh
    swift build
    ./script/package_app.sh "$app" "$(swift build --show-bin-path)/SoundCanvas"
fi
if [[ ${SOUNDCANVAS_NO_OPEN:-0} != 1 ]]; then open "$app"; fi
