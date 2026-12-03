#!/bin/bash
# Optional command-line entry point using the same system dialog as the app.
set -euo pipefail
uid=$(/usr/bin/id -u)
if [ "$uid" -eq 0 ]; then
    echo "请直接运行本脚本，无需在前面加 sudo。" >&2
    exit 1
fi
rule="/etc/sudoers.d/mumudesk-$uid"
if [ "${1:-}" = "--remove" ]; then
    /usr/bin/sudo /bin/rm -f "$rule"
    echo "已撤销 MumuDesk 合盖授权。"
    exit
fi
cd "$(dirname "$0")"
exec /usr/bin/osascript ./authorize-sleep.applescript
