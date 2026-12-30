#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
preview_base="$PWD/.build/scratch-preview"
mkdir -p "$preview_base"
python3 - "$preview_base/Soundink Scratch Preview.app/Contents/MacOS/ScratchPreviewHost" <<'PYHOST'
import subprocess,sys
active=subprocess.check_output(['ps','-axo','comm='],text=True).splitlines()
if sys.argv[1] in [line.strip() for line in active]:
    raise SystemExit('请先正常关闭正在运行的 Scratch 预览，再重新构建。正式版不受影响。')
PYHOST
mode="${1:---open}"
if [[ $# -gt 0 ]]; then shift; fi
case "$mode" in --open|--build|--test) ;; *) echo 'Usage: script/scratch_preview.sh [--open|--build|--test] [--note path ...]'; exit 2;; esac
python3 -B ScratchPreview/verify.py
npm ci --prefix ScratchPreview --prefer-offline --ignore-scripts --no-audit --no-fund
rm -rf ScratchPreview/dist
npm run --prefix ScratchPreview build
test -s ScratchPreview/dist/index.html
swiftc -parse-as-library ScratchPreview/PreviewHost.swift ScratchPreview/Acceptance.swift \
    -o "$preview_base/ScratchPreviewHost" -framework AppKit -framework WebKit -framework UniformTypeIdentifiers
preview_app="$preview_base/Soundink Scratch Preview.app"
mkdir -p "$preview_app/Contents/MacOS" "$preview_app/Contents/Resources/Web"
cp "$preview_base/ScratchPreviewHost" "$preview_app/Contents/MacOS/ScratchPreviewHost"
# This is an isolated artifact, never the production installer or app.
rsync -a --delete ScratchPreview/dist/ "$preview_app/Contents/Resources/Web/"
cp Assets/AppIcon.icns "$preview_app/Contents/Resources/AppIcon.icns"
cp ScratchPreview/prepare.py "$preview_app/Contents/Resources/prepare.py"
cp ScratchPreview/upstream/LICENSE "$preview_app/Contents/Resources/Scratch-LICENSE.txt"
python3 - "$preview_app" <<'PY'
from pathlib import Path
import plistlib,sys
p=Path(sys.argv[1])/'Contents/Info.plist'
p.write_bytes(plistlib.dumps({'CFBundleIdentifier':'local.soundink.scratch-preview',
 'CFBundleName':'Soundink Scratch Preview','CFBundleDisplayName':'Soundink Scratch Preview',
 'CFBundleIconFile':'AppIcon.icns','CFBundleExecutable':'ScratchPreviewHost','CFBundlePackageType':'APPL',
 'CFBundleShortVersionString':'0.19.0','CFBundleVersion':'1','NSHighResolutionCapable':True,
 'LSMinimumSystemVersion':'14.0'}))
PY
codesign --force --sign - "$preview_app"
if [[ "$mode" == --test ]]; then
    trial_root="$(mktemp -d "$preview_base/test.XXXXXX")"
    python3 -B ScratchPreview/prepare.py --root "$trial_root" "$@"
    "$preview_app/Contents/MacOS/ScratchPreviewHost" --trial-root "$trial_root" --test
elif [[ "$mode" == --open ]]; then
    trial_root="$preview_base/copies"
    python3 -B ScratchPreview/prepare.py --root "$trial_root" "$@"
    open -n "$preview_app" --args --trial-root "$trial_root"
else
    echo "$preview_app"
fi
