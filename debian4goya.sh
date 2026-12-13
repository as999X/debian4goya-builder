#!/bin/bash
# debian4goya.sh: Debian 13 (armhf) for the Samsung Galaxy Tab 3 Lite (SM-T110, goyawifi), from nothing:
#   Debian 13 + kernel 4.19 (sound, GPU) + the fixes of the older cards + the TouchWiz Next desktop + the login screen.
# (debian4goya is the project; TouchWiz Next is only the name of the desktop environment, a separate repository.)
# Run on Fedora with the folder that holds YOUR P3110 firmware (MOT-P3110XWBLH3-....zip or its .tar.md5) and
# LegacySamsungBootanimation-for-stock-android.zip (or give the firmware file instead of the folder):
#   sudo dnf install -y debootstrap qemu-user-static dosfstools e2fsprogs parted rsync python3-pillow unzip zerofree xz git
#   sudo bash debian4goya.sh --card /dev/sdX  ~/Downloads/goya-android     the WHOLE card is erased
#   sudo bash debian4goya.sh --image debian4goya.img ~/Downloads/goya-android   an image to write later:
#        sudo dd if=debian4goya.img of=/dev/sdX bs=4M status=progress conv=fsync
#   sudo bash debian4goya.sh --card /dev/sdX --image debian4goya.img ~/Downloads/goya-android   both: built once into the
#        image file, then written to the card (and the card's system grows to fill it)
# A build that stops (network, a full disk, a Ctrl-C) is not lost: run the SAME command again and it asks
#   "Continue from where it stopped? [Y/n]". The finished steps are not repeated, and the image does not grow.
# Everything temporary lives in work/ next to this script and is removed when the build ends well (work/cache stays:
#   the Debian base and downloads, so the next build is quick). sudo bash debian4goya.sh --clean   removes work/ completely.
# --card first offers to save the home folder of the card in the reader (backups/ next to this script) and puts it back
# on the new system. Options (environment): TABWIZ_PASS=password (else asked), IMG_SIZE=7G (the working size only: an image is
# shrunk at the end to the real size + 300 MB), TABWIZ_DESKTOPS="phosh lomiri" (other desktops in the login screen; "" = TouchWiz Next only),
# TOUCHWIZ_NEXT_SRC=/path (use this copy of the TouchWiz Next sources instead of downloading them), DEBIAN4GOYA_RESUME=1|0 (answer
# the "continue?" question), TABWIZ_COMPRESS=xz|zstd|none.
# sudo bash debian4goya.sh --fix-efi /dev/sdX   rewrites only the boot partition (GOYAEFI) of a card.
# TABWIZ_REBUILD=1 builds the saved Debian base again. MIRROR=http://ftp.de.debian.org/debian picks another Debian mirror.
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/debian4goya-common.sh"
KREL=4.19.325-goyawifi+; K=$HERE/kernel
SUITE=trixie; MIRROR=${MIRROR:-http://deb.debian.org/debian}
die() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run it with sudo"

CARD=""; IMG=""; APKS=""; FIX=""
while [ $# -gt 0 ]; do
	case "$1" in
	--card) CARD=$2; shift 2 ;;
	--image) IMG=$2; shift 2 ;;
	--fix-efi) FIX=$2; shift 2 ;;
	--clean) d4g_clean_all; exit $? ;;
	-h|--help) sed -n '2,28p' "$0"; exit 0 ;;
	*) APKS=$1; shift ;;
	esac
