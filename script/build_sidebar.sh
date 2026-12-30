#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../Sidebar"
npm ci --prefer-offline --ignore-scripts --no-audit --no-fund
npm run build

cd ../ScratchPreview
python3 verify.py
npm ci --prefer-offline --ignore-scripts --no-audit --no-fund
npx tsc --noEmit
npx vite build --mode desktop
cat upstream/LICENSE ../Sidebar/dist/reference/.vite/license.md >> ../Sidebar/dist/Sidebar-Licenses.txt
