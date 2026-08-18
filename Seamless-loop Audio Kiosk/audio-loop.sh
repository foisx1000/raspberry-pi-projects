#!/bin/bash
set -e  # exit on any unexpected error

# ==========================
# Configuration
# ==========================
# Audio to play. Just the file name if it sits next to this script, or a full
# path starting with / if it lives somewhere else.
#
# Use FLAC or WAV. MP3 and AAC carry padding at both ends of the file, which
# you hear as a click on every loop, and copying the file cannot remove it.
AUDIO_FILE="mysound.flac"
PIPE_FILE="/tmp/audio.pipe"

# Sound device to use
AUDIO_DEVICE="plughw:CARD=Headphones,DEV=0"    # the 3.5mm headphone jack
#AUDIO_DEVICE="plughw:CARD=vc4hdmi,DEV=0"      # the HDMI cable

# How loud, on the same scale as the desktop volume slider.
# 1.0 is NOT the loudest clean setting: on this card it is +4 dB, which clips
# anything mastered near full scale. 0.85 is about unity; 0.83 leaves a little
# room for peaks that land between samples.
VOLUME="0.83"

# A bare file name is taken as being next to this script, so renaming the
# folder cannot break it
case "$AUDIO_FILE" in
    /*) ;;
    *) AUDIO_FILE="$(cd "$(dirname "$0")" && pwd)/$AUDIO_FILE" ;;
esac

# ==========================
# Check the file exists
# ==========================
if [ ! -f "$AUDIO_FILE" ]; then
    echo "[AUDIO] ERROR: Audio file not found: $AUDIO_FILE" >&2
    exit 1
fi

echo "[AUDIO] Starting audio loop script..."
echo "[AUDIO] Using audio file: $AUDIO_FILE"
echo "[AUDIO] Sound to: $AUDIO_DEVICE"

# ==========================
# Warn about codecs that click
# The loop point is only silent if the file has no padding at its ends. FLAC,
# WAV and Opus have none. MP3, AAC and the like always do.
# ==========================
CODEC=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name \
    -of csv=p=0 "$AUDIO_FILE" 2>/dev/null | tr -d '\r,')
case "$CODEC" in
    flac | opus | pcm_*) ;;
    "")
        echo "[AUDIO] WARNING: no audio track found in the file" >&2
        ;;
    *)
        echo "[AUDIO] WARNING: the file is $CODEC, which carries padding at both" >&2
        echo "[AUDIO] ends and will click on every loop. Convert it to FLAC:" >&2
        echo "[AUDIO]   ffmpeg -i in.$CODEC -c:a flac out.flac" >&2
        ;;
esac

# ==========================
# Set volume
# Through WirePlumber, not amixer. WirePlumber owns the mixer on this OS: it
# saves whatever it is told and restores it at every boot, so setting it here
# sticks. Setting the hardware directly with amixer only holds until
# WirePlumber restores its own remembered level over the top, which it does a
# few seconds into every boot.
# ==========================
# At boot this script can start before WirePlumber has finished finding the
# sound card, so keep asking for a few seconds rather than giving up at once.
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
    echo "[AUDIO] Volume set to $VOLUME"
else
    echo "[AUDIO] WARNING: WirePlumber never answered; volume left as it was." >&2
    echo "[AUDIO] Check with: wpctl status" >&2
fi

# ==========================
# Cleanup old pipe
# ==========================
if [ -e "$PIPE_FILE" ]; then
    echo "[AUDIO] Removing old pipe..."
    rm -f "$PIPE_FILE"
fi
echo "[AUDIO] Creating new named pipe..."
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
echo "[AUDIO] Killing any leftover VLC or ffmpeg processes..."
pkill -9 -f "ffmpeg.*$PIPE_FILE" 2>/dev/null || true
pkill -9 -f "vlc.*$PIPE_FILE" 2>/dev/null || true

# ==========================
# Launch ffmpeg streaming into the pipe
# One endless stream, so the player never reaches the end of the file and never
# seeks back. Told to loop the file itself, VLC leaves about 220 ms of silence
# at every loop, which is plainly audible.
#
# Matroska because it can carry FLAC, which mpegts cannot. -live 1 stops the
# muxer trying to write an index it cannot seek back to.
# ==========================
echo "[AUDIO] Launching ffmpeg..."
ffmpeg -nostdin -y -stream_loop -1 -re -i "$AUDIO_FILE" \
    -c copy -f matroska -live 1 "$PIPE_FILE" < /dev/null &

# Give ffmpeg a moment to start
sleep 2

# ==========================
# Launch VLC reading the pipe
# --no-auto-preparse stops VLC opening the pipe first just to read its details.
# --no-video because there is nothing to show; this never touches the screen,
# so it runs happily alongside a video kiosk or a desktop.
# ==========================
echo "[AUDIO] Launching VLC..."
cvlc --no-video --no-auto-preparse \
     --aout=alsa --alsa-audio-device="$AUDIO_DEVICE" "$PIPE_FILE"
