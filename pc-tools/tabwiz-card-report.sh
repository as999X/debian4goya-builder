#!/bin/bash
# TouchWiz Next (TabWizDE): collect what is needed to fix boot, Wi-Fi, restart, login, setup and desktop problems,
# from the card in the PC.
# Reads only (the card is mounted read-only). Result: ~/tabwiz-card-report.txt
#   sudo bash tabwiz-card-report.sh
set -u
[ "$(id -u)" = 0 ] || { echo "run it with sudo"; exit 1; }
UH=$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)
OUT=$UH/tabwiz-card-report.txt
ROOT=$(blkid -L goyaroot || true)
[ -n "$ROOT" ] || { echo "card not found (no partition labelled goyaroot); check: lsblk -f"; exit 1; }
M=/mnt/goya-ro; E=/mnt/goya-ro-efi; mkdir -p $M $E
for m in $(findmnt -rn -S "$ROOT" -o TARGET); do umount "$m"; done
mount -o ro "$ROOT" $M || { echo "cannot mount $ROOT"; exit 1; }
DISK=/dev/$(lsblk -nro PKNAME "$ROOT" | head -1)
for p in $(lsblk -nrpo NAME,FSTYPE "$DISK" | awk '$2=="vfat"{print $1}'); do
	for m in $(findmnt -rn -S "$p" -o TARGET); do umount "$m"; done
	mount -o ro "$p" $E 2>/dev/null && break
done
cleanup() { umount $E 2>/dev/null; umount $M 2>/dev/null; }; trap cleanup EXIT
J="journalctl -D $M/var/log/journal --no-pager -q"
H=$M/home/goya
sec() { echo; echo "===== $* ====="; }

