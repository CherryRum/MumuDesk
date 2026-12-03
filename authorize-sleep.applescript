-- Capture the invoking account before macOS authorizes the administrator operation.
set accountID to do shell script "/usr/bin/id -ru"
if accountID is "0" then error "请以当前登录用户的身份授权。"
set installRule to "set -eu
umask 077
uid=" & quoted form of accountID & "
dir=/private/etc/sudoers.d
tmp=$(/usr/bin/mktemp \"$dir/.mumudesk.XXXXXXXX\")
trap '/bin/rm -f \"$tmp\"' EXIT
printf '#%s ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\\n' \"$uid\" > \"$tmp\"
/usr/sbin/visudo -cf \"$tmp\" >/dev/null
/usr/sbin/chown root:wheel \"$tmp\"
/bin/chmod 0440 \"$tmp\"
/bin/mv -f \"$tmp\" \"$dir/mumudesk-$uid\""
try
    do shell script installRule with administrator privileges with prompt "MumuDesk 请求一次性授权，让当前账户可以通过菜单栏开启或关闭合盖保持运行。"
    return "authorized"
on error messageText number errorCode
    if errorCode is -128 or errorCode is -60006 then return "cancelled"
    error messageText number errorCode
end try
