#!/bin/bash
set -u  # error on undefined variables

# ==========================
# Configuration
# ==========================
# off      play in name order, then start again
# shuffle  play each video once in a random order, then reshuffle
# random   a fresh independent pick each time, so a video can repeat and
#          others may wait a while
RANDOM_MODE="off"

# In random mode, how many picks to line up. Each is drawn independently, so a
# video can come up twice running. The sequence repeats after this many videos.
RANDOM_BATCH=1000

# Sound device to use
AUDIO_DEVICE="plughw:CARD=Headphones,DEV=0"    # the 3.5mm headphone jack
#AUDIO_DEVICE="plughw:CARD=vc4hdmi,DEV=0"      # the HDMI cable

# How loud, on the same scale as the desktop volume slider.
# 1.0 is NOT the loudest clean setting: on this card it is +4 dB, which clips
# anything mastered near full scale. 0.85 is about unity; 0.83 leaves a little
# room for peaks that land between samples.
VOLUME="0.83"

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
# Through WirePlumber, which owns the mixer and would overwrite amixer.
# Keep asking: at boot it may not have found the card yet.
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
# Build the running order
# Any extension, so .m2ts is not missed. Hidden files skipped, keeping .gitkeep out.
# ==========================
list_videos() {
    find "$VIDEO_FOLDER" -maxdepth 1 -type f ! -name '.*' 2>/dev/null | sort
}

# Changes when a video is added, removed or renamed
folder_signature() {
    list_videos | md5sum
}

build_playlist() {
    local files
    files=$(list_videos)
    : > "$PLAYLIST_FILE"
    [ -z "$files" ] && return 0
    # shuf -r draws with replacement, so each pick is independent
    if [ "$RANDOM_MODE" = "random" ]; then
        printf '%s\n' "$files" | shuf -r -n "$RANDOM_BATCH" > "$PLAYLIST_FILE"
    else
        printf '%s\n' "$files" > "$PLAYLIST_FILE"
    fi
}

# ==========================
# Play, forever
# One VLC, looping the whole list, so it never exits and the picture never
# blinks. Only a change to the videos folder restarts it.
# ==========================
while true; do
    build_playlist
    count=$(wc -l < "$PLAYLIST_FILE")

    if [ "$count" -eq 0 ]; then
        echo "[KIOSK] No videos in $VIDEO_FOLDER, waiting..." >&2
        sleep 10
        continue
    fi

    # only shuffle needs VLC's own shuffling; random is already random in the file
    order=""
    [ "$RANDOM_MODE" = "shuffle" ] && order="--random"

    echo "[KIOSK] Launching VLC on $count entries ($RANDOM_MODE)..."
    started=$SECONDS
    signature=$(folder_signature)

    # shellcheck disable=SC2086
    cvlc --fullscreen --no-video-title-show --no-osd \
        --loop $order \
        --aout=alsa --alsa-audio-device="$AUDIO_DEVICE" \
        "$PLAYLIST_FILE" < /dev/null &
    vlc_pid=$!

    # Wait out VLC's life, watching only for folder changes
    while kill -0 "$vlc_pid" 2>/dev/null; do
        sleep 5
        if [ "$(folder_signature)" != "$signature" ]; then
            echo "[KIOSK] Videos folder changed; rebuilding the running order."
            kill "$vlc_pid" 2>/dev/null || true
            break
        fi
    done
    wait "$vlc_pid" 2>/dev/null || true

    # VLC loops, so a quick exit means nothing would play
    if [ $((SECONDS - started)) -lt 5 ]; then
        echo "[KIOSK] Nothing would play, waiting before trying again..." >&2
        sleep 10
    fi
done