{
echo "TabWizDE card report $(date -Is)   card: $DISK"
sec "system"
grep PRETTY $M/etc/os-release; ls $M/lib/modules; cat $M/usr/local/share/goya/version 2>/dev/null
sec "partitions"; lsblk -o NAME,SIZE,FSTYPE,LABEL "$DISK"
sec "grub.cfg (menu entries)"
for C in $(find $E $M/boot/grub -maxdepth 4 -name grub.cfg 2>/dev/null); do
	echo "--- $C"; grep -nE "^\s*(menuentry|linux|initrd|devicetree|set default|set timeout)" "$C" | head -40
done
ls -la $E $E/EFI/* 2>/dev/null | head -30
sec "boots on the card"; [ -d $M/var/log/journal ] || echo "(no saved journal on the card: /var/log/journal is missing)"; $J --list-boots 2>&1 | tail -6

for B in 0 -1; do
	sec "boot $B: kernel messages (camera, usb/otg, charger, drm, plymouth, errors)"
	$J -b $B -k -o short-monotonic 2>/dev/null | grep -iE "camera|v4l|ccic|isp|sr[0-9]{3}|s5k|ov[0-9]{4}|csi|usb|otg|ci_hdrc|vbus|extcon|rt8973|smb328|musb|drm|fb[0-9]|plymouth|error|fail|warn|bluetooth|accel|iio|bma|lsm|kxt|mma" | head -220
	sec "boot $B: plymouth / initramfs / boot animation / login"
	$J -b $B -o short-monotonic 2>/dev/null | grep -iE "plymouth|initramfs|systemd-ask|greetd|tabwiz|goya|bootanim|splash" | head -80
	sec "boot $B: Phosh session (phoc, phosh, keyboard, rotation, suspend, logout)"
	$J -b $B -o short-monotonic 2>/dev/null | grep -iE "phoc|phosh|squeekboard|osk|stevia|gnome-session|rotat|iio-sensor|logind|suspend|polkit|camera|pipewire|wireplumber|gst" | head -150
	sec "boot $B: failed units"
	$J -b $B -p err -o short-monotonic 2>/dev/null | tail -60
done

sec "initramfs contents (plymouth, drm, fb)"
for I in $M/boot/initrd.img-*; do
	echo "--- $I ($(stat -c %s "$I") bytes)"
	T=$(mktemp -d)
	( cd $T && { zstd -dc "$I" 2>/dev/null || gzip -dc "$I" 2>/dev/null || xz -dc "$I" 2>/dev/null || cat "$I"; } | cpio -idm --quiet 2>/dev/null )
	find $T | sed "s|$T||" | grep -iE "plymouth|drm|/fb|armada|pxa|vx5b3d|panel|themes" | head -40
	rm -rf $T
done
ls -la $M/etc/plymouth/ 2>/dev/null; cat $M/etc/plymouth/plymouthd.conf 2>/dev/null
ls $M/usr/share/plymouth/themes/ 2>/dev/null
grep -rh "FRAMEBUFFER\|MODULES" $M/etc/initramfs-tools/initramfs.conf $M/etc/initramfs-tools/conf.d/* 2>/dev/null
cat $M/etc/initramfs-tools/modules 2>/dev/null | grep -v '^#'

sec "boot animation files"
ls -la $M/usr/local/share/goya/bootanim* $M/usr/local/share/tabwiz/bootanim* 2>/dev/null | head
find $M/etc/systemd $M/usr/local/lib/systemd $M/etc/greetd -iname "*boot*anim*" -o -iname "*splash*" 2>/dev/null | head
cat $M/etc/greetd/config.toml 2>/dev/null

sec "Phosh settings (keyboard, lockdown, rotation) and its autostart"
for f in $H/.config/dconf/user; do [ -f "$f" ] && { echo "--- $f"; XDG_CONFIG_HOME=$H/.config dconf dump / 2>/dev/null | grep -iE "^\[|keyboard|osk|lock|rotat|orientation|disable|logout|suspend|icon-theme|gtk-theme" | head -80; }; done
ls $M/etc/dconf/db/ 2>/dev/null; cat $M/etc/dconf/db/*.d/* 2>/dev/null | head -60
ls $M/etc/xdg/autostart/ $H/.config/autostart/ 2>/dev/null
ls -la $M/etc/alternatives/ 2>/dev/null | grep -iE "osk|keyboard|squeek|stevia"
ls $M/usr/share/wayland-sessions/ $M/usr/share/xsessions/ 2>/dev/null
cat $M/etc/polkit-1/rules.d/*tabwiz* $M/etc/polkit-1/rules.d/*goya* 2>/dev/null | head -30
dpkg-query --admindir=$M/var/lib/dpkg -W -f '${Package} ${Version} ${Status}\n' 'phosh*' 'phoc' 'squeekboard' 'stevia' 'phosh-osk*' 'iio-sensor-proxy' 'plymouth*' 'libcamera*' 'gstreamer1.0-libcamera' 'pipewire-libcamera' 2>/dev/null

sec "camera / usb modules and udev"
find $M/lib/modules -name "*.ko*" | grep -iE "camera|v4l|ccic|isp|sr030|sr200|s5k|soc_camera|mmp|ci_hdrc|chipidea|usb-otg|phy-mmp|extcon" | sed "s|$M||" | head -40
ls $M/etc/udev/rules.d/ 2>/dev/null

for B in 0 -1 -2; do
	sec "boot $B: Wi-Fi (firmware, driver, NetworkManager, wpa_supplicant)"
	$J -b $B -o short-monotonic 2>/dev/null | grep -iE "goya-firmware|mwifiex|mlan|sd8777|mrvl|wlan|NetworkManager|wpa_supplicant|rfkill|nmcli" | head -120
	sec "boot $B: login sessions (greetd, logind, polkit, pam)"
	$J -b $B -o short-monotonic 2>/dev/null | grep -iE "greetd|systemd-logind|polkit|pam_|session-|user@|tabwiz-firstboot|goya-setup" | head -100
	sec "boot $B: the end of the boot (restart / power off)"
	$J -b $B -o short-monotonic 2>/dev/null | tail -n 60
done
sec "Wi-Fi firmware on the card"
ls -la $M/lib/firmware/mrvl/ 2>/dev/null; ls $M/lib/modules/*/kernel/drivers/net/wireless/marvell/mwifiex/ 2>/dev/null
ls $M/etc/NetworkManager/system-connections/ 2>/dev/null
dpkg-query --admindir=$M/var/lib/dpkg -W -f '${Package} ${Version}\n' network-manager wpasupplicant greetd polkitd libpam-systemd 2>/dev/null
cat $M/etc/pam.d/greetd $M/etc/pam.d/greetd-greeter 2>/dev/null
sec "first-boot setup"
ls -la $M/var/lib/tabwiz/ 2>/dev/null; ls $M/etc/greetd/ 2>/dev/null; cat $M/etc/sudoers.d/tabwiz-setup 2>/dev/null
sec "setup wizard pictures from the firmware (names only)"
ls $M/usr/local/share/goya/touchwiz/ics-secsetupwizard/ 2>/dev/null | head -200
ls $M/usr/local/share/goya/touchwiz/ics-setupwizard/ 2>/dev/null | head -100
sec "memory"
grep -E "MemTotal|SwapTotal" $M/proc/meminfo 2>/dev/null; cat $M/etc/default/earlyoom 2>/dev/null; grep -h "ram_\|zram" $H/.config/goya/desktop.conf 2>/dev/null

sec "J2ME"
ls -la $M/usr/local/share/tabwiz/j2me $M/usr/local/lib/libretro 2>/dev/null

sec "TabWizDE log (end)"
tail -n 80 $H/.cache/goya-desktop.log 2>/dev/null
tail -n 30 $H/.cache/goya-desktop.log.old 2>/dev/null
} > "$OUT" 2>&1
chown "${SUDO_USER:-root}": "$OUT" 2>/dev/null
echo "done: $OUT ($(wc -l < "$OUT") lines)"
