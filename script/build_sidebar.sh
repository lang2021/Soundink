#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../Sidebar"
npm ci --prefer-offline --ignore-scripts --no-audit --no-fund
npm run build
