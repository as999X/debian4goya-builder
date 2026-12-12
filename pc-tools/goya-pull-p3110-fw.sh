#!/bin/bash
# Extract from the P3110 firmware zip only what Goya needs (resource APKs, fonts, UI sounds, boot animation)
# and split it into 25 MB parts that can be uploaded to the chat.
# usage: bash goya-pull-p3110-fw.sh "/home/ameen/Downloads/MOT-P3110XWBLH3-20120912--[www.SamSony.net--.zip"
set -e
Z="$1"
[ -f "$Z" ] || { echo "usage: bash $0 <firmware.zip>"; exit 1; }
for t in unzip tar zip simg2img file; do command -v $t >/dev/null || { echo "missing $t  ->  sudo dnf install unzip tar zip android-tools file"; exit 1; }; done
W="$HOME/p3110-work"; rm -rf "$W"; mkdir -p "$W/sel" "$W/mnt"; cd "$W"
echo "== unzip"; unzip -q -o "$Z" -d fw
T=$(find fw -iname "*.tar.md5" -o -iname "*.tar" | head -1)
[ -n "$T" ] || { echo "no .tar.md5 inside the zip"; ls -R fw | head; exit 1; }
echo "== tar: $T"; tar -xf "$T" -C fw
IMG=$(find fw -iname "system.img*" | head -1)
[ -n "$IMG" ] || { echo "no system.img in $T"; exit 1; }
if file "$IMG" | grep -qi "sparse"; then echo "== simg2img"; simg2img "$IMG" system.raw; else mv "$IMG" system.raw; fi
echo "== mount (sudo)"; sudo mount -o loop,ro system.raw mnt
mkdir -p sel/app sel/framework sel/fonts sel/media
# every app under 25 MB (pictures and layouts live in the APKs), the framework resources, fonts, UI sounds
find mnt/app -name "*.apk" -size -25M -exec cp {} sel/app/ \;
cp mnt/framework/*-res.apk sel/framework/ 2>/dev/null || true
cp -r mnt/fonts/. sel/fonts/
cp -r mnt/media/audio sel/media/ 2>/dev/null || true
cp mnt/media/*.zip sel/media/ 2>/dev/null || true
cp mnt/build.prop sel/ 2>/dev/null || true
sudo umount mnt
cd sel && zip -q -r -s 25m "$HOME/p3110sel.zip" . && cd ..
rm -rf fw system.raw
ls -la "$HOME"/p3110sel.z*
echo "Upload every p3110sel.z* file from your home folder to the chat."
