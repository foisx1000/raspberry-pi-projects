#!/usr/bin/env bash
# Fake Raspberry Pi, to try the kiosk in a GitHub Codespace without a Pi.
# The screen is shown in the browser, on port 6080.
#
# Run from the root of the repository:
#   bash "New Year Video Kiosk/tools/faux-pi.sh"
set -e

# Codespace only: this replaces systemctl, which would break a real Pi.
if [[ "${CODESPACES:-}" != "true" ]]; then
    echo "This script only runs in a GitHub Codespace. Never run it on a real Pi." >&2
    exit 1
fi

# Keep the installers and ffmpeg from waiting on the keyboard.
exec </dev/null

kiosk_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
font=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf

echo "1/4 Installing (a few minutes the first time)..."
sudo apt-get update -qq || true
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq vlc netcat-openbsd ffmpeg fonts-dejavu-core xvfb x11vnc novnc websockify >/dev/null

echo "2/4 Making test videos..."
sudo mkdir -p /home/pi/Videos/Loop /home/pi/Videos/Countdown
sudo chown -R "$(id -un)" /home/pi
n=0
for colour in navy darkgreen maroon; do
    n=$((n+1))
    ffmpeg -y -loglevel error -f lavfi -i "color=c=$colour:s=1280x720:d=15:r=25" \
        -vf "drawtext=fontfile=$font:text='VIDEO $n - %{eif\:t\:d} s':fontsize=80:fontcolor=white:x=(w-tw)/2:y=h*0.75" \
        -pix_fmt yuv420p "/home/pi/Videos/Loop/video$n.mp4"
done
# Counts down for 60 seconds, then shows the new year message for 10.
ffmpeg -y -loglevel error -f lavfi -i "color=c=black:s=1280x720:d=70:r=25" \
    -vf "drawtext=fontfile=$font:text='%{eif\:ceil(60-t)\:d}':fontsize=200:fontcolor=white:x=(w-tw)/2:y=h*0.6:enable='lt(t,60)',drawtext=fontfile=$font:text='BONNE ANNEE':fontsize=120:fontcolor=gold:x=(w-tw)/2:y=h*0.7:enable='gte(t,60)'" \
    -pix_fmt yuv420p /home/pi/Videos/Countdown/Countdown_and_fireworks.mp4

echo "3/4 Starting the virtual screen..."
pkill -f new-year-kiosk.sh || true
pkill -x vlc || true
pkill -x Xvfb || true
pkill -x x11vnc || true
pkill -f websockify || true
sleep 1
nohup Xvfb :1 -screen 0 1280x720x24 >/tmp/ecran.log 2>&1 &
sleep 2
x11vnc -display :1 -forever -shared -nopw -localhost -rfbport 5900 -bg -quiet >/tmp/vnc.log 2>&1
nohup websockify --web /usr/share/novnc 6080 localhost:5900 >/tmp/web.log 2>&1 &

echo "4/4 Starting the kiosk..."
# Fake systemctl, so that manage.sh text / skip / countdown work here too.
printf '#!/bin/sh\nexit 0\n' | sudo tee /usr/local/bin/systemctl >/dev/null
sudo chmod +x /usr/local/bin/systemctl
cd "$kiosk_dir"
DISPLAY=:1 nohup bash new-year-kiosk.sh >/dev/null 2>&1 &
sleep 5
cat /home/pi/vlc_kiosk.log
echo
echo "READY. Open this address:"
echo "https://$CODESPACE_NAME-6080.$GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN/vnc.html?autoconnect=true&resize=scale"