done
[ -n "$CARD$IMG$FIX" ] || die "say where: --card /dev/sdX  or  --image file.img   (see: $0 --help)"
# the TouchWiz Next sources: a separate repository (downloaded into work/cache unless you have them already)
S=$(find_touchwiz) || die "the TouchWiz Next sources are missing"; export D4G_TW_SRC=$S
G=$(find_goya_system) || die "the goya-system sources are missing"; export D4G_GS_SRC=$G
SYS=$G/system
echo "    TouchWiz Next sources: $S"
# ------------------------------------------------------------------ the boot partition (GOYAEFI)
# kernel + device tree + GRUB + grub.cfg; written right after Debian's first stage, so a later failure never leaves
# GOYAEFI empty, and checked again at the end. Also: sudo bash debian4goya.sh --fix-efi /dev/sdX
write_esp() {   # $MNT = the root with /boot/efi mounted, $PUUID = the root partition
	mkdir -p "$MNT/boot/efi/goya419"
	cp "$K/zImage-419" "$K/pxa986-samsung-goyawifi-efi.dtb" "$MNT/boot/efi/goya419/"
	mkdir -p "$MNT/boot/efi/EFI/BOOT" "$MNT/boot/efi/grub"
	cp -r "$MNT/usr/lib/grub/arm-efi" "$MNT/boot/efi/grub/"
	printf 'search --no-floppy --label GOYAEFI --set=root\nset prefix=($root)/grub\n' > "$MNT/tmp/early.cfg"
	IN grub-mkimage -O arm-efi -o /boot/efi/EFI/BOOT/BOOTARM.EFI -c /tmp/early.cfg -p /grub \
		part_msdos fat search search_label normal configfile chain echo ls reboot halt gfxterm gfxmenu png all_video font sleep test
	BA="$MNT/boot/efi/EFI/BOOT/BOOTARM.EFI"; [ -f "$BA" ] || die "GRUB was not made"
	# the goyawifi firmware's SimpleTextInputEx is unusable: hide its GUID so GRUB uses SimpleTextInput (keys work)
	python3 -c "import sys; p=sys.argv[1]; d=open(p,'rb').read(); g=bytes.fromhex('34759edd627798468c14f58517a625aa'); open(p,'wb').write(d.replace(g, g[:-1]+bytes([0xab])))" "$BA"
	ARGS="root=PARTUUID=$PUUID rootwait rw efi=noruntime console=tty0 fbcon=map:1"
	# 0.14: the normal start shows only the boot screen (plymouth); every message is in the separate debug entry
	QUIET="quiet splash loglevel=0 vt.global_cursor_default=0 systemd.show_status=false rd.udev.log_level=0 udev.log_priority=0 plymouth.ignore-serial-consoles"
	DTB='dtb=\goya419\pxa986-samsung-goyawifi-efi.dtb'
	ent() { printf "menuentry '%s' --id %s {\n\tinsmod part_msdos\n\tinsmod fat\n\tinsmod chain\n\tsearch --no-floppy --label GOYAEFI --set=root\n\tchainloader /goya419/zImage-419 '%s' %s %s\n}\n" "$2" "$1" "$DTB" "$ARGS" "$3"; }
	{
		echo 'set default="goya"'; echo 'set timeout=3'
		[ -f "$S/data/grub/tabwiz-grub-theme.cfg" ] && cat "$S/data/grub/tabwiz-grub-theme.cfg"
		ent goya 'Debian 13' "$QUIET"
		ent goya-gpu 'Debian 13 - graphics chip (GPU)' "tabwiz.render=gpu $QUIET"
		ent goya-cpu 'Debian 13 - processor only (CPU, no GPU)' "tabwiz.render=cpu $QUIET"
		ent goya-up 'Debian 13 - one CPU core' "maxcpus=1 $QUIET"
		ent goya-debug 'Debian 13 - debug mode (boot messages and logs)' 'goyafb keep_bootcon ignore_loglevel loglevel=7 plymouth.enable=0 systemd.show_status=true panic=0 tabwiz.debug=1'
	} > "$MNT/boot/efi/grub/grub.cfg"
	sync
}
check_esp() {
	local f; for f in EFI/BOOT/BOOTARM.EFI grub/grub.cfg grub/arm-efi/normal.mod goya419/zImage-419 goya419/pxa986-samsung-goyawifi-efi.dtb; do
		[ -s "$MNT/boot/efi/$f" ] || die "GOYAEFI is missing $f"; done
	grep -q "PARTUUID=$PUUID" "$MNT/boot/efi/grub/grub.cfg" || die "grub.cfg does not point at this card's root partition"
}

