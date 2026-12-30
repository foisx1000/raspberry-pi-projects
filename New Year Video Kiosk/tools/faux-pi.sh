#!/usr/bin/env bash
# Fake Raspberry Pi, to try the kiosk in a GitHub Codespace without a Pi.
# The screen is shown in the browser, on port 6080, and the web page on 8080.
#
# Run from the root of the repository:
#   bash "New Year Video Kiosk/tools/faux-pi.sh"
#
# Your own videos go in test-videos/Loop and test-videos/Countdown.
# Where there are none, made-up videos are used instead.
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
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq vlc netcat-openbsd ffmpeg fonts-dejavu-core xvfb x11vnc novnc websockify python3 >/dev/null

echo "2/4 Preparing the videos..."
# Stop the previous run before touching its videos.
pkill -f new-year-kiosk.sh || true
pkill -f web-page.py || true
pkill -x vlc || true
sleep 1
sudo mkdir -p /home/pi/Videos/Loop /home/pi/Videos/Countdown
sudo chown -R "$(id -un)" /home/pi
# These two folders hold only links and made-up videos, never your own files.
rm -f /home/pi/Videos/Loop/* /home/pi/Videos/Countdown/*

# The same kinds of video as the kiosk, with small or capital letters.
shopt -s nullglob nocaseglob
own_loop=("$kiosk_dir"/test-videos/Loop/*.{mp4,mkv,webm,mov,avi,mpg,mpeg,m4v})
own_countdown=("$kiosk_dir"/test-videos/Countdown/*.{mp4,mkv,webm,mov,avi,mpg,mpeg,m4v})

if (( ${#own_loop[@]} )); then
    for video in "${own_loop[@]}"; do
        ln -s "$video" /home/pi/Videos/Loop/
    done
else
    n=0
    for colour in navy darkgreen maroon; do
        n=$((n+1))
        ffmpeg -y -loglevel error -f lavfi -i "color=c=$colour:s=1280x720:d=15:r=25" \
            -vf "drawtext=fontfile=$font:text='VIDEO $n - %{eif\:t\:d} s':fontsize=80:fontcolor=white:x=(w-tw)/2:y=h*0.75" \
            -pix_fmt yuv420p "/home/pi/Videos/Loop/video$n.mp4"
    done
fi

if (( ${#own_countdown[@]} )); then
    ln -s "${own_countdown[0]}" /home/pi/Videos/Countdown/Countdown_and_fireworks.mp4
else
    # Counts down for 60 seconds, then shows the new year message for 10.
    ffmpeg -y -loglevel error -f lavfi -i "color=c=black:s=1280x720:d=70:r=25" \
        -vf "drawtext=fontfile=$font:text='%{eif\:ceil(60-t)\:d}':fontsize=200:fontcolor=white:x=(w-tw)/2:y=h*0.6:enable='lt(t,60)',drawtext=fontfile=$font:text='BONNE ANNEE':fontsize=120:fontcolor=gold:x=(w-tw)/2:y=h*0.7:enable='gte(t,60)'" \
        -pix_fmt yuv420p /home/pi/Videos/Countdown/Countdown_and_fireworks.mp4
fi

echo "3/4 Starting the virtual screen..."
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
# A Codespace runs on UTC: give the kiosk eastern time, like the real one.
DISPLAY=:1 TZ=America/Toronto nohup bash new-year-kiosk.sh >/dev/null 2>&1 &
sleep 5
cat /home/pi/vlc_kiosk.log

echo
if (( ${#own_loop[@]} + ${#own_countdown[@]} )); then
    echo "Your videos:"
else
    echo "None of your own videos found, so these are made-up ones."
fi
for video in "${own_loop[@]}" "${own_countdown[@]}"; do
    codec=$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of default=nw=1:nk=1 "$video" | head -n 1)
    width=$(ffprobe -v error -select_streams v:0 -show_entries stream=width -of default=nw=1:nk=1 "$video" | head -n 1)
    height=$(ffprobe -v error -select_streams v:0 -show_entries stream=height -of default=nw=1:nk=1 "$video" | head -n 1)
    fps=$(ffprobe -v error -select_streams v:0 -show_entries stream=avg_frame_rate -of default=nw=1:nk=1 "$video" | awk -F/ 'NR==1 { printf "%.0f", ($2 > 0 ? $1 / $2 : $1) }')
    seconds=$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$video" | awk '{ printf "%.1f", $1 }')
    # A Pi Zero plays H.264 up to 1920x1080 at 30 frames a second, no more.
    note=""
    if [[ "$codec" != h264 ]] || (( width > 1920 || height > 1080 || fps > 30 )); then
        note="  <-- TOO HEAVY for a Pi Zero"
    fi
    folder=$(basename -- "$(dirname -- "$video")")
    echo "  $folder/${video##*/}: $seconds s, ${width}x$height, $codec, $fps fps$note"
done

echo
echo "READY. The screen of the fake Pi:"
echo "https://$CODESPACE_NAME-6080.$GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN/vnc.html?autoconnect=true&resize=scale"
echo
echo "The web page with the buttons (port 8080, http://localhost:8080):"
echo "https://$CODESPACE_NAME-8080.$GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN/"
