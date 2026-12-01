#!/usr/bin/env bash
# Run inside ubuntu:22.04 (the Connect IQ simulator needs libwebkit2gtk-4.0).
# Usage: screenshot.sh SDK_BIN PRG DEVICE OUT.png
set -u
sdkbin=$1 prg=$2 device=$3 out=$4
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -y -qq tzdata xvfb imagemagick libwebkit2gtk-4.0-37 libsecret-1-0 libusb-1.0-0 \
  libgtk-3-0 openjdk-17-jre-headless >/dev/null 2>&1
echo "--- missing libraries:"
ldd "$sdkbin/simulator" 2>&1 | grep -i "not found" || echo none
Xvfb :99 -screen 0 1280x1024x24 >/dev/null 2>&1 &
export DISPLAY=:99
sleep 2
"$sdkbin/simulator" > /tmp/sim.log 2>&1 &
sleep 15
"$sdkbin/monkeydo" "$prg" "$device" > /tmp/monkeydo.log 2>&1 &
sleep 25
import -window root "$out"
# CROP=WxH+X+Y: also save just the round display (outside the circle blacked out).
if [ -n "${CROP:-}" ]; then
  size=${CROP%%x*}
  convert "$out" -crop "$CROP" +repage \
    \( -size "${size}x${size}" xc:black -fill white \
       -draw "circle $((size/2)),$((size/2)) $((size/2)),1" \) \
    -compose multiply -composite "${out%.png}-screen.png"
fill white -draw "circle %[fx:w/2],%[fx:h/2] %[fx:w/2],0" \) \
    -alpha off -compose copy_opacity -composite "${out%.png}-screen.png"
fi
echo "--- simulator log:"; grep -v "Debug: Adding duplicate" /tmp/sim.log | tail -40
echo "--- monkeydo log:"; tail -15 /tmp/monkeydo.log
