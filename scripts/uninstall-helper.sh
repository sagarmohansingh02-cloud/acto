#!/bin/zsh
# Runs as root, from the app. Stopping the helper gives the fans back to macOS.
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[[ $EUID -eq 0 ]] || { echo "needs root" >&2; exit 1 }
L=com.sagarmohansingh.fanhold.helper
launchctl bootout "system/$L" 2>/dev/null
rm -f "/Library/LaunchDaemons/$L.plist" "/Library/PrivilegedHelperTools/$L" "/Library/Application Support/Fan Hold/mode" "/Library/Logs/Fan Hold.log"
rmdir "/Library/Application Support/Fan Hold" 2>/dev/null
exit 0
