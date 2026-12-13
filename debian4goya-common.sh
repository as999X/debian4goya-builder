# debian4goya-common.sh — shared by debian4goya.sh and debian4goya-install.sh (sourced, not run).
# Everything the tool makes while it works lives in ONE folder inside the tool's own folder:
#   work/cache/   kept between builds: the Debian base, downloads, the TouchWiz Next sources   (sudo bash debian4goya.sh --clean removes it)
#   work/tmp, work/mnt, work/fw, work/state   temporary: removed when a build ends well; kept after a failure, so the next run can continue
# Nothing is written to /tmp, /mnt, /var/cache or your home folder.

D4G_HERE=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
WORK=${DEBIAN4GOYA_WORK:-$D4G_HERE/work}
CACHE=$WORK/cache; TMPD=$WORK/tmp; MNTD=$WORK/mnt; STATE=$WORK/state; FWD=$WORK/fw; LOGD=$WORK/log
mkdir -p "$CACHE" "$TMPD" "$MNTD" "$STATE" "$FWD" "$LOGD"
export DEBIAN4GOYA_WORK=$WORK TMPDIR=$TMPD

# ---- steps that were finished (a failed build continues after the last one)
step_done() { [ -e "$STATE/$1.done" ]; }
step_mark() { : > "$STATE/$1.done"; echo "$1" >> "$STATE/order"; }
step_last() { tail -n 1 "$STATE/order" 2>/dev/null || true; }
step_reset() { rm -f "$STATE"/*.done "$STATE/order" "$STATE/run.env"; }

# ---- the TouchWiz Next sources (a separate repository: the desktop environment; this tool only builds the system around it)
#   TOUCHWIZ_NEXT_SRC=/path        a folder you already have (a git clone, or an unpacked release)
#   ../touchwiz-next               next to this tool's folder
#   otherwise                      TOUCHWIZ_NEXT_REPO (default below) is cloned into work/cache/touchwiz-next and kept up to date
D4G_TW_REPO=${TOUCHWIZ_NEXT_REPO:-https://github.com/as999X/touchwiz-next}
find_touchwiz() {
	if [ -n "${D4G_TW_SRC:-}" ] && [ -f "$D4G_TW_SRC/meson.build" ]; then echo "$D4G_TW_SRC"; return 0; fi   # the caller already chose
	if [ -n "${TOUCHWIZ_NEXT_SRC:-}" ]; then
		[ -f "$TOUCHWIZ_NEXT_SRC/meson.build" ] || { echo "TOUCHWIZ_NEXT_SRC=$TOUCHWIZ_NEXT_SRC has no meson.build" >&2; return 1; }
		readlink -f "$TOUCHWIZ_NEXT_SRC"; return 0
	fi
	if [ -f "$D4G_HERE/../touchwiz-next/meson.build" ]; then readlink -f "$D4G_HERE/../touchwiz-next"; return 0; fi
	command -v git >/dev/null || { echo "git is needed to download TouchWiz Next (sudo dnf install git)" >&2; return 1; }
	local d=$CACHE/touchwiz-next
	if [ -d "$d/.git" ]; then
		git -C "$d" fetch -q --depth 1 origin >&2 2>/dev/null && git -C "$d" reset -q --hard FETCH_HEAD >&2 2>/dev/null \
			|| echo "    (could not update TouchWiz Next from $D4G_TW_REPO: the copy from before is used)" >&2
	else
		rm -rf "$d"; echo "    downloading TouchWiz Next from $D4G_TW_REPO" >&2
		git clone -q --depth 1 "$D4G_TW_REPO" "$d" >&2 || { rm -rf "$d"; echo "could not download $D4G_TW_REPO (network? or give TOUCHWIZ_NEXT_SRC=/path)" >&2; return 1; }
	fi
	[ -f "$d/meson.build" ] || { echo "$D4G_TW_REPO has no meson.build" >&2; return 1; }
	echo "$d"
}

# ---- the goya-system sources (alpha6d: a separate public repository: what makes Debian run on the SM-T110 -
# firmware, GPU/display, touch, memory, camera, the fixes file, the session/login glue). Same rules as above:
#   GOYA_SYSTEM_SRC=/path  |  ../goya-system  |  GOYA_SYSTEM_REPO (default below) cloned into work/cache/goya-system
D4G_GS_REPO=${GOYA_SYSTEM_REPO:-https://github.com/as999X/goya-system}
find_goya_system() {
	if [ -n "${D4G_GS_SRC:-}" ] && [ -f "$D4G_GS_SRC/system/tabwiz-fixes" ]; then echo "$D4G_GS_SRC"; return 0; fi
	if [ -n "${GOYA_SYSTEM_SRC:-}" ]; then
		[ -f "$GOYA_SYSTEM_SRC/system/tabwiz-fixes" ] || { echo "GOYA_SYSTEM_SRC=$GOYA_SYSTEM_SRC is not goya-system" >&2; return 1; }
		readlink -f "$GOYA_SYSTEM_SRC"; return 0
	fi
	if [ -f "$D4G_HERE/../goya-system/system/tabwiz-fixes" ]; then readlink -f "$D4G_HERE/../goya-system"; return 0; fi
	command -v git >/dev/null || { echo "git is needed to download goya-system (sudo dnf install git)" >&2; return 1; }
	local d=$CACHE/goya-system
	if [ -d "$d/.git" ]; then
		git -C "$d" fetch -q --depth 1 origin >&2 2>/dev/null && git -C "$d" reset -q --hard FETCH_HEAD >&2 2>/dev/null \
			|| echo "    (could not update goya-system from $D4G_GS_REPO: the copy from before is used)" >&2
	else
		rm -rf "$d"; echo "    downloading goya-system from $D4G_GS_REPO" >&2
		git clone -q --depth 1 "$D4G_GS_REPO" "$d" >&2 || { rm -rf "$d"; echo "could not download $D4G_GS_REPO (network? or give GOYA_SYSTEM_SRC=/path)" >&2; return 1; }
	fi
	[ -f "$d/system/tabwiz-fixes" ] || { echo "$D4G_GS_REPO is not goya-system" >&2; return 1; }
	echo "$d"
}

# ---- cleaning: only when nothing under work/ is still mounted (rm -rf through a mount would reach the card)
d4g_mounted() { grep -q " $WORK/" /proc/self/mountinfo 2>/dev/null; }
d4g_clean_temp() {
	if d4g_mounted; then echo "    (something under $WORK is still mounted: the temporary files are kept)"; return 0; fi
	rm -rf "$TMPD" "$MNTD" "$FWD" "$STATE" "$LOGD"; mkdir -p "$TMPD" "$MNTD" "$STATE" "$FWD" "$LOGD"
	rmdir "$TMPD" "$MNTD" "$FWD" "$STATE" "$LOGD" 2>/dev/null || true
	[ -n "${SUDO_USER:-}" ] && chown -R "$SUDO_USER": "$WORK" 2>/dev/null || true
}
d4g_clean_all() {
	if d4g_mounted; then echo "something under $WORK is still mounted: unmount it first (findmnt -R $WORK)"; return 1; fi
	rm -rf "$WORK"; echo "removed $WORK"
}
