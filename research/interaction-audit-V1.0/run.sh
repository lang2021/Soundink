#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
probe="Tests/SoundCanvasTests/InteractionAuditTests.swift"
if [[ -e "$probe" ]]; then
    echo "Probe destination already exists. Preserve it before replaying."
    exit 2
fi
out="${SOUNDINK_AUDIT_DIR:-$PWD/.build/interaction-audit}"
mkdir -p "$out"
cp research/interaction-audit-V1.0/InteractionAuditTests.swift "$probe"
trap 'rm -f "$probe"' EXIT
./script/build_sidebar.sh > "$out/frontend.log" 2>&1
SOUNDCANVAS_DIR="$out/notes" \
SOUNDCANVAS_TEST_SIDEBAR="$PWD/Sidebar/dist/Sidebar.html" \
SOUNDINK_AUDIT_OUTPUT="$out/results.json" \
swift test --filter InteractionAuditTests > "$out/run.log" 2>&1
python3 research/interaction-audit-V1.0/check_results.py "$out/results.json"
