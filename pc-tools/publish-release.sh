#!/bin/bash
# Puts the image the build made (~/debian4goya.img.xz) on GitHub as a release of as999X/debian4goya-releases.
# Copyright (c) 2026 as999 (github.com/as999X)
#   bash publish-release.sh                 version from touchwiz-next's meson.build (e.g. 1.0-alpha6)
#   bash publish-release.sh 1.0-alpha6      that version
#   IMG=/path/to/file.img.xz bash publish-release.sh
# Needs gh logged in (gh auth login). GitHub takes at most 2 GiB per file: a bigger image is uploaded in parts
# (debian4goya-<v>.img.xz.part00, .part01 ...) with the command to put them together in the notes.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")"); REPO=as999X/debian4goya-releases
V=${1:-$(grep -m1 -oE "version *: *'[^']+'" "$HERE/../../touchwiz-next/meson.build" 2>/dev/null | sed -E "s/.*'(.*)'/\1/")}
[ -n "$V" ] || { echo "give the version: bash $0 1.0-alpha6"; exit 1; }
IMG=${IMG:-$HOME/debian4goya.img.xz}; [ -f "$IMG" ] || { echo "$IMG not found (build first, or IMG=/path)"; exit 1; }
command -v gh >/dev/null || { echo "gh is needed: sudo dnf install gh && gh auth login"; exit 1; }
xz -t "$IMG" || { echo "$IMG is damaged (xz -t failed)"; exit 1; }
N=debian4goya-$V.img.xz; W=$(mktemp -d "${TMPDIR:-/tmp}/d4g-release.XXXX"); trap 'rm -rf "$W"' EXIT
LIM=$((2000*1024*1024))
if [ "$(stat -c %s "$IMG")" -le $LIM ]; then
	ln -s "$(readlink -f "$IMG")" "$W/$N"; FILES=("$W/$N")
	HOW="xz -dc $N | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync"
else
	echo "the image is over 2 GB: splitting it into parts for GitHub…"
	split -b 1900M -d -a 2 "$IMG" "$W/$N.part"; FILES=("$W/$N".part*)
	HOW="cat $N.part* | xz -dc | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync"$'\n'"(or first: cat $N.part* > $N — then Etcher / Rufus take $N as it is)"
fi
SUM=$(sha256sum "$IMG" | cut -d' ' -f1)
NOTES="debian4goya $V: Debian 13 + goya-system + TouchWiz Next for the Samsung Galaxy Tab 3 Lite (SM-T110).

Write it on the micro SD card (replace /dev/sdX with the card):
\`\`\`
$HOW
\`\`\`
SHA-256 of $N: \`$SUM\`

First start: the setup screen (language, Wi-Fi, time zone, desktops), then the login screen (user goya).

Copyright (c) 2026 as999 (github.com/as999X), MIT License."
if gh release view "v$V" -R $REPO >/dev/null 2>&1; then
	echo "release v$V exists: uploading the files again (--clobber)"
	gh release upload "v$V" "${FILES[@]}" -R $REPO --clobber
	gh release edit "v$V" -R $REPO --notes "$NOTES"
else
	gh release create "v$V" "${FILES[@]}" -R $REPO --title "debian4goya $V" --notes "$NOTES" --prerelease
fi
echo "done: https://github.com/$REPO/releases/tag/v$V"
