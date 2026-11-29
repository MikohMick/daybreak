#!/bin/zsh
# Builds Daybreak and installs it into /Applications (replacing the old copy), then relaunches it.
# Permissions (Automation, Accessibility, notifications) carry over: same signing certificate and bundle ID.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
pkill -x Daybreak 2>/dev/null || true
sleep 1
rm -rf /Applications/Daybreak.app
ditto build/Build/Products/Debug/Daybreak.app /Applications/Daybreak.app
xattr -cr /Applications/Daybreak.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Daybreak.app
open /Applications/Daybreak.app
echo "Installed /Applications/Daybreak.app"
