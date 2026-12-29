#!/usr/bin/env bash
set -u
shopt -s nullglob nocaseglob # nocaseglob: also find .MP4 and .MOV

# --------- LOG EVERYTHING HERE ----------
LOG_FILE="/home/pi/vlc_kiosk.log"
: >"$LOG_FILE"          # truncate (clear) the log at startup
exec >>"$LOG_FILE" 2>&1 # then append everything to it

# --------- PATHS ----------
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

VIDEO_DIR="/home/pi/Videos/Loop"
COUNTDOWN_VIDEO="/home/pi/Videos/Countdown/Countdown_and_fireworks.mp4"

CONTROL_DIR="$SCRIPT_DIR/kiosk_controls"
mkdir -p "$CONTROL_DIR"

STATE_DIR="$HOME/.kiosk_state"
mkdir -p "$STATE_DIR"

# Countdown state prefix (no hard-coded string elsewhere)
COUNTDOWN_STATE_PREFIX="$STATE_DIR/countdown_played_"

# Clear ALL countdown state files on startup
rm -f "${COUNTDOWN_STATE_PREFIX}"* 2>/dev/null || true

PLAYLIST_FILE="$STATE_DIR/loop.m3u"
VLC_PID_FILE="$STATE_DIR/vlc.pid"

# Marquee file that VLC reads
MARQ_FILE="$STATE_DIR/marq.txt"
MARQ_BLANK=$'\u00A0'   # non-breaking space so it is never "empty"

# VLC RC interface (localhost only)
RC_HOST="127.0.0.1"
RC_PORT="4212"

# --------- COUNTDOWN SCHEDULE ----------
TRIGGER_MONTHDAY="1231"     # MMDD
TRIGGER_TIME="23:59:00"     # local time
POLL_INTERVAL="0.5"         # seconds

log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }

need_nc() {
  if ! command -v nc >/dev/null 2>&1; then
    log "ERROR: netcat (nc) not found. Install: sudo apt-get install -y netcat-openbsd"
    return 1
  fi
  return 0
}

# Atomic write so VLC never reads half-written content
write_marq() {
  local txt="$1"
  local tmp="$MARQ_FILE.$$"
  printf '%s\n' "$txt" > "$tmp"
  mv -f "$tmp" "$MARQ_FILE"
}

clear_marq() {
  write_marq "$MARQ_BLANK"
}

vlc_rc() {
  local cmd="$1"
  printf '%s\n' "$cmd" | nc -w 1 "$RC_HOST" "$RC_PORT" 2>/dev/null || true
}
vlc_rc_quiet() { vlc_rc "$1" >/dev/null 2>&1 || true; }
vlc_is_up() { nc -z -w 1 "$RC_HOST" "$RC_PORT" >/dev/null 2>&1; }

vlc_get_int() {
  vlc_rc "$1" | awk 'NR==1 { if (match($0, /-?[0-9]+/)) print substr($0, RSTART, RLENGTH) }'
}

