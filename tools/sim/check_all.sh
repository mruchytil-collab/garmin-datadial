#!/usr/bin/env bash
# Run inside ubuntu:22.04. Loads each prg in bin/devices/<device>.prg into one simulator
# session, saves a screenshot per device, and a contact sheet bin/devices/all.png.
# Usage: check_all.sh SDK_BIN
set -u
sdkbin=$1
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -y -qq tzdata xvfb imagemagick libwebkit2gtk-4.0-37 libsecret-1-0 libusb-1.0-0 \
  libgtk-3-0 openjdk-17-jre-headless fonts-dejavu-core >/dev/null 2>&1
Xvfb :99 -screen 0 1600x1400x24 >/dev/null 2>&1 &
export DISPLAY=:99
sleep 2
"$sdkbin/simulator" > /tmp/sim.log 2>&1 &
sleep 15
for prg in bin/devices/*.prg; do
  dev=$(basename "$prg" .prg)
  timeout 60 "$sdkbin/monkeydo" "$prg" "$dev" > "bin/devices/$dev.log" 2>&1 &
  sleep 22
  import -window root "bin/devices/$dev-raw.png"
  # The simulator window sits on a black root window: trim the black away.
  convert "bin/devices/$dev-raw.png" -trim +repage -resize 400x400\> \
    -gravity south -background white -splice 0x22 -pointsize 18 -annotate +0+2 "$dev" "bin/devices/$dev.png"
  rm -f "bin/devices/$dev-raw.png"
  if grep -q "Encountered an app crash\|Error:" "bin/devices/$dev.log"; then echo "CRASH on $dev:"; cat "bin/devices/$dev.log"; fi
done
montage bin/devices/*.png -tile 5x -geometry +6+6 -background '#333' bin/devices/all.png
echo "done: $(ls bin/devices/*.prg | wc -l) devices"
