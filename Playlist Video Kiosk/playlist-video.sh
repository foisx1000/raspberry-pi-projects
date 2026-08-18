#!/bin/bash
set -u  # error on undefined variables

# ==========================
# Configuration
# ==========================
# off      play in name order, then start again
# random   pick one at random each time, so a video can repeat
# shuffle  shuffle the folder, play each once, then shuffle again
RANDOM_MODE="off"

# Sound device to use
AUDIO_DEVICE="plughw:CARD=Headphones,DEV=0"    # the 3.5mm headphone jack
#AUDIO_DEVICE="plughw:CARD=vc4hdmi,DEV=0"      # the HDMI cable

# How loud, on the same scale as the desktop volume slider.
# 1.0 is NOT the loudest clean setting: on this card it is +4 dB, which clips
# anything mastered near full scale. 0.85 is about unity; 0.83 leaves a little
# room for peaks that land between samples.
VOLUME="0.83"

# How many videos random mode lines up before picking again
RANDOM_BATCH=50

VIDEO_FOLDER="$(cd "$(dirname "$0")" && pwd)/videos"
PLAYLIST_FILE="/tmp/playlist-video.m3u"

# ==========================
# Do not start if a graphical session is active
# The desktop owns the screen, so this service would have nothing to draw into.
# ==========================
echo "[KIOSK] startup: checking environment..."
if systemctl is-active --quiet graphical.target \
   || systemctl is-active --quiet lightdm.service \
   || systemctl is-active --quiet gdm.service \
   || systemctl is-active --quiet gdm3.service \
   || systemctl is-active --quiet sddm.service \
   || pgrep -x Xorg >/dev/null 2>&1 \
   || pgrep -x Xwayland >/dev/null 2>&1 \
   || pgrep -x wayland >/dev/null 2>&1; then
    echo "[KIOSK] Graphical session detected (desktop). Exiting without starting." >&2
    exit 0
fi

# ==========================
# Check videos folder exists
# ==========================
if [ ! -d "$VIDEO_FOLDER" ]; then
    echo "[KIOSK] ERROR: Videos folder not found: $VIDEO_FOLDER" >&2
    exit 1
fi

echo "[KIOSK] Starting playlist video script..."
echo "[KIOSK] Using videos folder: $VIDEO_FOLDER"
echo "[KIOSK] Random mode: $RANDOM_MODE"
echo "[KIOSK] Sound to: $AUDIO_DEVICE"

# ==========================
# Set volume
# At boot this can run before WirePlumber has found the sound card, so keep
# asking for a few seconds rather than giving up at once.
# ==========================
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
VOLUME_SET=no
for _ in $(seq 1 20); do
    if wpctl set-volume @DEFAULT_AUDIO_SINK@ "$VOLUME" >/dev/null 2>&1; then
        VOLUME_SET=yes
        break
    fi
    sleep 1
done
if [ "$VOLUME_SET" = yes ]; then
    echo "[KIOSK] Volume set to $VOLUME"
else
    echo "[KIOSK] WARNING: WirePlumber never answered; volume left as it was." >&2
    echo "[KIOSK] Check with: wpctl status" >&2
fi

# ==========================
# Kill previous instances
# ==========================
echo "[KIOSK] Killing any leftover VLC processes..."
pkill -9 vlc 2>/dev/null || true

# ==========================
# Build the playlist for one pass
# Every file is used whatever its extension, so formats like .m2ts are not
# missed. Hidden files are skipped, which keeps .gitkeep out.
# ==========================
build_playlist() {
    local files
    files=$(find "$VIDEO_FOLDER" -maxdepth 1 -type f ! -name '.*' 2>/dev/null)
    if [ -z "$files" ]; then
        : > "$PLAYLIST_FILE"
        return 0
    fi
    case "$RANDOM_MODE" in
        # shuf -r draws with replacement, so a video can repeat
        random) printf '%s\n' "$files" | shuf -r -n "$RANDOM_BATCH" > "$PLAYLIST_FILE" ;;
        shuffle) printf '%s\n' "$files" | shuf > "$PLAYLIST_FILE" ;;
        *) printf '%s\n' "$files" | sort > "$PLAYLIST_FILE" ;;
    esac
}

# ==========================
# Launch VLC on the playlist, forever
# One VLC for the whole list, so the picture does not blink between videos.
# The list is rebuilt each pass, picking up added or removed videos.
# ==========================
while true; do
    started=$SECONDS
    build_playlist
    count=$(wc -l < "$PLAYLIST_FILE")

    if [ "$count" -eq 0 ]; then
        echo "[KIOSK] No videos in $VIDEO_FOLDER, waiting..." >&2
        sleep 10
        continue
    fi

    echo "[KIOSK] Launching VLC on $count videos..."
    cvlc --fullscreen --no-video-title-show --no-osd \
         --aout=alsa --alsa-audio-device="$AUDIO_DEVICE" \
         --play-and-exit "$PLAYLIST_FILE" < /dev/null || true

    # A whole pass in no time means nothing on the list plays
    if [ $((SECONDS - started)) -lt 5 ]; then
        echo "[KIOSK] Nothing would play, waiting before trying again..." >&2
        sleep 10
    fi
done
