#!/bin/bash
# Makes the public repository github.com/as999X/goya-system from the folder next to this tool and pushes it.
# Run once (needs gh logged in: gh auth login). Later changes: cd ../goya-system && git commit -am "..." && git push
set -euo pipefail
D=$(readlink -f "$(dirname "$0")/../../goya-system"); cd "$D"
[ -f system/tabwiz-fixes ] || { echo "goya-system not found at $D"; exit 1; }
[ -d .git ] || { git init -q -b main; git add -A; git commit -qm "goya-system: the SM-T110 system layer of debian4goya, split from touchwiz-next"; }
gh repo view as999X/goya-system >/dev/null 2>&1 || gh repo create as999X/goya-system --public \
	--description "The system layer of debian4goya: Debian 13 on the Galaxy Tab 3 Lite (SM-T110) - firmware, display, touch, memory, fixes" --source . --push
git remote get-url origin >/dev/null 2>&1 || git remote add origin https://github.com/as999X/goya-system.git
git push -u origin main
echo "done: https://github.com/as999X/goya-system  (touchwiz-next: commit the removal of system/ and push it too)"
