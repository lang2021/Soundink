#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./script/prepare_vad.sh
mkdir -p .build
export SOUNDCANVAS_DIR="$(mktemp -d "$PWD/.build/ci.XXXXXX")"
trap 'rm -rf "$SOUNDCANVAS_DIR"' EXIT
export SOUNDCANVAS_FIXTURE="$SOUNDCANVAS_DIR/mixed/audio.wav"
python3 Tests/fixture.py "$SOUNDCANVAS_DIR/mixed"
swift build
swift test
python3 Tests/cli.py "$(swift build --show-bin-path)/SoundCanvas"
