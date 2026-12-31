#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
preview=false
if [[ ${1:-} == --plan ]]; then preview=true; shift; fi
checks="$(python3 -B script/quality_plan.py "$@")"
if "$preview"; then echo "$checks"; exit 0; fi
echo "SoundCanvas checks: $checks"
has() { [[ " $checks " == *" $1 "* ]]; }

if has gate; then
    for file in Soundink.command .githooks/pre-merge-commit .githooks/post-merge script/*.sh; do bash -n "$file"; done
    ruby -ryaml -e 'YAML.parse_file(ARGV.fetch(0))' .github/workflows/quality.yml
    python3 -B Tests/quality_plan_test.py
fi
if has refiner; then
    bash -n script/install_refiner.sh
    python3 -B Tests/refiner_test.py
fi
if has preview; then
    python3 -B Tests/scratch_preview_test.py
    ./script/scratch_preview.sh --test
fi
if ! has swift; then exit 0; fi

mkdir -p .build
SOUNDCANVAS_DIR="$(mktemp -d "$PWD/.build/ci.XXXXXX")"
export SOUNDCANVAS_DIR
# Match the packaged app's pre-main Launch Services allocator configuration.
export MallocLargeCache=0
trap 'rm -rf "$SOUNDCANVAS_DIR"' EXIT
suites=()
if has ui; then
    ./script/build_sidebar.sh
    node --experimental-strip-types ScratchPreview/production/pages.test.mjs
    export SOUNDCANVAS_TEST_SIDEBAR="$PWD/Sidebar/dist/Sidebar.html"
    suites+=(ReadingTests SidebarTests ClipboardTests ReferenceEditorTests FolderVersionUITests)
fi
if has refiner; then suites+=(LocalProofTests); fi
if has journal; then suites+=(JournalTests JournalToolsTests RevisionTests GitHistoryTests FolderVersionsTests); fi
if has transcript; then suites+=(TranscriptTests); fi
if has audio; then suites+=(FinishTests ReplayTests); fi
if has transcript || has model; then ./script/prepare_vad.sh; fi
if has model; then
    export SOUNDCANVAS_FIXTURE="$SOUNDCANVAS_DIR/mixed/audio.wav"
    python3 Tests/fixture.py "$SOUNDCANVAS_DIR/mixed"
fi
if has full; then
    swift test
elif has journal || has transcript; then
    filter="$(IFS='|'; echo "${suites[*]}")"
    echo "Swift: $filter"
    swift test --filter "$filter"
else
    swift build
fi
if has bundle; then
    app="$SOUNDCANVAS_DIR/Soundink.app"
    ./script/package_app.sh "$app" "$(swift build --show-bin-path)/SoundCanvas"
    icon="$(plutil -extract CFBundleIconFile raw "$app/Contents/Info.plist")"
    resource="$app/Contents/Resources/$icon"
    cmp Assets/AppIcon.icns "$resource"
    cmp Sidebar/dist/Manuscript.html "$app/Contents/Resources/Manuscript.html"
    cmp Sidebar/dist/Mermaid.js "$app/Contents/Resources/Mermaid.js"
    cmp Refiner/refine.py "$app/Contents/Resources/refine.py"
    iconutil -c iconset "$resource" -o "$SOUNDCANVAS_DIR/AppIcon.iconset"
    for size in 16 32 128 256 512; do
        for scale in '' '@2x'; do
            test -s "$SOUNDCANVAS_DIR/AppIcon.iconset/icon_${size}x${size}${scale}.png"
        done
    done
    echo "Signed app and ten icon representations verified"
    if has cd; then
        SOUNDCANVAS_TEST_APP="$app" python3 -B Tests/cd_test.py
    fi
fi
if has cli; then python3 Tests/cli.py "$(swift build --show-bin-path)/SoundCanvas"; fi
