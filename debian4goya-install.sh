#!/bin/bash
# debian4goya: install the TouchWiz Next desktop (1.0 alpha) on the Debian 13 card (debian4goya.sh runs it on a fresh card too).
# Card in the reader (Fedora):
#   sudo bash debian4goya-install.sh ~/Downloads/goya-android
# goya-android/p3110/ = the Galaxy Tab 2 7.0 firmware pieces (app/ framework/ fonts/ media/) made by
# pc-tools/goya-pull-p3110-fw.sh; goya-android/p3110sel.zip (+ .z01 ... .z12) is unpacked there automatically.
# ONLY that firmware is used (pictures, sounds, fonts, icons); nothing of the older sets is kept.
# Goya itself contains no Samsung files; the importer copies them onto the card for your personal use.
# Builds goya-desktop inside the card (armhf, via qemu), installs Goya Settings and the session.
# XFCE and Phosh stay as they are; choose the session in the login screen.
set -euo pipefail
trap 'echo "ERROR: the installer stopped at line $LINENO: $BASH_COMMAND" >&2' ERR
HERE=$(dirname "$(readlink -f "$0")")
. "$HERE/debian4goya-common.sh"
[ "$(id -u)" = 0 ] || { echo "run it with sudo"; exit 1; }
# the TouchWiz Next sources (the desktop: a separate repository; debian4goya.sh passes D4G_TW_SRC)
SRC=$(find_touchwiz) || { echo "the TouchWiz Next sources are missing"; exit 1; }
GSRC=$(find_goya_system) || { echo "the goya-system sources are missing"; exit 1; }
PCT=$HERE/pc-tools
# everything the PC needs for the whole build (qemu for the card, git + Java + ant for the J2ME games, unzip, Pillow)
if command -v dnf >/dev/null; then
	NEED=""; for p in qemu-user-static git ant java-25-openjdk-devel rsync unzip python3-pillow e2fsprogs dosfstools; do rpm -q $p >/dev/null 2>&1 || NEED="$NEED $p"; done
	[ -n "$NEED" ] && { echo "=== the PC: installing$NEED"; dnf install -y --skip-unavailable $NEED >/dev/null 2>&1 || dnf install -y $NEED || echo "    (some PC packages could not be installed:$NEED)"; }
	[ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || systemctl restart systemd-binfmt 2>/dev/null || true
fi
ROOT=${TABWIZ_ROOT:-$(blkid -L goyaroot || true)}   # debian4goya.sh names the new card's partitions
[ -n "$ROOT" ] || { echo "Debian 13 card not found (no partition labelled goyaroot). Insert the card and try again; check with: lsblk -f"; exit 1; }
for m in $(findmnt -rn -S "$ROOT" -o TARGET); do umount "$m"; done
M=$MNTD/goya; mkdir -p $M; mount "$ROOT" $M
cleanup() { umount -R $M 2>/dev/null || true; rmdir $M 2>/dev/null || true; }; trap cleanup EXIT
grep -q trixie $M/etc/os-release || { echo "this is not the Debian 13 card"; exit 1; }
for d in dev dev/pts proc sys; do mount --bind /$d $M/$d; done
rm -f $M/etc/resolv.conf; cp -L /etc/resolv.conf $M/etc/resolv.conf
IN() { chroot $M env TMPDIR=/tmp LC_ALL=C.UTF-8 DEBIAN_FRONTEND=noninteractive "$@"; }

APKS="${1:-}"; MEDIA="${2:-}"
if [ -z "$APKS" ]; then
	U=${SUDO_USER:-${USER:-root}}; UH=$(getent passwd "$U" | cut -d: -f6)
	if [ -d "$UH/Downloads/goya-android" ]; then APKS="$UH/Downloads/goya-android"
	else F=$(find "$UH/Downloads" "$HERE" -maxdepth 3 -iname '*SecLauncher3*.apk' 2>/dev/null | head -1 || true); [ -n "$F" ] && APKS=$(dirname "$F"); fi
	if [ -z "$MEDIA" ]; then for d in "$UH/Downloads/ui" "$UH/Downloads/tw-ui-sounds" "$UH/Downloads/audio/ui"; do [ -d "$d" ] && MEDIA=$d && break; done; fi
fi

echo "=== 0/4 software sources: main + contrib + non-free + trixie-backports (for the Store)"
if [ -f $M/etc/apt/sources.list.d/debian.sources ]; then
	sed -i -E '/^Components:/ s/.*/Components: main contrib non-free non-free-firmware/' $M/etc/apt/sources.list.d/debian.sources
	grep -q 'trixie-backports' $M/etc/apt/sources.list.d/debian.sources || \
		sed -i -E '0,/^Suites:.*trixie-updates/ s/^(Suites:.*trixie-updates)$/\1 trixie-backports/' $M/etc/apt/sources.list.d/debian.sources
fi
if [ -f $M/etc/apt/sources.list ]; then
	sed -i -E '/^deb(-src)? .*debian(\.org)?\/debian\/? trixie/ { / contrib/! s/ main( |$)/ main contrib non-free non-free-firmware\1/ }' $M/etc/apt/sources.list
fi
if ! grep -rqs 'trixie-backports' $M/etc/apt/sources.list $M/etc/apt/sources.list.d/; then
	echo 'deb http://deb.debian.org/debian trixie-backports main contrib non-free non-free-firmware' > $M/etc/apt/sources.list.d/goya-backports.list
fi
echo "    ok"

echo "=== 1/4 packages (build tools + runtime), a few minutes"
IN apt-get update -qq
# alpha5: a card that is updated from the PC gets every Debian update too (TABWIZ_UPGRADE=0: not now)
[ "${TABWIZ_UPGRADE:-1}" = 1 ] && { echo "=== Debian updates"; IN apt-get -y -o Dpkg::Options::=--force-confold full-upgrade >/dev/null 2>&1 && echo "    ok" || echo "    (some updates failed; the install goes on)"; }
IN apt-get install -y --no-install-recommends build-essential meson ninja-build pkg-config \
	libwlroots-0.18-dev libwayland-dev libxkbcommon-dev libcairo2-dev libpango1.0-dev libgdk-pixbuf-2.0-dev \
	libdrm-dev libpixman-1-dev libxcb1-dev \
	libcurl4-openssl-dev libjson-c-dev libjpeg-dev libvterm-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev wayland-protocols \
	xwayland squeekboard python3-gi python3-gi-cairo gir1.2-gtk-3.0 librsvg2-common dconf-cli desktop-file-utils shared-mime-info >/dev/null
for p in grim wlr-randr gstreamer1.0-pulseaudio gstreamer1.0-x xwayland appstream fonts-roboto fonts-noto-core fonts-noto-cjk fonts-noto-ui-extra fonts-noto-color-emoji libnotify-bin wireplumber bluez rfkill sudo \
	python3-telethon gir1.2-webkit2-4.1 gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-libav gstreamer1.0-pipewire \
	unzip python3-pip quickjs nodejs xfce4-taskmanager pulseaudio-utils desktop-base grim retroarch libretro-nestopia libretro-snes9x libretro-gambatte libretro-mgba libretro-genesisplusgx python3-python-socks alsa-utils webp-pixbuf-loader xdg-utils pipewire-bin sound-theme-freedesktop ffmpegthumbnailer tzdata fontconfig mupdf python3-pil gstreamer1.0-gtk3 gir1.2-gst-plugins-base-1.0 gstreamer1.0-plugins-bad pipewire pipewire-pulse pipewire-alsa wireplumber alsa-ucm-conf libspa-0.2-modules; do
	# (LibreOffice is no longer in this list: it came on every card even when it was not chosen in the build tool;
	#  it is installed only when chosen there (TABWIZ_APPS) or from the Store, and tabwiz-fixes (A1) dresses it either way)
	IN apt-get install -y --no-install-recommends $p >/dev/null 2>&1 || echo "    (could not install $p, skipped)"
done
# the mpv player is gone (TabWizDE plays everything with its own player); PackageKit only eats memory here
IN apt-get install -y --no-install-recommends v4l-utils i2c-tools usbutils gstreamer1.0-tools >/dev/null 2>&1 || true   # for tabwiz-tablet-report.sh
IN apt-get purge -y mpv mpvpaper >/dev/null 2>&1 || true
# 0.12 memory: services the tablet does not need (masked, not purged, so no other package is pulled out)
IN systemctl disable --now udisks2 avahi-daemon avahi-daemon.socket accounts-daemon power-profiles-daemon goya-monitor >/dev/null 2>&1 || true
IN systemctl mask udisks2 avahi-daemon avahi-daemon.socket accounts-daemon power-profiles-daemon goya-monitor >/dev/null 2>&1 || true
IN systemctl --global mask xdg-desktop-portal.service xdg-desktop-portal-gtk.service xdg-desktop-portal-kde.service xdg-desktop-portal-gnome.service xdg-desktop-portal-wlr.service >/dev/null 2>&1 || true
# Bluetooth: off at boot; the switch in Settings / the panel starts and stops bluetoothd (polkit lets the user do that)
IN systemctl disable bluetooth >/dev/null 2>&1 || true
mkdir -p $M/etc/polkit-1/rules.d
cat > $M/etc/polkit-1/rules.d/50-tabwiz-bluetooth.rules <<'PK'
polkit.addRule(function(action, subject) {
  if (action.id == "org.freedesktop.systemd1.manage-units" && action.lookup("unit") == "bluetooth.service" && subject.local && subject.active)
    return polkit.Result.YES;
});
PK
# Phosh: power off / restart / suspend for the person at the tablet without a password
cat > $M/etc/polkit-1/rules.d/50-tabwiz-power.rules <<'PK'
polkit.addRule(function(action, subject) {
  if ((action.id == "org.freedesktop.login1.suspend" || action.id == "org.freedesktop.login1.reboot" ||
       action.id == "org.freedesktop.login1.power-off" || action.id == "org.freedesktop.login1.hibernate") && subject.local && subject.active)
    return polkit.Result.YES;
});
PK
# AllShare Play on Phosh (goya-castd): the person at the tablet may add the browser's touch screen and keyboard
mkdir -p $M/etc/udev/rules.d
echo 'KERNEL=="uinput", SUBSYSTEM=="misc", TAG+="uaccess", OPTIONS+="static_node=uinput"' > $M/etc/udev/rules.d/70-tabwiz-uinput.rules
# Phosh: portrait = 90 degrees on this landscape screen (Phosh uses 270 = upside down)
mkdir -p $M/etc/xdg/autostart; install -m 644 $SRC/data/goya-rotfix.desktop $SRC/data/tabwiz-osk.desktop $M/etc/xdg/autostart/
install -m 644 $SRC/data/tabwiz-theme.desktop $M/etc/xdg/autostart/; install -m 755 $SRC/data/tabwiz-apply-theme $M/usr/local/bin/
# Phosh on-screen keyboard: squeekboard (phosh-osk-stub does not start on this tablet: "sm.puri.OSK0 not provided")
# (the Phosh/Lomiri fixes: tabwiz-fixes, at the end; the setup screen runs the same)
IN systemctl mask packagekit.service >/dev/null 2>&1 || true
# less memory for the sound server: no camera or Bluetooth MIDI monitors in WirePlumber
mkdir -p $M/etc/wireplumber/wireplumber.conf.d
printf 'wireplumber.profiles = {\n  main = {\n    monitor.libcamera = disabled\n    monitor.bluez-midi = disabled\n  }\n}\n' > $M/etc/wireplumber/wireplumber.conf.d/90-tabwiz.conf
echo "    ok"

# yt-dlp from Debian is too old for YouTube: newest yt-dlp + its JavaScript challenge solver (yt-dlp-ejs) from PyPI
IN pip install --break-system-packages -q -U "yt-dlp[default]" >/dev/null 2>&1 && echo "    yt-dlp: $(IN /usr/local/bin/yt-dlp --version 2>/dev/null)" || echo "    (pip yt-dlp failed; using Debian's)"
printf -- '--js-runtimes quickjs\n--js-runtimes node\n' > $M/etc/yt-dlp.conf

echo "=== 2/4 build goya-desktop (compiling on the card's armhf userland through qemu)"
if step_done tw_build && [ -x $M/usr/local/bin/goya-desktop ] && [ -d $M/usr/local/src/goya-desktop/build ]; then
	echo "    done before (the build of the stopped run is used)"
else
	rm -rf $M/usr/local/src/goya-desktop; mkdir -p $M/usr/local/src
	cp -r "$SRC" $M/usr/local/src/goya-desktop
	IN sh -c 'cd /usr/local/src/goya-desktop && rm -rf build && meson setup build --prefix=/usr/local --buildtype=release >/dev/null && ninja -C build && ninja -C build install >/dev/null'
	[ -x $M/usr/local/bin/goya-desktop ] && step_mark tw_build
fi
[ -x $M/usr/local/bin/goya-desktop ] || { echo "build failed"; exit 1; }
echo "    ok: $(du -h $M/usr/local/bin/goya-desktop | cut -f1) binary"

echo "=== 3/4 session, settings app, defaults"
S=$M/usr/local/src/goya-desktop
# goya-system (the SM-T110 system layer, its own repository) is kept on the card too: tabwiz-fixes / tabwiz-update use it
rm -rf $M/usr/local/src/goya-system; cp -r "$GSRC" $M/usr/local/src/goya-system; rm -rf $M/usr/local/src/goya-system/.git
GSYS=$M/usr/local/src/goya-system
# greetd (which makes these folders) is installed later: make them here (this was the "No such file or directory" of the first builds)
mkdir -p $M/usr/share/wayland-sessions $M/usr/local/bin $M/usr/local/sbin $M/usr/local/share/applications $M/etc/goya $M/etc/tabwiz $M/etc/xdg/autostart $M/etc/sudoers.d
# a Python app is installed only while it has no C version (the C programs were installed by the build above)
py_app() { for f in "$@"; do [ -f "$f" ] || continue; b=$(basename "$f"); [ -x "$S/build/$b" ] && continue; install -m 755 "$f" $M/usr/local/bin/; done; }
install -m 755 $S/store/goya-apt $M/usr/local/sbin/goya-apt
py_app $S/browser/goya-browser
rm -f $M/usr/local/share/goya/goya_theme.py $M/usr/local/bin/goya-zygote $M/usr/local/bin/goya-run $M/usr/local/bin/goya-hub   # the Python apps of 0.11 and their starter
install -D -m 644 $S/data/samsung-keyboard/us.yaml $M/usr/local/share/goya/samsung-keyboard/us.yaml
mkdir -p $M/usr/local/share/goya/locale; install -m 644 $S/data/locale/*.tsv $M/usr/local/share/goya/locale/
# (the Arabic locale: tabwiz-fixes S3)
py_app $S/apps/goya-*
install -m 755 $S/tools/goya-import-touchwiz $M/usr/local/bin/
IN update-alternatives --install /usr/bin/x-terminal-emulator x-terminal-emulator /usr/local/bin/goya-terminal 60 >/dev/null 2>&1 || true   # programs that want a terminal get TabWizDE's
install -m 755 $S/tools/goya-sound-doctor $M/usr/local/bin/
# sound: the PipeWire user services on for every user (an image made with --no-install-recommends may lack them)
IN systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service >/dev/null 2>&1 || true
for u in $(awk -F: '$3>=1000 && $3<60000 {print $1}' $M/etc/passwd); do IN usermod -aG audio,video "$u" 2>/dev/null || true; done
# 0.9: apps that only opened a web site or another program are gone
for a in contacts email gmail maps dropbox downloads playstore ssuggest office; do rm -f $M/usr/local/share/applications/goya-$a.desktop $M/usr/local/bin/goya-$a; done
# the store installs packages without asking for a password (only through goya-apt)
printf 'goya ALL=(root) NOPASSWD: /usr/local/sbin/goya-apt\n%%sudo ALL=(root) NOPASSWD: /usr/local/sbin/goya-apt\n' > $M/etc/sudoers.d/goya-store
chmod 440 $M/etc/sudoers.d/goya-store
# alpha5: Settings > Memory changes the compressed swap (zram) through tabwiz-sys (checked values only)
install -m 755 $GSYS/system/tabwiz-sys $GSYS/system/goya-zram $M/usr/local/sbin/
install -m 644 $GSYS/system/goya-zram.service $M/etc/systemd/system/goya-zram.service
printf '%%sudo ALL=(root) NOPASSWD: /usr/local/sbin/tabwiz-sys\n' > $M/etc/sudoers.d/tabwiz-sys; chmod 440 $M/etc/sudoers.d/tabwiz-sys
IN visudo -cf /etc/sudoers.d/tabwiz-sys >/dev/null || rm -f $M/etc/sudoers.d/tabwiz-sys
# alpha5: sudo tabwiz-update on the tablet brings Debian and TouchWiz Next up to date (Settings > About device);
# the repository comes from publish-github.sh (update-repo.conf) or from a git clone of the sources
install -m 755 $GSYS/system/tabwiz-update $M/usr/local/sbin/tabwiz-update
mkdir -p $M/etc/tabwiz
if [ -f "$SRC/update-repo.conf" ]; then cp "$SRC/update-repo.conf" $M/etc/tabwiz/update.conf
elif [ -d "$SRC/.git" ] && R=$(git -C "$SRC" remote get-url origin 2>/dev/null); then printf 'REPO=%s\n' "$R" > $M/etc/tabwiz/update.conf; fi
IN apt-get install -y --no-install-recommends git >/dev/null 2>&1 || true
IN visudo -cf /etc/sudoers.d/goya-store >/dev/null || { echo "sudoers check failed, removing it"; rm -f $M/etc/sudoers.d/goya-store; }
install -m 755 $S/data/goya-desktop-session $M/usr/local/bin/goya-desktop-session
install -m 644 $S/data/goya-desktop.desktop $M/usr/share/wayland-sessions/goya-desktop.desktop
mkdir -p $M/usr/local/share/applications $M/usr/share/icons/hicolor/scalable/apps
for f in goya-settings goya-store org.goya.browser goya-weather goya-worldclock $(cd $S/data && ls goya-*.desktop | grep -v '^goya-desktop' | grep -v rotfix | grep -v tabwiz-theme | grep -v tabwiz-osk | sed 's/.desktop$//'); do install -m 644 $S/data/$f.desktop $M/usr/local/share/applications/$f.desktop; done
# GIO finds the apps for a file type only through mimeinfo.cache (My Files "Open with")
IN update-desktop-database -q /usr/local/share/applications 2>/dev/null; IN update-desktop-database -q /usr/share/applications 2>/dev/null
# Goya Internet as the default browser for the goya user
mkdir -p $M/home/goya/.config
printf '[Default Applications]\nx-scheme-handler/http=org.goya.browser.desktop\nx-scheme-handler/https=org.goya.browser.desktop\ntext/html=org.goya.browser.desktop\n' > $M/home/goya/.config/mimeapps.list
IN chown -R goya:goya /home/goya/.config
# icon pack supplied by the user (TouchWiz-style app icons) + settings category icons
rm -rf $M/usr/local/share/goya/app-icons $M/usr/local/share/goya/settings-icons $M/usr/local/share/goya/ui $M/usr/local/share/goya/fallback-icons
mkdir -p $M/usr/local/share/goya
rm -rf $M/usr/local/share/goya/app-icons $M/usr/local/share/goya/settings-icons $M/usr/local/share/goya/ui $M/usr/local/share/goya/fallback-icons $M/usr/share/goya/wallpaper.jpg 2>/dev/null   # pictures of earlier versions
rm -f $M/usr/share/icons/hicolor/scalable/apps/goya-settings.svg; mkdir -p $M/usr/share/icons/hicolor/96x96/apps
IN gtk-update-icon-cache -q /usr/share/icons/hicolor 2>/dev/null || true
# TouchWiz artwork and sounds from YOUR APKs (personal use; nothing of it is part of Goya)
# 0.13.1: or straight from YOUR firmware: the zip from the web (MOT-P3110XWBLH3-....zip) or its .tar.md5, given as the
# argument or lying in the folder. Only the system image is unpacked (streamed, the space is checked first); what is
# taken out of it is removed after the import; the firmware file itself stays.
FW=""; FWMADE=""
IMPD=$APKS; [ -n "$APKS" ] && [ -d "$APKS/p3110/app" ] || IMPD=$FWD/import   # the folder with p3110/ (yours, or the one made in work/fw)
if [ -n "$APKS" ] && [ -f "$APKS" ]; then FW="$APKS"; APKS=$(dirname "$FW"); fi
if [ -n "$APKS" ] && [ -z "$FW" ] && [ ! -d "$APKS/p3110/app" ] && [ ! -f "$APKS/p3110sel.zip" ]; then
	FW=$(ls -S "$APKS"/*[Pp]3110*.zip "$APKS"/*.tar.md5 "$APKS"/*[Pp]3110*.tar 2>/dev/null | head -1 || true)
fi
if [ -n "$FW" ] && [ ! -d "$IMPD/p3110/app" ]; then
	echo "    firmware: $(basename "$FW")"
	FI="$FWD/system.img"; FM="$FWD/system"; P="$IMPD/p3110"
	FB="$FWD/boot.img"
	if python3 $PCT/tabwiz-fw-extract "$FW" "$FI" "$FB" && mkdir -p "$FM" && mount -o loop,ro "$FI" "$FM"; then
		# 0.13.3: the pictures of the firmware's charging screen (Android 4 "charger" PNGs), if the firmware has them
		python3 $PCT/tabwiz-charger-pics "$FWD/charger.bin" "$FB" "$FM" $(ls "$APKS"/*boot*.img 2>/dev/null | cat) || true
		mkdir -p "$P/app" "$P/framework" "$P/fonts" "$P/media"
		find "$FM/app" -name "*.apk" -size -25M -exec cp {} "$P/app/" \;
		cp "$FM"/framework/*-res.apk "$P/framework/" 2>/dev/null || true
		cp -r "$FM/fonts/." "$P/fonts/"; cp -r "$FM/media/audio" "$P/media/" 2>/dev/null || true
		cp "$FM"/media/*.zip "$P/media/" 2>/dev/null || true; cp "$FM/build.prop" "$P/" 2>/dev/null || true
		umount "$FM"; FWMADE=1
		echo "    firmware: $(du -sm "$P" | cut -f1) MB of pictures, fonts and sounds taken out"
	else
		umount "$FM" 2>/dev/null || true; echo "    could not take the pictures out of $(basename "$FW") (see above)"
	fi
	rm -rf "$FI" "$FM" "$FB"
fi
# charging pictures from a boot.img lying in the folder (e.g. the tablet's own), when the firmware gave none
if [ -n "$APKS" ] && [ -d "$APKS" ] && [ ! -f "$FWD/charger.bin" ] && ls "$APKS"/*boot*.img >/dev/null 2>&1; then
	python3 $PCT/tabwiz-charger-pics "$FWD/charger.bin" "$APKS"/*boot*.img || true
fi
if [ -n "$APKS" ] && [ ! -d "$IMPD/p3110/app" ] && [ -f "$APKS/p3110sel.zip" ]; then
	echo "    unpacking p3110sel.zip"; mkdir -p "$IMPD/p3110"
	(cd "$APKS" && zip -q -s 0 p3110sel.zip --out "$FWD/p3110-all.zip" && unzip -q -o "$FWD/p3110-all.zip" -d "$IMPD/p3110" && rm -f "$FWD/p3110-all.zip") || echo "    could not unpack p3110sel.zip (are all p3110sel.z01..z12 next to it?)"
fi
if [ -n "$IMPD" ] && [ -d "$IMPD/p3110/app" ]; then
	echo "    importing the TouchWiz artwork from $APKS"
	rm -rf $M/usr/local/share/goya/touchwiz
	python3 "$SRC/tools/goya-import-touchwiz" --dest $M/usr/local/share/goya/touchwiz ${MEDIA:+--media "$MEDIA"} "$IMPD" | sed 's/^/    /'
	mkdir -p $M/usr/local/share/fonts; ln -sfn /usr/local/share/goya/touchwiz/fonts $M/usr/local/share/fonts/goya-touchwiz
	IN fc-cache -f >/dev/null 2>&1 || true
	IN python3 /usr/local/src/goya-desktop/tools/tabwiz-polaris-office /usr/local/share/goya/touchwiz | sed 's/^/    /'   # LibreOffice as Polaris Office
	
else
	if [ -d $M/usr/local/share/goya/touchwiz/ics-launcher2 ]; then
		echo "    TouchWiz pictures: already on the card (kept). To import again (and take the charging pictures), put MOT-P3110XWBLH3-....zip or its .tar.md5 in $APKS"
	else
		echo "    no firmware: put MOT-P3110XWBLH3-....zip or its .tar.md5 in $APKS (TouchWiz Next shows no pictures without it)"
	fi
fi
mkdir -p $M/etc/dconf/db/local.d $M/etc/dconf/profile
[ -f $M/etc/dconf/profile/user ] || printf 'user-db:user\nsystem-db:local\n' > $M/etc/dconf/profile/user
install -m 644 $S/data/20-goya-desktop.dconf $M/etc/dconf/db/local.d/20-goya-desktop
install -m 644 $S/data/30-goya-light.dconf $M/etc/dconf/db/local.d/30-goya-light
install -m 755 $GSYS/system/goya-light $M/usr/local/sbin/goya-light; IN /usr/local/sbin/goya-light
mkdir -p $M/etc/profile.d $M/etc/environment.d; install -m 644 $GSYS/data/90-goya-render.sh $M/etc/profile.d/90-goya-render.sh
printf 'SAL_DISABLESKIA=1\n' > $M/etc/environment.d/90-goya-render.conf
IN dconf update
install -m 644 $GSYS/data/65-goya-backlight.rules $M/etc/udev/rules.d/65-goya-backlight.rules
mkdir -p $M/etc/systemd/logind.conf.d
printf '[Login]\n# the power button turns the screen off/on in Goya Desktop (Phosh and XFCE handle it themselves)\nHandlePowerKey=ignore\n' > $M/etc/systemd/logind.conf.d/goya-desktop.conf
mkdir -p $M/etc/goya
printf 'rotation=0\nidle=120\nhome_pages=5\nclock24=0\ntheme=touchwiz\nlock_screen=1\nlock_effect=circle\nsounds=1\nhotseat=org.goya.browser;goya-store;goya-settings;xfce4-terminal\nhome_apps=goya-youtube;org.goya.browser;goya-store;goya-musichub\ntray=xfce4-taskmanager;goya-calculator|org.gnome.Calculator|galculator;goya-worldclock;goya-memo|org.xfce.mousepad;goya-music;goya-calendar|orage\nxkb_layout=us,ara\nmem_min_mb=60\nhide_apps=sm.puri.Squeekboard;sm.puri.OSK0;org.freedesktop.Xwayland;debian-uxterm;foot-server;footclient\n' > $M/etc/goya/desktop.conf
rm -f $M/home/goya/.config/goya/home-*.conf $M/home/goya/.config/goya/hotseat.conf
# 0.12 login manager: greetd + the TabWizDE login screen (goya-desktop --greeter) instead of SDDM, whose Xorg
# greeter and kwalletd stayed in memory (~100 MB) after logging in. SDDM stays installed but off (fallback:
# sudo systemctl disable greetd; sudo systemctl enable sddm).
install -m 755 $GSYS/data/tabwiz-session $M/usr/local/bin/tabwiz-session
install -m 755 $S/data/tabwiz-firstboot $M/usr/local/bin/tabwiz-firstboot
install -m 755 $GSYS/system/tabwiz-setup-helper $GSYS/system/tabwiz-desktops $M/usr/local/sbin/
# 0.14: Phosh: Log out / Suspend / Restart / Power off as apps too, and no password asked for them at the tablet
mkdir -p $M/etc/polkit-1/rules.d $M/usr/local/share/applications
install -m 644 $GSYS/data/49-tabwiz-power.rules $M/etc/polkit-1/rules.d/
install -m 644 $GSYS/data/phosh/tabwiz-*.desktop $M/usr/local/share/applications/
# alpha6b: every fix (desktops, Mesa, EROFS, locale, programs, start menu name) is in ONE file, tabwiz-fixes,
# each with its reason; it runs at the end of this install (and the same way in debian4goya-test.sh and on the tablet)
install -m 755 $GSYS/system/tabwiz-fixes $M/usr/local/sbin/tabwiz-fixes
# 0.13: AllShare's sound / second desktop helpers; TabWizDE's own lock screen effects and live wallpapers
install -m 755 $S/data/goya-allshare-sound $S/data/goya-allshare-desktop $S/data/goya-allshare-x11 $M/usr/local/bin/
rm -rf $M/usr/local/share/goya/lockfx $M/usr/local/share/goya/live; mkdir -p $M/usr/local/share/goya
cp -r $S/data/lockfx $S/data/live $M/usr/local/share/goya/
if IN apt-get install -y --no-install-recommends greetd >/dev/null 2>&1; then
	GU=$(IN getent passwd _greetd >/dev/null && echo _greetd || echo greeter)
	mkdir -p $M/etc/greetd
	cat > $M/etc/greetd/config.toml <<GC
[terminal]
vt = 7

[default_session]
command = "/usr/local/bin/goya-session wayland /usr/local/bin/goya-desktop --greeter"
user = "$GU"
GC
	# first start: the setup screen (language, Wi-Fi, time zone, desktops) before the login screen
	if [ "${TABWIZ_SETUP:-1}" = 1 ] && [ ! -e $M/var/lib/tabwiz/setup-done ]; then
		mkdir -p $M/var/lib/tabwiz; touch $M/var/lib/tabwiz/firstboot
		# alpha5: greetd's initial_session (a real login of goya, so Wi-Fi, sound, restart and power off are allowed)
		# runs the setup at every boot until it is finished; the setup reopens if it is closed; a log out or a
		# crash leads to the normal login screen (password). alpha4 ran it as the greeter: no Wi-Fi, no restart.
		printf '\n[initial_session]\ncommand = "/usr/local/bin/tabwiz-firstboot"\nuser = "goya"\n' >> $M/etc/greetd/config.toml
		echo 'goya ALL=(root) NOPASSWD: /usr/local/sbin/tabwiz-setup-helper' > $M/etc/sudoers.d/tabwiz-setup; chmod 440 $M/etc/sudoers.d/tabwiz-setup
	fi
	IN usermod -aG video,input,render,audio $GU 2>/dev/null || true
	mkdir -p $M/var/lib/tabwiz-greeter
	[ -f $M/var/lib/tabwiz-greeter/last ] || echo "goya goya-desktop.desktop" > $M/var/lib/tabwiz-greeter/last
	IN chown -R $GU /var/lib/tabwiz-greeter
	mkdir -p $M/etc/systemd/system/greetd.service.d
	# 0.14.1: plymouth quits before the login screen (0.14's --retain-splash + Conflicts kept the animation on forever)
	printf '[Unit]\nAfter=goya-drm-setup.service goya-touch-calibrate.service plymouth-quit-wait.service systemd-user-sessions.service\nWants=goya-drm-setup.service\n\n[Service]\nEnvironmentFile=-/run/goya/env\nExecStartPre=-/bin/plymouth quit\n' > $M/etc/systemd/system/greetd.service.d/tabwiz.conf
	IN systemctl disable sddm >/dev/null 2>&1 || true
	IN systemctl enable greetd >/dev/null 2>&1 || true
	ln -sf /usr/lib/systemd/system/greetd.service $M/etc/systemd/system/display-manager.service
	echo /usr/sbin/greetd > $M/etc/X11/default-display-manager 2>/dev/null || true
	echo "    login screen: TouchWiz Next (greetd)"
else echo "    (greetd could not be installed: the old login screen stays)"; fi
echo "    ok"

echo "=== extra: swap file (cache), boot screen, boot logs"
# a swap file on the card next to zram: zram first (fast, priority 100), the card only when zram is full
SWAP_GB=${SWAP_GB:-2}
if ! grep -q '^/swapfile' $M/etc/fstab; then
	FREE=$(df -BG --output=avail $M | tail -1 | tr -dc 0-9)
	if [ "${FREE:-0}" -gt $((SWAP_GB + 2)) ]; then
		rm -f $M/swapfile
		fallocate -l ${SWAP_GB}G $M/swapfile 2>/dev/null || dd if=/dev/zero of=$M/swapfile bs=1M count=$((SWAP_GB * 1024)) status=none
		# mkswap runs on the PC, on the card's file (inside the chroot it reads the PC's /proc/swaps and refuses
		# when the PC itself has a /swapfile)
		chmod 600 $M/swapfile; mkswap "$M/swapfile" >/dev/null
		echo '/swapfile none swap sw,pri=10 0 0' >> $M/etc/fstab
		# swappiness / cache pressure come from 90-goya-perf.conf (swappiness 100: zram first); this file must not override them
		rm -f $M/etc/sysctl.d/90-goya-swap.conf
		echo "    swap file: ${SWAP_GB} GB (/swapfile, after zram)"
	else echo "    not enough free space for a ${SWAP_GB} GB swap file (free: ${FREE} GB), skipped"; fi
else echo "    swap file already there"; fi
UH=$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)
# the look of the programs that are not TabWizDE's own (GTK apps such as LibreOffice, Firefox, GIMP):
#   inside TabWizDE  Adwaita (theme and icons), the same as on the other desktops; only Settings keeps its TouchWiz look
#                    (put Windows-7*.zip in goya-android/; it is not shipped with TabWizDE)
#   other desktops   (Phosh, XFCE...) a GNOME look: Adwaita + Cantarell; Settings > TouchWiz look changes both
W7=$(find "$APKS" "$UH/Downloads" -maxdepth 3 -iname 'Windows-7*.zip' 2>/dev/null | head -1 || true)
if [ -n "$W7" ]; then
	WT=$(mktemp -d); unzip -q -o "$W7" -d "$WT"
	WI=$(dirname "$(find "$WT" -maxdepth 3 -name index.theme | head -1)")
	if [ -f "$WI/index.theme" ]; then
		rm -rf $M/usr/share/icons/Windows-7; cp -r "$WI" $M/usr/share/icons/Windows-7
		IN gtk-update-icon-cache -q -f /usr/share/icons/Windows-7 2>/dev/null || true
		echo "    Windows 7 icons for the other programs: $(basename "$W7")"
	fi
	rm -rf "$WT"
else echo "    no Windows-7*.zip in goya-android/: the other programs keep their own icons"; fi
IN apt-get install -y --no-install-recommends fonts-cantarell adwaita-icon-theme gnome-themes-extra >/dev/null 2>&1 || true
mkdir -p $M/etc/dconf/profile $M/etc/dconf/db/tabwiz.d $M/etc/dconf/db/local.d
# TabWizDE runs its GTK programs with a dconf database of its own (DCONF_PROFILE=tabwiz, set by goya-desktop-session)
printf 'user-db:tabwiz\nsystem-db:tabwiz\nsystem-db:local\n' > $M/etc/dconf/profile/tabwiz
printf "[org/gnome/desktop/interface]\nicon-theme='Adwaita'\ngtk-theme='Adwaita'\n" > $M/etc/dconf/db/tabwiz.d/10-tabwiz-look
printf "[org/gnome/desktop/interface]\ngtk-theme='Adwaita'\nicon-theme='Adwaita'\nfont-name='Cantarell 11'\ndocument-font-name='Cantarell 11'\ncolor-scheme='default'\n" > $M/etc/dconf/db/local.d/30-tabwiz-gnome-look
IN dconf update 2>/dev/null || true
IN systemctl enable ssh >/dev/null 2>&1 || true   # ssh starts with the tablet (for help from the PC)
# 0.13.3: the depth lock screen pictures (photo + cut-out subject) replace the four drawn ones; the photos are wallpapers too
rm -rf $M/usr/local/share/tabwiz/lockdepth; mkdir -p $M/usr/local/share/tabwiz/lockdepth $M/usr/share/backgrounds/tabwiz
cp -r $SRC/data/lockdepth/. $M/usr/local/share/tabwiz/lockdepth/
cp $SRC/data/wallpapers/* $M/usr/share/backgrounds/tabwiz/
echo "    lock screen layers: $(ls $M/usr/local/share/tabwiz/lockdepth | grep -v CREDITS | paste -sd, - | sed 's/,/, /g')"
DC=$M/home/goya/.config/goya/desktop.conf   # a removed drawn picture was chosen: take Mountains
if [ -f "$DC" ] && LD=$(sed -n 's/^lock_depth=//p' "$DC") && [ -n "$LD" ] && [ ! -d "$M$LD" ]; then
	sed -i 's|^lock_depth=.*|lock_depth=/usr/local/share/tabwiz/lockdepth/Mountains|' "$DC"
fi
# boot screen from the user's Samsung bootanimation (put LegacySamsungBootanimation*.zip or bootanimation.zip in goya-android/)
BA=$(find "$APKS" "$UH/Downloads" -maxdepth 3 \( -iname '*bootanimation*.zip' \) 2>/dev/null | head -1 || true)
if [ -n "$BA" ]; then
	# a flashable zip (META-INF + system/media/bootanimation.zip): take the boot animation from inside
	if unzip -l "$BA" 2>/dev/null | grep -q 'system/media/bootanimation.zip'; then
		BT=$(mktemp -d); unzip -q -o "$BA" system/media/bootanimation.zip -d "$BT" && BA="$BT/system/media/bootanimation.zip"
	fi
	IN apt-get install -y --no-install-recommends plymouth plymouth-label python3-pil >/dev/null 2>&1 || true
	T=$M/usr/share/plymouth/themes/goya-samsung; rm -rf $T; mkdir -p $T
	install -m 755 $S/tools/goya-make-bootsplash $M/usr/local/bin/
	# alpha6b: the frames are made once per boot animation and kept in work/cache (pictures: the same on the PC and
	# the tablet); they are made on the PC's own Python (seconds) when it has Pillow, otherwise through qemu
	BK=$(cat "$BA" $S/tools/goya-make-bootsplash | sha1sum | cut -c1-16); BC=$CACHE/bootsplash-$BK
	if [ -s "$BC/counts" ]; then
		echo "    boot screen frames: made before (work/cache)"
	else
		rm -rf "$BC.new"; mkdir -p "$BC.new"
		if python3 -c 'import PIL' 2>/dev/null; then
			echo "    making the boot screen frames (on the PC)…"
			python3 $S/tools/goya-make-bootsplash "$BA" "$BC.new" > "$BC.new/counts" 2>/dev/null || : > "$BC.new/counts"
		else
			echo "    making the boot screen frames (a few minutes through qemu)…"
			cp "$BA" $M/tmp/goya-ba.zip; mkdir -p $M/tmp/goya-bs
			IN /usr/local/bin/goya-make-bootsplash /tmp/goya-ba.zip /tmp/goya-bs > "$BC.new/counts" 2>/dev/null || : > "$BC.new/counts"
			cp -a $M/tmp/goya-bs/. "$BC.new/" 2>/dev/null; rm -rf $M/tmp/goya-ba.zip $M/tmp/goya-bs
		fi
		[ -s "$BC.new/counts" ] && { rm -rf "$BC"; mv "$BC.new" "$BC"; } || rm -rf "$BC.new"
	fi
	NN=""; if [ -s "$BC/counts" ]; then cp -a "$BC/." $T/; rm -f $T/counts; NN=$(cat "$BC/counts"); fi
	if [ -n "$NN" ]; then
		set -- $NN
		sed -e "s/__N0__/$1/" -e "s/__N1__/$2/" $S/data/plymouth/goya-samsung.script > $T/goya-samsung.script
		install -m 644 $S/data/plymouth/goya-samsung.plymouth $T/
		IN plymouth-set-default-theme goya-samsung 2>/dev/null || { mkdir -p $M/etc/plymouth; printf '[Daemon]\nTheme=goya-samsung\n' > $M/etc/plymouth/plymouthd.conf; }
		# kernel command line: quiet boot with the splash (the boot messages still go to the journal)
		for G in $M/boot/grub/grub.cfg $(for p in $(lsblk -nrpo NAME "$(lsblk -nrpo PKNAME "$ROOT")" | tail -n +2); do echo "$p"; done); do
			if [ -b "$GSYS" ]; then
				[ "$GSYS" = "$ROOT" ] && continue
				mkdir -p $MNTD/efi; mount "$GSYS" $MNTD/efi 2>/dev/null || continue
				for C in $(find $MNTD/efi -maxdepth 4 -name grub.cfg 2>/dev/null); do
					grep -q 'goya-splash' "$C" || { cp "$C" "$C.goya-bak"; sed -i -E '/^\s*(linux|chainloader)\s/ { /splash|keep_bootcon/! s/$/ quiet splash loglevel=3 vt.global_cursor_default=0 plymouth.ignore-serial-consoles/ }; 1i # goya-splash' "$C"; echo "    quiet boot added to $(basename $(dirname $C))/grub.cfg (backup: grub.cfg.goya-bak)"; }
					# 0.13.2: a start-menu entry with the boot messages instead of the boot screen; the "kernel messages" entry stays loud
					python3 - "$C" <<'GRUBLOG'
import re, sys
p = sys.argv[1]; s = open(p).read()
s = re.sub(r"(chainloader[^\n]*keep_bootcon[^\n]*?) quiet splash loglevel=3 vt.global_cursor_default=0 plymouth.ignore-serial-consoles", r"\1", s)
if "--id goya-log" not in s:
    m = re.search(r"menuentry '[^']*' --id goya \{.*?\n\}\n", s, re.S)
    if m:
        e = m.group(0).replace("--id goya {", "--id goya-log {").replace("'TabWizDE'", "'TabWizDE - boot messages (no boot screen)'", 1)
        e = re.sub(r" quiet splash loglevel=3 vt.global_cursor_default=0 plymouth.ignore-serial-consoles", " plymouth.enable=0 loglevel=6", e)
        s = s[:m.end()] + e + s[m.end():]
# 0.14: the kernel removes the UEFI framebuffer now (plymouth works): no plymouth.debug; a fully quiet start;
# the loud entry is the "debug mode"
s = s.replace(" plymouth.debug", "")
s = s.replace("quiet splash loglevel=3 vt.global_cursor_default=0", "quiet splash loglevel=0 vt.global_cursor_default=0 systemd.show_status=false rd.udev.log_level=0 udev.log_priority=0")
s = s.replace("'TabWizDE - kernel messages on screen'", "'TabWizDE - debug mode (boot messages and logs)'")
s = re.sub(r"(chainloader[^\n]*keep_bootcon)(?![^\n]*tabwiz\.debug)([^\n]*)", r"\1\2 plymouth.enable=0 tabwiz.debug=1", s)
open(p, "w").write(s)
GRUBLOG
				done
				umount $MNTD/efi
			elif [ -f "$GSYS" ] && ! grep -q 'goya-splash' "$GSYS"; then
				cp "$GSYS" "$G.goya-bak"; sed -i -E '/^\s*(linux|chainloader)\s/ { /splash/! s/$/ quiet splash loglevel=3 vt.global_cursor_default=0 plymouth.ignore-serial-consoles/ }; 1i # goya-splash' "$GSYS"
				echo "    quiet boot added to /boot/grub/grub.cfg (backup: grub.cfg.goya-bak)"
			fi
		done
		echo "    boot screen: $(basename "$BA") ($1 + $2 frames)"
	else echo "    could not make the boot screen frames, skipped"; fi
else
	# no Samsung boot animation: plymouth's own spinner, so the start is still quiet (no messages)
	IN apt-get install -y --no-install-recommends plymouth plymouth-themes >/dev/null 2>&1 && IN plymouth-set-default-theme spinner 2>/dev/null || true
	echo "    no bootanimation zip in $APKS: the plain boot screen (spinner)"
fi
# boot logs kept, but out of sight: persistent journal + a copy of every boot in /var/log/goya-boot (last 10)
mkdir -p $M/var/log/journal $M/var/log/goya-boot
cat > $M/etc/systemd/system/goya-bootlog.service <<'UNIT'
[Unit]
Description=Keep the boot log in /var/log/goya-boot
After=multi-user.target
[Service]
Type=oneshot
ExecStart=/bin/sh -c 'journalctl -b --no-pager > /var/log/goya-boot/boot-$(date +%%Y%%m%%d-%%H%%M%%S).log; ls -1t /var/log/goya-boot/boot-*.log | tail -n +11 | xargs -r rm -f'
[Install]
WantedBy=multi-user.target
UNIT
IN systemctl enable goya-bootlog.service >/dev/null 2>&1 || true
echo "    ok"

# kernel 4.19 with the 64-bit time ALSA ioctls (sound on Debian 13), see kernel/alsa-time64-4.19.patch
ESP=${TABWIZ_ESP:-$(blkid -L GOYAEFI || true)}
if [ -n "$ESP" ]; then
	for m in $(findmnt -rn -S "$ESP" -o TARGET); do umount "$m"; done
	mkdir -p $MNTD/efi; mount "$ESP" $MNTD/efi
	K=$MNTD/efi/goya419/zImage-419; DT=$MNTD/efi/goya419/pxa986-samsung-goyawifi-efi.dtb
	if [ -f "$S/kernel/zImage-419" ] && [ -f "$K" ] && ! cmp -s "$K" "$S/kernel/zImage-419"; then
		# 0.13: USB OTG host (USB sticks, keyboards, mice through a powered hub / Y-cable); the old kernel is kept
		[ -f "$K.before-0.13" ] || { cp "$K" "$K.before-0.13"; [ -f "$DT" ] && cp "$DT" "$DT.before-0.13"; }
		cp "$S/kernel/zImage-419" "$K"; cp "$S/kernel/pxa986-samsung-goyawifi-efi.dtb" "$DT"
		for t in "$S"/kernel/modules-*.tar.xz; do [ -f "$t" ] && tar -xJf "$t" -C $M --keep-directory-symlink; done
		echo "    kernel updated (1.0: binderfs and conntrack netlink; 0.14: plymouth works, no debug options; the kernel before 0.13: zImage-419.before-0.13)"
	fi
	# 0.13.3: pictures for the UEFI charging screen (read from \tabwiz\charger.bin)
	if [ -n "$APKS" ] && [ -f "$FWD/charger.bin" ]; then
		mkdir -p $MNTD/efi/tabwiz; cp "$FWD/charger.bin" $MNTD/efi/tabwiz/charger.bin
		echo "    charging screen pictures copied to the card"
	fi
	# the start menu (GRUB) in the Samsung look: the logo from the user's boot animation, the firmware's Roboto
	GC=$MNTD/efi/grub/grub.cfg
	if [ -f "$GC" ]; then
		FR=/usr/share/plymouth/themes/goya-samsung; RT=/usr/local/share/goya/touchwiz/fonts/system_Roboto-Regular.ttf
		[ -f "$M$RT" ] || RT=$(cd $M && ls usr/share/fonts/truetype/roboto/unhinted/RobotoTTF/Roboto-Regular.ttf 2>/dev/null | sed 's#^#/#')
		IN apt-get install -y --no-install-recommends grub-common >/dev/null 2>&1 || true
		rm -rf $M/tmp/grubtheme
		if [ -n "$RT" ] && IN python3 /usr/local/src/goya-desktop/tools/tabwiz-make-grub-theme $FR /usr/local/src/goya-desktop/data/grub/theme /tmp/grubtheme | sed 's/^/    /'; then
			for z in 14 16 20; do IN grub-mkfont -s $z -o /tmp/grubtheme/roboto_$z.pf2 "$RT" 2>/dev/null || true; done
			if [ -f $M/tmp/grubtheme/roboto_20.pf2 ]; then
				rm -rf $MNTD/efi/grub/themes/tabwiz; mkdir -p $MNTD/efi/grub/themes; cp -r $M/tmp/grubtheme $MNTD/efi/grub/themes/tabwiz
				grep -q 'themes/tabwiz' "$GC" || cat $S/data/grub/tabwiz-grub-theme.cfg >> "$GC"
				# the processor / graphics chip choice (tabwiz.render=) for cards made before 0.12
				if ! grep -q 'tabwiz.render=cpu' "$GC"; then
					python3 - "$GC" <<'PY'
import re, sys
p = sys.argv[1]; t = open(p).read()
m = re.search(r"menuentry '[^']*' --id goya \{.*?\n\}\n", t, re.S)
if m:
    e = m.group(0); add = ''
    for idn, name, arg in (('goya-gpu', 'Debian 13 - graphics chip (GPU)', 'tabwiz.render=gpu'), ('goya-cpu', 'Debian 13 - processor only (CPU, no GPU)', 'tabwiz.render=cpu')):
        x = re.sub(r"menuentry '[^']*' --id goya", "menuentry '%s' --id %s" % (name, idn), e, 1); x = re.sub(r"(chainloader [^\n]*)", lambda k: k.group(1) + ' ' + arg, x); add += x
    open(p, 'w').write(t.replace(e, e + add, 1))
PY
				fi
				echo "    start menu: Samsung look, processor / graphics chip entries"
			fi
		fi
		rm -rf $M/tmp/grubtheme
	fi
	umount $MNTD/efi
fi

# leftovers of older cards (the Android layer was dropped for good) are removed
rm -f $M/usr/local/bin/tabwiz-android $M/usr/local/bin/tabwiz-android-init $M/usr/local/bin/tabwiz-android-market \
	$M/usr/share/applications/tabwiz-android.desktop $M/etc/sudoers.d/tabwiz-android
rm -rf $M/usr/local/share/tabwiz/android
# Game Hub: touch controls (libretro common-overlays, CC BY 4.0) and J2ME games (freej2me-plus, GPL-3)
BC=$CACHE/installer; mkdir -p "$BC"
G() { "$@"; }
[ -d "$BC/common-overlays" ] || G git clone -q --depth 1 https://github.com/libretro/common-overlays.git "$BC/common-overlays" 2>/dev/null || true
if [ -d "$BC/common-overlays/gamepads" ]; then
	# only the "flat" pictures: Game Hub builds every console's layout from them (the user moves and resizes the buttons)
	OVD=$M/usr/local/share/tabwiz/overlays; rm -rf $OVD; mkdir -p $OVD/flat
	cp -r "$BC/common-overlays/gamepads/flat/img" $OVD/flat/
	cp "$BC/common-overlays/COPYING" $OVD/COPYING-common-overlays
	echo "    Game Hub controls: installed"
else echo "    (Game Hub controls could not be downloaded from GitHub)"; fi
[ -d "$BC/freej2me-plus" ] || G git clone -q --depth 1 https://github.com/TASEmulators/freej2me-plus.git "$BC/freej2me-plus" 2>/dev/null || true
if [ -d "$BC/freej2me-plus" ]; then
	JL=$BC/j2me-build.log; : > "$JL"
	if ! { command -v ant && ls /usr/lib/jvm/java-*-openjdk*/bin/javac; } >/dev/null 2>&1; then
		echo "    J2ME: installing ant + java-25-openjdk-devel on the PC…"
		dnf install -y ant java-25-openjdk-devel >>"$JL" 2>&1 || dnf install -y ant java-latest-openjdk-devel >>"$JL" 2>&1 || true
	fi
	JH=$(ls -d /usr/lib/jvm/java-25-openjdk* /usr/lib/jvm/java-latest-openjdk* /usr/lib/jvm/java-2[1-9]-openjdk* 2>/dev/null | while read d; do if [ -x "$d/bin/javac" ]; then echo "$d"; fi; done | head -1 || true)
	# new JDKs no longer compile for Java 8: try 17, then 11, then 8 (the tablet's Java 21/25 runs all of them)
	for JV in 17 11 8; do
		[ -f "$BC/freej2me-plus/build/freej2me_plus-lr.jar" ] && break; [ -n "$JH" ] || break
		echo "== ant, Java $JV" >>"$JL"
		(cd "$BC/freej2me-plus" && G env JAVA_HOME="$JH" PATH="$JH/bin:$PATH" ant -q -Dsource.version=$JV -Dtarget.version=$JV -Dant.build.javac.release=$JV jar-libretro >>"$JL" 2>&1) || true
	done
	if [ -f "$BC/freej2me-plus/build/freej2me_plus-lr.jar" ]; then
		mkdir -p $M/usr/local/share/tabwiz/j2me; cp "$BC/freej2me-plus/build/freej2me_plus-lr.jar" $M/usr/local/share/tabwiz/j2me/
		rm -rf $M/usr/local/src/freej2me-lr; cp -r "$BC/freej2me-plus/src/libretro" $M/usr/local/src/freej2me-lr
		# alpha6f: TABWIZ_ONDEMAND=1 (default): Java (~200 MB) is installed the first time a J2ME game is opened
		[ "${TABWIZ_ONDEMAND:-1}" = 1 ] || for J in openjdk-21-jre-headless openjdk-25-jre-headless openjdk-17-jre-headless default-jre-headless; do
			IN sh -c "command -v java" >/dev/null 2>&1 && break
			IN apt-get install -y --no-install-recommends $J >>"$JL" 2>&1 || true
		done
		JAVA_OK=$(IN sh -c 'java -version 2>&1 | head -1' 2>/dev/null); [ "${TABWIZ_ONDEMAND:-1}" = 1 ] && JAVA_OK="Java on first use"
		if IN sh -c 'cd /usr/local/src/freej2me-lr && make -j2 >/dev/null 2>&1 && mkdir -p /usr/local/lib/libretro && cp freej2me_plus_libretro.so /usr/local/lib/libretro/'; then
			[ -n "$JAVA_OK" ] && echo "    J2ME (freej2me-plus): installed ($JAVA_OK)" || { echo "    (J2ME: emulator built, but Java did not install on the card:)"; tail -n 5 "$JL" | sed 's/^/      /'; }
		else echo "    (J2ME emulator could not be built)"; fi
	else
		echo "    (J2ME: the Java part could not be built on the PC; Java found: ${JH:-none}. Last lines of $JL:)"
		tail -n 8 "$JL" | sed 's/^/      /'
	fi
