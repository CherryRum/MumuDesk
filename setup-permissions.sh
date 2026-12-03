#!/bin/bash
# Run as your normal user. sudo validates the two commands and installs the rule.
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
temp=$(/usr/bin/mktemp)
trap '/bin/rm -f "$temp"' EXIT
printf '#%s ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n' "$uid" > "$temp"
/usr/sbin/visudo -cf "$temp"
/usr/bin/sudo /usr/bin/install -o root -g wheel -m 0440 "$temp" "$rule"
echo "已授权。现在可以点击菜单栏图标切换合盖状态。"