U=${SUDO_USER:-${USER:-root}}; UH=$(getent passwd "$U" | cut -d: -f6)
# --fix-efi /dev/sdX: rewrite GOYAEFI of an existing debian4goya card (empty boot partition, or a boot partition
# copied from another card: its grub.cfg points at the other card's root partition -> black screen after Linux)
if [ -n "$FIX" ]; then
	[ -b "$FIX" ] || die "$FIX is not a disk"
	P1=$(lsblk -nrpo NAME,LABEL "$FIX" | awk '$2=="GOYAEFI"{print $1}'); P2=$(lsblk -nrpo NAME,LABEL "$FIX" | awk '$2=="goyaroot"{print $1}')
	[ -b "$P1" ] && [ -b "$P2" ] || die "no GOYAEFI + goyaroot partitions on $FIX (lsblk -f $FIX)"
	[ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || systemctl restart systemd-binfmt || true
	for p in "$P1" "$P2"; do for m in $(findmnt -rn -S "$p" -o TARGET); do umount "$m"; done; done
	MNT=$MNTD/fix; mkdir -p "$MNT"; mount "$P2" "$MNT"; mkdir -p "$MNT/boot/efi"; mount "$P1" "$MNT/boot/efi"
	trap 'set +e; for d in dev/pts dev proc sys boot/efi; do umount "$MNT/$d" 2>/dev/null; done; umount "$MNT"; rmdir "$MNT"' EXIT
	[ -x "$MNT/usr/bin/apt-get" ] || die "goyaroot on $FIX has no Debian system (the build stopped early): build the card again"
	for d in dev dev/pts proc sys; do mount --bind "/$d" "$MNT/$d"; done
	IN() { chroot "$MNT" /usr/bin/env TMPDIR=/tmp LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive "$@"; }
	if [ ! -d "$MNT/usr/lib/grub/arm-efi" ]; then cp -L /etc/resolv.conf "$MNT/etc/resolv.conf"; IN apt-get update -qq; IN apt-get install -y --no-install-recommends grub-efi-arm-bin grub-common; fi
	PUUID=$(blkid -s PARTUUID -o value "$P2")
	echo "=== rewriting GOYAEFI on $FIX (root PARTUUID=$PUUID)"
	write_esp; check_esp
	[ -f "$MNT/boot/efi/tabwiz/charger.bin" ] || echo "    (no charging screen pictures on the card: run debian4goya-install.sh again to add them and the start menu look)"
	echo "Done: GOYAEFI holds GRUB, grub.cfg, the kernel and the device tree."; exit 0
fi
[ -n "$APKS" ] || APKS=$UH/Downloads/goya-android
[ -e "$APKS" ] || die "firmware folder $APKS not found (it holds p3110sel.* and the boot animation zip)"
if [ -f "$APKS" ]; then :   # the firmware file itself
else F=""; for f in "$APKS"/p3110sel.zip "$APKS"/*[Pp]3110*.zip "$APKS"/*.tar.md5 "$APKS"/*[Pp]3110*.tar; do [ -f "$f" ] && F=$f; done
	[ -n "$F" ] || [ -d "$APKS/p3110" ] || die "no P3110 firmware in $APKS (MOT-P3110XWBLH3-....zip or its .tar.md5)"; fi
# the PC's tools, installed when missing (Fedora)
if command -v dnf >/dev/null; then
	NEED=""; for p in debootstrap qemu-user-static dosfstools e2fsprogs parted rsync python3-pillow unzip zstd zerofree xz git ant java-25-openjdk-devel; do rpm -q $p >/dev/null 2>&1 || NEED="$NEED $p"; done
	[ -n "$NEED" ] && { echo "=== the PC: installing$NEED"; dnf install -y --skip-unavailable $NEED || true; }
fi
for c in debootstrap mkfs.vfat mkfs.ext4 parted losetup rsync unzip python3 zstd; do command -v $c >/dev/null || die "missing $c (see the dnf line at the top)"; done
[ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || systemctl restart systemd-binfmt || true
[ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || die "qemu-arm not registered: sudo dnf install qemu-user-static"
for f in zImage-419 pxa986-samsung-goyawifi-efi.dtb "modules-$KREL.tar.xz"; do [ -f "$K/$f" ] || die "missing kernel/$f"; done

# ------------------------------------------------------------------ continue a build that stopped?
TARGET="${CARD:+card:$CARD }${IMG:+image:$(readlink -f "$IMG")}"
RESUME=0; BACKUP=""
if [ -f "$STATE/run.env" ] && [ "$(sed -n 's/^TARGET=//p' "$STATE/run.env")" = "$TARGET" ] && step_done parts; then
	echo; echo "A build for $TARGET stopped before it was finished (the last step done: $(step_last))."
	if [ -n "${DEBIAN4GOYA_RESUME:-}" ]; then a=$([ "$DEBIAN4GOYA_RESUME" = 1 ] && echo y || echo n)
	elif [ -t 0 ]; then read -r -p "Continue from where it stopped? (the image does not grow) [Y/n]  n = start again from nothing: " a || a=y
	else a=y; echo "    (no keyboard: continuing; DEBIAN4GOYA_RESUME=0 starts again)"; fi
	case "${a:-y}" in
	n|N) step_reset ;;
	*) if [ -n "$IMG" ] && [ ! -f "$IMG" ]; then echo "    the image file $IMG is gone: starting again"; step_reset
	   else RESUME=1; BACKUP=$(sed -n 's/^BACKUP=//p' "$STATE/run.env"); echo "    continuing" ; fi ;;
	esac
else step_reset
fi
# ------------------------------------------------------------------ where
if [ -n "$CARD" ]; then
	[ -b "$CARD" ] || die "$CARD is not a disk"
	case "$CARD" in *[0-9]) [ -e "/sys/block/$(basename "$CARD")" ] || die "give the whole card (/dev/sdX or /dev/mmcblkN), not a partition";; esac
	SYSD=$(lsblk -nrpo NAME,MOUNTPOINT | awk '$2=="/"||$2=="/boot"||$2=="/home"{print $1}')
	for p in $SYSD; do [ "$(lsblk -nrpo PKNAME "$p" 2>/dev/null)" = "$CARD" ] && die "$CARD holds this PC's own system"; done
	echo; lsblk -o NAME,SIZE,LABEL,MODEL "$CARD"; echo
	SIZEB=$(blockdev --getsize64 "$CARD"); [ "$SIZEB" -gt $((6 * 1024 * 1024 * 1024)) ] || die "the card is smaller than 6 GB"
	# the home folder of the card in the reader (games, pictures, settings)
	OLD=$(lsblk -nrpo NAME,LABEL "$CARD" | awk '$2=="goyaroot"{print $1}')
	if [ "$RESUME" = 0 ] && [ -n "$OLD" ]; then
		if [ -n "${TABWIZ_BACKUP:-}" ]; then a=$([ "$TABWIZ_BACKUP" = 1 ] && echo y || echo n); else read -r -p "Save the home folder of this card and put it on the new system? [Y/n] " a; fi
		if [ "${a:-y}" != n ] && [ "${a:-y}" != N ]; then
			mkdir -p "$HERE/backups"; BK=$HERE/backups/home-backup-$(date +%Y%m%d-%H%M).tar
			umount "$MNTD/old" 2>/dev/null; mkdir -p "$MNTD/old"
			if ! mount -o ro "$OLD" "$MNTD/old" 2>/dev/null; then
				echo "    the old system on the card cannot be read: nothing to save, going on"
			elif [ -z "$(ls -A "$MNTD/old/home" 2>/dev/null)" ]; then
				echo "    the card has no home folder (an unfinished install?): nothing to save, going on"; umount "$MNTD/old"
			else
				echo "    saving /home to $BK (caches are left out)…"
				tar -C "$MNTD/old/home" --exclude='*/.cache' --exclude='*/.local/share/Trash' -cf "$BK" . || { umount "$MNTD/old"; die "the backup failed: nothing was erased"; }
				umount "$MNTD/old"; BACKUP=$BK; chown "$U": "$BACKUP" "$HERE/backups"; echo "    saved ($(du -h "$BACKUP" | cut -f1))"
			fi
		fi
	fi
	if [ "$RESUME" = 0 ] && [ "${TABWIZ_YES:-}" != 1 ]; then read -r -p "ERASE everything on $CARD and install Debian (debian4goya)? Type YES: " a; [ "$a" = YES ] || die "stopped, nothing changed"; fi
fi
CARD2=""
if [ -n "$CARD" ] && [ -n "$IMG" ]; then CARD2=$CARD; CARD=""; fi   # both: the image is built, the card gets it at the end
PASS=${TABWIZ_PASS:-}
[ -z "$PASS" ] && [ -n "${TABWIZ_PASS_FILE:-}" ] && [ -r "$TABWIZ_PASS_FILE" ] && { PASS=$(cat "$TABWIZ_PASS_FILE"); rm -f "$TABWIZ_PASS_FILE"; }
if [ -z "$PASS" ] && ! step_done services; then   # (the password is only used when the user is made)
	while :; do
		read -r -s -p "Password for the user goya on the tablet: " PASS; echo
		read -r -s -p "Again: " P2; echo
		[ -n "$PASS" ] && [ "$PASS" = "$P2" ] && break; echo "    they differ or are empty, again"
	done
fi

[ "$RESUME" = 1 ] || printf 'TARGET=%s\nBACKUP=%s\n' "$TARGET" "$BACKUP" > "$STATE/run.env"

# ------------------------------------------------------------------ partitions: GOYAEFI (FAT, 256 MB) + goyaroot (ext4)
MNT=$MNTD/root; mkdir -p "$MNT"; LOOP=""
cleanup() {
	local rc=$?; set +e; sync; umount -R "$MNT" 2>/dev/null; [ -n "$LOOP" ] && losetup -d "$LOOP" 2>/dev/null; rmdir "$MNT" 2>/dev/null
	if [ "$rc" -ne 0 ] && step_done parts; then
		echo; echo "The build stopped (last step done: $(step_last))."
		echo "Nothing is lost: run the same command again and answer Y to \"Continue from where it stopped?\"."
	elif [ "${D4G_OK:-0}" = 1 ]; then d4g_clean_temp; fi
}
trap cleanup EXIT
echo "=== 1/5 partitions"
if [ "$RESUME" = 1 ]; then   # the partitions of the stopped build are used as they are (nothing is erased or made again)
	if [ -n "$IMG" ]; then LOOP=$(losetup -fP --show "$IMG"); DEV=$LOOP; else DEV=$CARD; fi
	for p in $(lsblk -nrpo NAME "$DEV" | tail -n +2); do for m in $(findmnt -rn -S "$p" -o TARGET); do umount "$m"; done; done
	echo "    done before"
else
	if [ -n "$CARD" ]; then
		for p in $(lsblk -nrpo NAME "$CARD" | tail -n +2); do for m in $(findmnt -rn -S "$p" -o TARGET); do umount "$m"; done; done
		wipefs -aq "$CARD"; DEV=$CARD
	else
		rm -f "$IMG"; truncate -s "${IMG_SIZE:-7G}" "$IMG"; DEV=""
	fi
	parted -s "${DEV:-$IMG}" mklabel msdos mkpart primary fat32 1MiB 257MiB set 1 boot on mkpart primary ext4 257MiB 100%
	if [ -n "$IMG" ]; then LOOP=$(losetup -fP --show "$IMG"); DEV=$LOOP; fi
fi
partprobe "$DEV" 2>/dev/null || true; udevadm settle 2>/dev/null || true; sleep 1
P1=$(lsblk -nrpo NAME "$DEV" | sed -n 2p); P2=$(lsblk -nrpo NAME "$DEV" | sed -n 3p)
[ -b "$P1" ] && [ -b "$P2" ] || die "the partitions did not appear"
if ! step_done parts; then
	mkfs.vfat -F 32 -n GOYAEFI "$P1" >/dev/null
	mkfs.ext4 -q -F -L goyaroot "$P2"
	step_mark parts
fi
mount "$P2" "$MNT"; mkdir -p "$MNT/boot/efi"; mount "$P1" "$MNT/boot/efi"
PUUID=$(blkid -s PARTUUID -o value "$P2")

# ------------------------------------------------------------------ Debian 13
# alpha4: the finished Debian base (steps 2-3: Debian, packages, desktops) is kept on the PC and reused by the next
# build (minutes instead of an hour under ARM emulation); it is then brought up to date with apt. A new base is made
# when the package list or the desktops (or how one is installed) change, or with TABWIZ_REBUILD=1 (alpha6b:
# a change to the fixes no longer makes a new base: they live in tabwiz-fixes and run on every build). Cache: work/cache (inside this tool's folder)
BC=$CACHE; mkdir -p "$BC"
BKEY=$( { sed -n '/^IN apt-get install -y --no-install-recommends systemd-sysv/,/zstd$/p' "$0"; echo "$SUITE ${TABWIZ_DESKTOPS-phosh}"; sed -n '/^one() {/,/^}/p' "$SYS/tabwiz-desktops"; } | sha256sum | cut -c1-16)
BASE=$BC/debian-base-$BKEY.tar.zst
mount_binds() { for d in dev dev/pts proc sys; do mount --bind "/$d" "$MNT/$d"; done; cp -L /etc/resolv.conf "$MNT/etc/resolv.conf"; }
IN() { chroot "$MNT" /usr/bin/env TMPDIR=/tmp LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive "$@"; }
if step_done pkgs; then
	echo "=== 2-3/5 Debian 13 and the packages: done before"; mount_binds
elif [ -s "$BASE" ] && [ "${TABWIZ_REBUILD:-0}" != 1 ]; then
	echo "=== 2/5 Debian 13 armhf: the base built before ($(du -h "$BASE" | cut -f1); TABWIZ_REBUILD=1 builds it again)"
	tar --zstd -xpf "$BASE" -C "$MNT" --numeric-owner --xattrs --acls || die "the saved base is damaged: delete $BASE and build again"
	mount_binds
	# every card its own identity: new machine id and SSH host keys
	: > "$MNT/etc/machine-id"; rm -f "$MNT/var/lib/dbus/machine-id" "$MNT"/etc/ssh/ssh_host_*; IN ssh-keygen -A >/dev/null 2>&1 || true
	echo "    the boot partition (kernel, GRUB)"; write_esp
	echo "=== 3/5 packages: updates since the saved base"
	IN apt-get update -qq; IN apt-get -y -o Dpkg::Options::=--force-confold dist-upgrade
	step_mark debootstrap; step_mark pkgs
else
echo "=== 2/5 Debian 13 armhf (long: everything runs under ARM emulation)"
if step_done debootstrap; then mount_binds; echo "    done before"; else
KR=/usr/share/keyrings/debian-archive-keyring.gpg
if [ -f "$KR" ]; then GPG=(--keyring="$KR"); else GPG=(--no-check-gpg); echo "    (no Debian keyring on this PC: first stage unchecked; apt checks everything afterwards)"; fi
# a download that fails now and then (the mirror) is retried; what was downloaded is kept in the cache
DC=$CACHE/debootstrap; mkdir -p "$DC"
for try in 1 2 3; do
	debootstrap --arch=armhf --foreign --variant=minbase --cache-dir="$DC" "${GPG[@]}" --include=ca-certificates,debian-archive-keyring,grub-efi-arm-bin,grub-common "$SUITE" "$MNT" "$MIRROR" && break
	[ "$try" = 3 ] && die "Debian could not be downloaded 3 times (network or mirror). Try: MIRROR=http://ftp.de.debian.org/debian"
	echo "    download failed, trying again ($try/3)…"; sleep 5
done
TMPDIR=/tmp chroot "$MNT" /debootstrap/debootstrap --second-stage
mount_binds
echo "    the boot partition (kernel, GRUB)"; write_esp
cat > "$MNT/etc/apt/sources.list" <<SL
deb $MIRROR $SUITE main contrib non-free non-free-firmware
deb $MIRROR $SUITE-updates main contrib non-free non-free-firmware
deb $MIRROR $SUITE-backports main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security $SUITE-security main contrib non-free non-free-firmware
SL
echo goya > "$MNT/etc/hostname"; printf '127.0.0.1 localhost\n127.0.1.1 goya\n' > "$MNT/etc/hosts"
printf 'LABEL=goyaroot / ext4 defaults,noatime,commit=60 0 1\nLABEL=GOYAEFI /boot/efi vfat defaults,umask=0077 0 2\n' > "$MNT/etc/fstab"
echo 'LANG=C.UTF-8' > "$MNT/etc/default/locale"
step_mark debootstrap
fi   # (debootstrap)
IN dpkg --configure -a || true   # a stopped build left half-installed packages
IN apt-get update
echo "=== 3/5 packages (base, GPU, sound, Wi-Fi, Bluetooth, login screen)"
IN apt-get install -y --no-install-recommends systemd-sysv udev dbus dbus-user-session kmod sudo iproute2 iputils-ping \
	network-manager wpasupplicant rfkill bluez less nano evtest libinput-tools i2c-tools locales grub-efi-arm-bin dosfstools \
	libgl1-mesa-dri libegl-mesa0 libgles2 libgbm1 mesa-utils pipewire-audio wireplumber alsa-utils \
	polkitd pkexec gnome-keyring libpam-gnome-keyring openssh-server earlyoom xwayland greetd xfce4-terminal fonts-noto-core \
	fonts-dejavu-core xdg-utils file psmisc procps zstd
# other desktops next to TabWizDE, each with the tablet's fixes (system/tabwiz-desktops; also used by the first-boot setup)
install -m 755 "$SYS/tabwiz-desktops" "$MNT/usr/local/sbin/tabwiz-desktops"
[ -n "${TABWIZ_DESKTOPS-phosh}" ] && IN env NO_UPDATE=1 /usr/local/sbin/tabwiz-desktops install ${TABWIZ_DESKTOPS-phosh} || echo "    (some desktops were not installed)"

	echo "    saving the base for the next build ($BASE)…"
	: > "$MNT/etc/machine-id"
	rm -f "$BC"/debian-base-*.tar.zst
	tar --zstd -cpf "$BASE.part" -C "$MNT" --one-file-system --numeric-owner --xattrs --acls \
		--exclude=./var/cache/apt/archives/*.deb --exclude=./tmp/* --exclude=./etc/resolv.conf . && mv -f "$BASE.part" "$BASE" \
		|| { rm -f "$BASE.part"; echo "    (could not save the base: the next build starts from nothing)"; }
	step_mark pkgs
fi

echo "=== 4/5 kernel 4.19, the tablet's services (GPU, Wi-Fi firmware, touch, memory)"
if step_done services; then echo "    done before"; else
tar -xJf "$K/modules-$KREL.tar.xz" -C "$MNT" --keep-directory-symlink
mkdir -p "$MNT/lib/modules/$KREL/extra"; install -m 644 "$K/v4l2loopback-$KREL.ko" "$MNT/lib/modules/$KREL/extra/v4l2loopback.ko"
IN depmod -a "$KREL"
install -m 755 "$SYS/goya-drm-setup" "$SYS/goya-firmware" "$SYS/goya-report" "$SYS/goya-touch-calibrate" "$SYS/goya-zram" "$SYS/goya-perf" "$SYS/goya-camera-share" "$MNT/usr/local/sbin/"
install -m 755 "$SYS/goya-session" "$MNT/usr/local/bin/goya-session"
install -m 644 "$SYS"/*.service "$MNT/etc/systemd/system/"
mkdir -p "$MNT/etc/udev/rules.d" "$MNT/etc/environment.d" "$MNT/etc/sysctl.d"
install -m 644 "$SYS"/6[1-3]-goya-*.rules "$MNT/etc/udev/rules.d/"
install -m 644 "$SYS/goya-mesa.sh" "$MNT/etc/profile.d/goya-mesa.sh"
install -m 644 "$SYS/90-goya-perf.conf" "$MNT/etc/sysctl.d/90-goya-perf.conf"
printf 'WLR_DRM_DEVICES=/dev/dri/goya-kms\n' > "$MNT/etc/environment.d/90-goya-gpu.conf"
# an image: the root partition grows to the whole card at the first start
if [ -n "$IMG" ]; then
	install -m 755 "$SYS/tabwiz-expand" "$MNT/usr/local/sbin/tabwiz-expand"; install -m 644 "$SYS/tabwiz-expand.service" "$MNT/etc/systemd/system/"
	mkdir -p "$MNT/etc/systemd/system/sysinit.target.wants"; ln -sf ../tabwiz-expand.service "$MNT/etc/systemd/system/sysinit.target.wants/tabwiz-expand.service"
fi
for s in goya-drm-setup goya-firmware goya-report goya-touch-calibrate goya-zram goya-perf goya-camera-share earlyoom ssh; do IN systemctl enable "$s" >/dev/null 2>&1 || echo "    (could not enable $s)"; done
echo 'EARLYOOM_ARGS="-m 4 -s 10 --prefer (chromium|firefox|WebKitWebProces|goya-browser) --avoid ^(goya-desktop|greetd|systemd|pipewire|wireplumber)$"' > "$MNT/etc/default/earlyoom"
for s in ModemManager cups cups-browsed packagekit smartmontools; do IN systemctl mask $s >/dev/null 2>&1 || true; done
# journal: kept on the card but small
mkdir -p "$MNT/etc/systemd/journald.conf.d" "$MNT/var/log/journal"
printf '[Journal]\nSystemMaxUse=40M\nRuntimeMaxUse=16M\n' > "$MNT/etc/systemd/journald.conf.d/tabwiz.conf"
# the user
IN id goya >/dev/null 2>&1 || IN useradd -m -s /bin/bash -c Goya -G sudo,video,input,render,audio,netdev,bluetooth,plugdev goya 2>/dev/null || IN useradd -m -s /bin/bash -c Goya -G sudo,video,input,audio goya
printf 'goya:%s\n' "$PASS" | IN chpasswd
# 0.14.1: no calibration at the first start: the built-in matrix (61-goya-touch.rules) fits every T110
# (sudo goya-touch-calibrate on the tablet if a screen is ever different)
: touch "$MNT/boot/efi/goya-calibrate-touch"   # first boot: the touch calibration screen before the login screen

step_mark services
fi   # (services)

# the start menu theme (themes/tabwiz) is made by debian4goya-install.sh from the user's boot animation

echo "=== 5/5 the TouchWiz Next desktop"
if step_done desktop; then echo "    done before"; else
rm -f "$MNT/etc/resolv.conf"; cp -L /etc/resolv.conf "$MNT/etc/resolv.conf"
for d in proc sys dev/pts dev; do umount "$MNT/$d" 2>/dev/null || true; done
umount "$MNT/boot/efi"; umount "$MNT"
TABWIZ_ROOT=$P2 TABWIZ_ESP=$P1 D4G_TW_SRC=$S D4G_GS_SRC=$G bash "$HERE/debian4goya-install.sh" "$APKS"
step_mark desktop
fi
# the saved home folder back
if [ -n "$BACKUP" ] && ! step_done home; then
	mount "$P2" "$MNT"
	echo "    putting the saved home folder back…"
	tar -C "$MNT/home" -xpf "$BACKUP" && TMPDIR=/tmp chroot "$MNT" sh -c 'for h in /home/*; do u=$(basename "$h"); id "$u" >/dev/null 2>&1 && chown -R "$u:$u" "$h"; done'
	# settings of the old desktop that 0.12 replaces
	rm -f "$MNT"/home/*/.config/goya/home-*.conf
	umount "$MNT"
	step_mark home
fi
sync
mount "$P2" "$MNT"; mount "$P1" "$MNT/boot/efi"; check_esp; umount "$MNT/boot/efi" "$MNT"
echo "    GOYAEFI checked: GRUB, grub.cfg, kernel and device tree are there"
# an image has the size of the system: the file system shrinks to what it holds + 300 MB, the file follows
if [ -n "$IMG" ]; then
	echo "=== the image: shrinking to the real size"
	e2fsck -fy "$P2" >/dev/null 2>&1 || true
	# alpha5: blocks freed during the build (apt caches, the firmware taken out) are zeroed, so they compress to nothing
	if command -v zerofree >/dev/null; then zerofree "$P2" || true; else echo "    (zerofree is missing: the compressed image is bigger; sudo dnf install zerofree)"; fi
	resize2fs -M "$P2" >/dev/null 2>&1 || true
	BS=$(dumpe2fs -h "$P2" 2>/dev/null | awk -F: '/Block size/{gsub(/ /,"",$2);print $2}')
	BLK=$(dumpe2fs -h "$P2" 2>/dev/null | awk -F: '/Block count/{gsub(/ /,"",$2);print $2}')
	if [ -n "$BS" ] && [ -n "$BLK" ]; then
		NB=$(( BLK + 300 * 1024 * 1024 / BS )); resize2fs "$P2" "$NB" >/dev/null 2>&1 || NB=$BLK
		END=$(( 257 * 1024 * 1024 + NB * BS + 8 * 1024 * 1024 ))
		sync; losetup -d "$LOOP"; LOOP=""
		parted -s "$IMG" rm 2 mkpart primary ext4 257MiB "$((END / 1048576 + 1))MiB" && truncate -s $(( (END / 1048576 + 2) * 1048576 )) "$IMG" \
			|| echo "    (could not shrink the image: it keeps its working size)"
		echo "    image: $(du -h --apparent-size "$IMG" | cut -f1) (system + 300 MB; it grows to the whole card at the first start)"
	fi
fi
if [ -n "$CARD2" ]; then
	echo "=== writing the image to $CARD2"
	# alpha6: Fedora mounts the card by itself (Files, a terminal open in it): ask udisks, then a lazy unmount
	# (the programs still holding it are left alone); the card is never written while something is still mounted
	sync
	for p in $(lsblk -nrpo NAME "$CARD2" | tail -n +2); do for m in $(findmnt -rn -S "$p" -o TARGET); do
		umount "$m" 2>/dev/null || udisksctl unmount -b "$p" >/dev/null 2>&1 || {
			echo "    $m is busy (a window open on the card?): detached, the card is written anyway"; umount -l "$m"; }
	done; done
	sleep 1
	BUSY=""; for p in $(lsblk -nrpo NAME "$CARD2" | tail -n +2); do findmnt -rn -S "$p" >/dev/null && BUSY=1; done
	if [ -n "$BUSY" ]; then
		die "$CARD2 is still mounted: close the file manager on the card (or take it out and put it back) and run the same command again"
	fi
	wipefs -aq "$CARD2"
	dd if="$IMG" of="$CARD2" bs=4M conv=fsync status=progress
	partprobe "$CARD2" 2>/dev/null || true; udevadm settle 2>/dev/null || true; sleep 2
	# the system fills the whole card now (on a card that is not bigger than the image nothing changes)
	CP2=$(lsblk -nrpo NAME "$CARD2" | sed -n 3p)
	if [ -b "$CP2" ]; then
		parted -s "$CARD2" resizepart 2 100% 2>/dev/null && { partprobe "$CARD2" 2>/dev/null || true; sleep 1; e2fsck -fy "$CP2" >/dev/null 2>&1 || true; resize2fs "$CP2" >/dev/null 2>&1 && echo "    the system fills the card"; } \
			|| echo "    (the system will fill the card at the first start)"
	else echo "    (the system will fill the card at the first start)"; fi
	sync
fi
echo
# alpha5: the image is compressed hard (xz -9e, every core) for publishing; Etcher, Rufus and
# "xz -dc debian4goya.img.xz | sudo dd of=/dev/sdX bs=4M" write it as it is. TABWIZ_COMPRESS=zstd | none,
# TABWIZ_KEEP_IMG=1 keeps the uncompressed file too.
if [ -n "$IMG" ] && [ -f "$IMG" ] && [ "${TABWIZ_COMPRESS:-xz}" != none ]; then
	case "${TABWIZ_COMPRESS:-xz}" in
	zstd) echo "=== compressing the image (zstd -19)…"; zstd -19 -T0 --long=27 -q -f "$IMG" -o "$IMG.zst" && Z="$IMG.zst" ;;
	*) echo "=== compressing the image (xz -9e: the smallest file, it takes a while)…"; xz -T0 -9e -k -f "$IMG" && Z="$IMG.xz" ;;
	esac
	if [ -n "${Z:-}" ] && [ -s "$Z" ]; then
		chown "$U" "$Z" 2>/dev/null || true
		echo "    $(basename "$Z"): $(du -h "$Z" | cut -f1) (from $(du -h --apparent-size "$IMG" | cut -f1))"
		[ "${TABWIZ_KEEP_IMG:-0}" = 1 ] || { rm -f "$IMG"; IMG=$Z; }
	else echo "    (compression failed: the image stays uncompressed)"; fi
fi
D4G_OK=1   # the cleanup trap now removes work/tmp, mnt, fw, state, logs (work/cache stays)
echo "Done. Debian is on ${CARD2:+$CARD2 and }${CARD:-$IMG}."
[ -n "$IMG" ] && [ -z "$CARD2" ] && echo "Write it to the WHOLE card:  sudo dd if=$IMG of=/dev/sdX bs=4M status=progress conv=fsync"
[ -n "$BACKUP" ] && echo "Your old home folder is also kept on the PC: $BACKUP"
echo "First boot: the setup screen (language, Wi-Fi, time zone, desktops), then the login screen (user goya)."
echo
echo "made with love by as999(as999X) ❤️"