fi

# 0.13.2: the "WebKit 2014" engine is gone (NetSurf in 0.13): its 250 MB and starter are removed
IN apt-get purge -y netsurf-gtk netsurf-common >/dev/null 2>&1 || true
rm -rf $M/opt/tabwiz-oldweb $M/opt/tabwiz-oldweb.new $M/usr/local/bin/tabwiz-oldweb

# 0.14: LibreOffice for 768 MB in the MS Office way (Tabbed ribbon, Colibre icons, .docx/.xlsx/.pptx, light look)
install -m 755 $S/tools/tabwiz-libreoffice $M/usr/local/bin/tabwiz-libreoffice
if [ -x $M/usr/bin/libreoffice ]; then
	IN apt-get install -y --no-install-recommends libreoffice-style-colibre libreoffice-gtk3 >/dev/null 2>&1 || true
	echo "    LibreOffice: lighter settings, Office-like ribbon and icons"
fi
# 0.14: Translate's offline voice, Power Cloud's Remote Desktop client, and the Colab notebook / PC server to hand
for p in espeak-ng freerdp3-wayland freerdp3-sdl; do IN apt-get install -y --no-install-recommends $p >/dev/null 2>&1 || true; done
mkdir -p $M/usr/local/share/tabwiz/cloud; cp $S/cloud/TabWizDE-PowerCloud.ipynb $S/cloud/tabwiz-stream-server.py $S/cloud/tabwiz-pc-server.sh $M/usr/local/share/tabwiz/cloud/
for h in $M/home/*; do [ -d "$h" ] || continue; mkdir -p "$h/PowerCloud"; cp $M/usr/local/share/tabwiz/cloud/* "$h/PowerCloud/"; chown -R --reference="$h" "$h/PowerCloud"; done
# 0.14: the look of TabWizDE's apps (tabwiz-lookd, ~1 MB): on other desktops only when chosen in Settings
mkdir -p $M/etc/xdg/autostart; install -m 644 $S/data/tabwiz-lookd.desktop $M/etc/xdg/autostart/tabwiz-lookd.desktop
# 0.14: game consoles: PS1 (pcsx_rearmed built in the card's system, ~20 min through qemu), N64, DS; PSP on request
install -m 755 $S/tools/tabwiz-emulators $M/usr/local/bin/tabwiz-emulators
install -m 755 $GSYS/system/tabwiz-ondemand $M/usr/local/sbin/tabwiz-ondemand
printf '%%sudo ALL=(root) NOPASSWD: /usr/local/sbin/tabwiz-ondemand\n' > $M/etc/sudoers.d/tabwiz-ondemand; chmod 440 $M/etc/sudoers.d/tabwiz-ondemand
if [ "${TABWIZ_EMULATORS:-1}" = 1 ] && ! step_done emulators; then
	# alpha6b: the PS1 core (pcsx_rearmed, ~20 minutes through qemu) is kept in work/cache by its upstream version:
	# it is built again only when pcsx_rearmed itself changes (offline: the newest one kept is used)
	PR=https://github.com/libretro/pcsx_rearmed.git; CC=$CACHE/cores; mkdir -p $CC
	PV=$(git ls-remote "$PR" HEAD 2>/dev/null | cut -c1-12); PC=""
	if [ -n "$PV" ]; then [ -s "$CC/pcsx_rearmed-$PV.so" ] && PC=$CC/pcsx_rearmed-$PV.so
	else PC=$(ls -t $CC/pcsx_rearmed-*.so 2>/dev/null | head -n 1); fi
	mkdir -p $M/usr/local/lib/libretro
	if [ -n "$PC" ]; then cp "$PC" $M/usr/local/lib/libretro/pcsx_rearmed_libretro.so; echo "    PS1 core: built before ($(basename "$PC" .so | cut -d- -f2), work/cache)"
	else echo "    emulators (PS1 is built here, ~20 minutes; kept for the next builds)…"; fi
	# alpha6f: TABWIZ_ONDEMAND=1 (default): RetroArch and the Debian cores are not put in the image (smaller download);
	# Game Hub installs them the first time a game is opened (tabwiz-ondemand). Only the built PS1 core goes in.
	if [ "${TABWIZ_ONDEMAND:-1}" = 1 ]; then IN env TABWIZ_EMU_CORES_ONLY=1 /usr/local/bin/tabwiz-emulators 2>&1 | sed 's/^/    /' || true
		echo "    RetroArch: installed on the tablet the first time a game is opened"
	else IN /usr/local/bin/tabwiz-emulators 2>&1 | sed 's/^/    /' || true; fi
	[ -z "$PC" ] && [ -n "$PV" ] && [ -s $M/usr/local/lib/libretro/pcsx_rearmed_libretro.so ] && \
		{ rm -f $CC/pcsx_rearmed-*.so; cp $M/usr/local/lib/libretro/pcsx_rearmed_libretro.so "$CC/pcsx_rearmed-$PV.so"; }
	step_mark emulators
fi


# programs chosen in the build tool (TABWIZ_APPS="libreoffice gimp vlc ..."), from Debian
if [ -n "${TABWIZ_APPS:-}" ]; then
	PK=""; for a in $TABWIZ_APPS; do case $a in
		libreoffice) PK="$PK libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gtk3 libreoffice-style-colibre" ;;
		firefox) PK="$PK firefox-esr" ;; *) PK="$PK $a" ;; esac; done
	echo "    programs:$PK"; IN apt-get install -y --no-install-recommends $PK 2>&1 | tail -n 2 | sed 's/^/    /' || echo "    (some programs were not installed)"
fi
echo "=== fixes (tabwiz-fixes: one file, every fix with its reason)"
# (the boot partition inside the card's system, so the fixes reach the start menu too)
EM=""; if [ -n "${ESP:-}" ] && ! mountpoint -q $M/boot/efi; then mkdir -p $M/boot/efi; mount "$ESP" $M/boot/efi && EM=1; fi
IN /usr/local/sbin/tabwiz-fixes all || echo "    (some fixes failed: the install goes on)"
[ -n "$EM" ] && umount $M/boot/efi
echo "=== 4/4 done"
rm -f $M/etc/resolv.conf; ln -s ../run/NetworkManager/resolv.conf $M/etc/resolv.conf
sync
echo "Boot the tablet: the TouchWiz Next login screen opens (swipe, then the password; the session list is under the field)."
echo "Log if something goes wrong: /home/goya/.cache/goya-desktop.log"
