#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
dest="$HOME/Applications/MumuDesk.app"
if pgrep -x MumuDesk >/dev/null; then
    echo "请先从菜单栏退出正在运行的 MumuDesk，再重新安装。" >&2
    exit 1
fi
mkdir -p "$HOME/Applications"
ditto build/MumuDesk.app "$dest"
open "$dest"
echo "已安装至 $dest"
