#!/bin/zsh
# Runs as root, from the app. $1 = the user id allowed to change the mode.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[[ $EUID -eq 0 && ${1:-} == <-> ]] || { echo "needs root and a user id" >&2; exit 1 }
HERE="${0:A:h}"
L=com.sagarmohansingh.fanhold.helper
D="/Library/Application Support/Fan Hold"
launchctl bootout "system/$L" 2>/dev/null || true
mkdir -p /Library/PrivilegedHelperTools
install -m 755 -o root -g wheel "$HERE/$L" "/Library/PrivilegedHelperTools/$L"
install -m 644 -o root -g wheel "$HERE/$L.plist" "/Library/LaunchDaemons/$L.plist"
install -d -m 755 -o root -g wheel "$D"
[[ -f "$D/mode" ]] || echo auto > "$D/mode"
chown "$1":staff "$D/mode"; chmod 644 "$D/mode"
# bootout can take a moment to finish
for n in {1..10}; do launchctl bootstrap system "/Library/LaunchDaemons/$L.plist" 2>/dev/null && exit 0; sleep 0.5; done
echo "launchd did not start the helper" >&2; exit 1
