#!/bin/bash
# tabwiz-fix-card.sh (0.14.1) - on the PC, with both cards in readers:
#   sudo bash tabwiz-fix-card.sh /dev/OLD_CARD /dev/NEW_CARD     (e.g. /dev/sdc /dev/mmcblk0)
#   sudo bash tabwiz-fix-card.sh "" /dev/NEW_CARD                (only the boot fix)
# 1. touch: copies the working touch direction (61-goya-touch.rules, the calibration matrix) from the old card
# 2. boot: the boot animation no longer stays forever (plymouth is told to quit before the login screen)
set -e
[ "$(id -u)" = 0 ] || { echo "use sudo"; exit 1; }
OLD=$1; NEW=$2
part() { lsblk -nrpo NAME,LABEL "$1" | awk '$2=="goyaroot"{print $1}' | head -1; }
mnt() { d=$(mktemp -d); mount "$1" "$d"; echo "$d"; }
NP=$(part "$NEW"); [ -n "$NP" ] || { echo "no goyaroot partition on $NEW"; exit 1; }
N=$(mnt "$NP")
if [ -n "$OLD" ]; then
	OP=$(part "$OLD"); [ -n "$OP" ] || { echo "no goyaroot partition on $OLD"; umount "$N"; exit 1; }
	O=$(mnt "$OP")
	if [ -f "$O/etc/udev/rules.d/61-goya-touch.rules" ]; then
		cp "$O/etc/udev/rules.d/61-goya-touch.rules" "$N/etc/udev/rules.d/61-goya-touch.rules"
		echo "touch: $(grep -o 'MATRIX}="[^"]*"' "$N/etc/udev/rules.d/61-goya-touch.rules") copied"
		rm -f "$N/boot/efi/goya-calibrate-touch" 2>/dev/null
	else echo "touch: the old card has no 61-goya-touch.rules"; fi
	umount "$O"
fi
D=$N/etc/systemd/system/greetd.service.d; mkdir -p "$D"
cat > "$D/tabwiz.conf" <<'C'
[Unit]
After=goya-drm-setup.service goya-touch-calibrate.service plymouth-quit-wait.service systemd-user-sessions.service
Wants=goya-drm-setup.service
[Service]
EnvironmentFile=-/run/goya/env
ExecStartPre=-/bin/plymouth quit
C
echo "boot: plymouth quits before the login screen"
umount "$N"; sync; echo done
