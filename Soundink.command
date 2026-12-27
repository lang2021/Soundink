#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
printf '\nSoundink · 本机发布\n\n'
make status
printf '\n1  打包并在 Finder 中显示\n2  安装或升级\n3  回退上一版\n回车退出\n\n'
read -r -p '请选择  ' choice
case "$choice" in
    1) make package && open -R "$PWD/dist/releases/current/Soundink.zip" ;;
    2) make deploy ;;
    3) make rollback ;;
    "") exit 0 ;;
    *) echo "未执行任何操作。"; exit 1 ;;
esac