build_playlist() {
  : > "$PLAYLIST_FILE"
  local f
  for f in "$VIDEO_DIR"/*.{mp4,mkv,webm,mov,avi,mpg,mpeg,m4v}; do
    [[ -f "$f" ]] && printf '%s\n' "$f" >> "$PLAYLIST_FILE"
  done
  if ! [[ -s "$PLAYLIST_FILE" ]]; then
    log "ERROR: Playlist is empty. Check VIDEO_DIR=$VIDEO_DIR"
    return 1
  fi
  return 0
}

should_trigger_countdown() {
  local md year statefile now target mm dd

  md="$(date +%m%d)"
  [[ "$md" == "$TRIGGER_MONTHDAY" ]] || return 1

  year="$(date +%Y)"
  statefile="${COUNTDOWN_STATE_PREFIX}${year}_${TRIGGER_MONTHDAY}_${TRIGGER_TIME//:/}"
  [[ -f "$statefile" ]] && return 1

  mm="${TRIGGER_MONTHDAY:0:2}"
  dd="${TRIGGER_MONTHDAY:2:2}"

  now="$(date +%s)"
  target="$(date -d "${year}-${mm}-${dd} ${TRIGGER_TIME}" +%s 2>/dev/null)" || return 1

  (( now >= target )) || return 1
  return 0
}

mark_countdown_played() {
  local year statefile
  year="$(date +%Y)"
  statefile="${COUNTDOWN_STATE_PREFIX}${year}_${TRIGGER_MONTHDAY}_${TRIGGER_TIME//:/}"
  touch "$statefile"
}

consume_file() { # usage: consume_file "skip"
  local f="$CONTROL_DIR/$1"
  if [[ -f "$f" ]]; then
    rm -f "$f"
    return 0
  fi
  return 1
}

# ---------- Text overlay ----------
TEXT_JOB_PID=""

fade_mask() {
  # keep every Nth character (deterministic, no random stuck letters)
  local s="$1" n="$2"
  awk -v n="$n" 'BEGIN{FS=""}
  {
    out=""
    for(i=1;i<=NF;i++){
      c=$i
      if(c==" ") out=out" "
      else if(n<=1 || (i % n)==0) out=out c
      else out=out" "
    }
    print out
  }' <<<"$s"
}

show_text_overlay() {
  local msg="$1"
  msg="$(printf '%s' "$msg" | tr -d '\r' | tr '\n' ' ' | sed 's/[[:space:]]\+/ /g; s/^ //; s/ $//')"
  msg="$(printf '%s' "$msg" | head -c 300)"

  if [[ -z "$msg" ]]; then
    clear_marq
    return 0
  fi

  # Cancel prior timer (avoid fighting)
  if [[ -n "${TEXT_JOB_PID:-}" ]] && kill -0 "$TEXT_JOB_PID" 2>/dev/null; then
    kill "$TEXT_JOB_PID" 2>/dev/null || true
    wait "$TEXT_JOB_PID" 2>/dev/null || true
  fi

  write_marq "$msg"

  (
    sleep 10
    write_marq "$(fade_mask "$msg" 2)"
    sleep 0.18
    write_marq "$(fade_mask "$msg" 4)"
    sleep 0.18
    write_marq "$(fade_mask "$msg" 8)"
    sleep 0.18
    clear_marq
  ) &
  TEXT_JOB_PID=$!
}

handle_text_control() {
  local f="$CONTROL_DIR/text"
  if [[ -f "$f" ]]; then
    local content
    content="$(cat "$f" 2>/dev/null || true)"
    rm -f "$f"
    log "Control: text"
    show_text_overlay "$content"
  fi
}

# ---------- Countdown cleanup helpers ----------
vlc_find_index_for_path() {
  local path="$1"
  vlc_rc "playlist" | awk -v p="$path" 'index($0, p) { if (match($0, /[0-9]+/)) { print substr($0, RSTART, RLENGTH); exit } }'
}

vlc_delete_all_occurrences() {
  local idx
  while true; do
    idx="$(vlc_find_index_for_path "$COUNTDOWN_VIDEO" || true)"
    [[ -n "${idx:-}" ]] || break
    vlc_rc_quiet "delete $idx"
  done
}

panic_stop() {
  log "PANIC STOP: requested via $CONTROL_DIR/stop"
  clear_marq
  vlc_rc_quiet "quit"

  if [[ -f "$VLC_PID_FILE" ]]; then
    local pid
    pid="$(cat "$VLC_PID_FILE" 2>/dev/null || true)"
    if [[ -n "${pid:-}" ]] && kill -0 "$pid" 2>/dev/null; then
      log "VLC still running; TERM pid=$pid"
      kill -TERM "$pid" 2>/dev/null || true
      for _ in {1..20}; do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
      done
      if kill -0 "$pid" 2>/dev/null; then
        log "VLC still running; KILL pid=$pid"
        kill -KILL "$pid" 2>/dev/null || true
      fi
    fi
    rm -f "$VLC_PID_FILE"
  fi

  log "Exiting script."
  exit 0
}

start_vlc_if_needed() {
  need_nc || return 1

  # Ensure marquee file exists before VLC starts reading it
  [[ -f "$MARQ_FILE" ]] || clear_marq

  if [[ -f "$VLC_PID_FILE" ]]; then
    local pid
    pid="$(cat "$VLC_PID_FILE" 2>/dev/null || true)"
    if [[ -n "${pid:-}" ]] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi

  build_playlist || return 1

  log "Starting persistent VLC instance (RC on $RC_HOST:$RC_PORT)"

  cvlc -I dummy \
    --extraintf rc --rc-host "${RC_HOST}:${RC_PORT}" --rc-fake-tty \
    --fullscreen --no-video-title-show --quiet \
    --random --loop \
    --sub-source=marq \
    --marq-file="$MARQ_FILE" --marq-refresh=200 \
    --marq-marquee=" " \
    --marq-position=0 --marq-size=48 --marq-opacity=255 \
    "$PLAYLIST_FILE" &

  echo $! > "$VLC_PID_FILE"

  for _ in {1..30}; do
    if vlc_is_up; then
      log "VLC RC is up."
      return 0
    fi
    sleep 0.1
  done

  log "ERROR: VLC RC did not come up on ${RC_HOST}:${RC_PORT}."
  return 1
}

# ---------- Countdown playback (no stop/clear to avoid console flash) ----------
IN_COUNTDOWN=0

play_countdown() {
  local mode="$1"  # "manual" or "auto"
  [[ -f "$COUNTDOWN_VIDEO" ]] || { log "ERROR: Countdown not found: $COUNTDOWN_VIDEO"; return 1; }

  vlc_delete_all_occurrences

  IN_COUNTDOWN=1
  log "Switching to countdown ($mode) via RC 'add' (no stop/clear)."
  vlc_rc_quiet "add $COUNTDOWN_VIDEO"
  vlc_rc_quiet "fullscreen on"

  # mark played ASAP in real window to prevent retrigger loops
  if [[ "$mode" == "auto" ]] || should_trigger_countdown; then
    mark_countdown_played
    log "Marked countdown as played for $(date +%Y)."
  fi

  local cd_len cur_len cur_time
  cd_len="$(vlc_get_int get_length)"; [[ -n "${cd_len:-}" ]] || cd_len="-1"

  while true; do
    if consume_file "stop"; then panic_stop; fi
    handle_text_control

    if consume_file "clear"; then
      log "Control: clear (marquee)"
      clear_marq
    fi

    if consume_file "skip"; then
      log "Control: skip (skipping countdown) -> next"
      vlc_rc_quiet "next"
      break
    fi

    cur_len="$(vlc_get_int get_length)"; [[ -n "${cur_len:-}" ]] || cur_len="-1"
    cur_time="$(vlc_get_int get_time)";   [[ -n "${cur_time:-}" ]] || cur_time="0"

    if [[ "$cur_time" -lt 3 ]] && [[ "$cur_len" != "$cd_len" ]]; then
      break
    fi
    if [[ "$cd_len" -gt 0 ]] && [[ "$cur_time" -ge $((cd_len - 1)) ]]; then
      break
    fi

    sleep "$POLL_INTERVAL"
  done

  sleep 0.2
  vlc_delete_all_occurrences
  IN_COUNTDOWN=0
  log "Countdown finished/aborted; VLC continues playlist."
}

# --------- MAIN LOOP ----------
log "Starting kiosk loop."
log "Random videos: $VIDEO_DIR"
log "Countdown:     $COUNTDOWN_VIDEO"
log "Controls:      $CONTROL_DIR (skip, countdown, stop, text, clear)"
log "Marquee file:  $MARQ_FILE"

clear_marq

while true; do
  if consume_file "stop"; then panic_stop; fi

  start_vlc_if_needed || { sleep 2; continue; }

  handle_text_control

  if consume_file "clear"; then
    log "Control: clear (marquee)"
    clear_marq
  fi

  if consume_file "countdown"; then
    log "Control: countdown"
    play_countdown "manual"
    sleep "$POLL_INTERVAL"
    continue
  fi

  if consume_file "skip"; then
    log "Control: skip -> next"
    vlc_rc_quiet "next"
    sleep "$POLL_INTERVAL"
    continue
  fi

  if should_trigger_countdown; then
    log "Auto trigger reached; switching to countdown."
    play_countdown "auto"
    sleep "$POLL_INTERVAL"
    continue
  fi

  sleep "$POLL_INTERVAL"
done
