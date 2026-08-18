#!/bin/bash
set -e  # exit on any unexpected error

# ==========================
# Configuration
# ==========================
# Video to play. Just the file name if it sits next to this script, or a full
# path starting with / if it lives somewhere else.
VIDEO_FILE="myvideo.mp4"
PIPE_FILE="/tmp/video.pipe"

# A bare file name is taken as being next to this script, so renaming the
# folder cannot break it
case "$VIDEO_FILE" in
    /*) ;;
    *) VIDEO_FILE="$(cd "$(dirname "$0")" && pwd)/$VIDEO_FILE" ;;
esac

# Sound device to use
AUDIO_DEVICE="plughw:CARD=Headphones,DEV=0"    # the 3.5mm headphone jack
#AUDIO_DEVICE="plughw:CARD=vc4hdmi,DEV=0"      # the HDMI cable

# How loud, on the same scale as the desktop volume slider.
# 1.0 is NOT the loudest clean setting: on this card it is +4 dB, which clips
# anything mastered near full scale. 0.85 is about unity; 0.83 leaves a little
# room for peaks that land between samples.
VOLUME="0.83"

# ==========================
# Do not start if a graphical session is active
# If the machine has a graphical target active, or a display manager (lightdm/gdm3/sddm),
# or X/Wayland processes are present, exit 0 (intentional success).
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
# Check video exists
# ==========================
if [ ! -f "$VIDEO_FILE" ]; then
    echo "[KIOSK] ERROR: Video file not found: $VIDEO_FILE" >&2
    exit 1
fi

echo "[KIOSK] Starting kiosk video script..."
echo "[KIOSK] Using video file: $VIDEO_FILE"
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
# Cleanup old pipe
# ==========================
if [ -e "$PIPE_FILE" ]; then
    echo "[KIOSK] Removing old pipe..."
    rm -f "$PIPE_FILE"
fi
echo "[KIOSK] Creating new named pipe..."
mkfifo "$PIPE_FILE"

# Hold the pipe open for as long as this script runs, and never read from it.
# A pipe dies as soon as its last reader closes, taking ffmpeg with it. VLC
# opens the file once to read its details, closes it, then opens it again to
# play, and that gap is enough to kill ffmpeg. Nothing is read here, so the
# player still gets every byte.
exec 3<> "$PIPE_FILE"

# ==========================
# Kill previous instances
# ==========================
echo "[KIOSK] Killing any leftover VLC or ffmpeg processes..."
pkill -9 ffmpeg 2>/dev/null || true
pkill -9 vlc 2>/dev/null || true

# ==========================
# Launch ffmpeg streaming into the pipe
# ==========================
echo "[KIOSK] Launching ffmpeg..."
ffmpeg -y -stream_loop -1 -re -i "$VIDEO_FILE" -c copy -f mpegts "$PIPE_FILE" &

# Give ffmpeg a moment to start
sleep 4

# ==========================
# Launch VLC reading the pipe
# ==========================
echo "[KIOSK] Launching VLC..."
# --no-auto-preparse stops VLC opening the pipe first just to read its details.
# --aout=alsa because VLC otherwise tries PulseAudio, which a service cannot
# reach without a desktop session, and then plays silently.
cvlc --fullscreen --no-video-title-show --no-auto-preparse \
     --aout=alsa --alsa-audio-device="$AUDIO_DEVICE" "$PIPE_FILE"