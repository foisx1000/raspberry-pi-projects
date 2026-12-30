#!/usr/bin/env bash
set -u
shopt -s nullglob nocaseglob # nocaseglob: also find .MP4 and .MOV

# --------- LOG EVERYTHING HERE ----------
LOG_FILE="/home/pi/vlc_kiosk.log"
: >"$LOG_FILE"          # truncate (clear) the log at startup
exec >>"$LOG_FILE" 2>&1 # then append everything to it

# --------- PATHS ----------
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

VIDEO_DIR="$SCRIPT_DIR/videos/pool"  # the shuffled ones
COUNTDOWN_VIDEO="$SCRIPT_DIR/videos/countdown/Countdown_and_fireworks.mp4"

CONTROL_DIR="$SCRIPT_DIR/kiosk_controls"
mkdir -p "$CONTROL_DIR"

STATE_DIR="$HOME/.kiosk_state"
mkdir -p "$STATE_DIR"

PLAYLIST_FILE="$STATE_DIR/loop.m3u"
COUNTDOWN_LINK="$STATE_DIR/countdown_now.mp4"  # shortcut handed to VLC
VLC_PID_FILE="$STATE_DIR/vlc.pid"
COUNTDOWN_STATUS="$STATE_DIR/countdown_status"  # shown on the web page
SCHEDULE_FILE="$STATE_DIR/schedule"             # shown on the web page

# Marquee file that VLC reads
MARQ_FILE="$STATE_DIR/marq.txt"
BIG_MARQ_FILE="$STATE_DIR/marq_big.txt"  # VLC reads one line per file
MARQ_BLANK=$'\xc2\xa0' # non-breaking space (UTF-8) so it is never "empty"

# VLC RC interface (localhost only)
RC_HOST="127.0.0.1"
RC_PORT="4212"

WEB_PORT="8080"  # web page with the buttons, see web-page.py

# --------- NEW YEAR SCHEDULE ----------
# Midnight is the end of December 31, local time.
COUNTDOWN_ZERO_AT=60        # second of the countdown video that falls at midnight
WARNING_MINUTES="10 5 3"    # flashed over the videos, this long before midnight
WARNING_SECONDS=60          # how long each warning flashes
WARNING_SUBTITLE="avant minuit"  # small line under each warning
# Text sizes and heights from the top, in pixels of the video (set for 1080p).
BIG_TEXT_SIZE=220           # "10 minutes": bigger makes a Pi Zero stutter more
BIG_TEXT_TOP=370
TEXT_SIZE=96                # the line under it, and messages sent by hand
TEXT_TOP=640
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
write_marq() { # usage: write_marq TEXT [FILE]
  local txt="$1" file="${2:-$MARQ_FILE}"
  local tmp="$file.$$"
  printf '%s\n' "$txt" > "$tmp"
  mv -f "$tmp" "$file"
}

clear_marq() {
  write_marq "$MARQ_BLANK"
  write_marq "$MARQ_BLANK" "$BIG_MARQ_FILE"
}

vlc_rc() {
  local cmd="$1"
  printf '%s\n' "$cmd" | nc -w 1 "$RC_HOST" "$RC_PORT" 2>/dev/null || true
}
vlc_rc_quiet() { vlc_rc "$1" >/dev/null 2>&1 || true; }
vlc_is_up() { nc -z -w 1 "$RC_HOST" "$RC_PORT" >/dev/null 2>&1; }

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

# ---------- Clock ----------
NOW=0                    # seconds since 1970
MIDNIGHT=0               # the midnight being waited for, real or rehearsal
REAL_MIDNIGHT=0
REAL_MIDNIGHT_YEAR=""
REHEARSAL_MIDNIGHT=""    # set while rehearsing
COUNTDOWN_PLAYED_FOR=""  # midnight already served by the countdown

update_clock() {
  local year
  read -r year NOW <<<"$(date '+%Y %s')"
  if [[ "$year" != "$REAL_MIDNIGHT_YEAR" ]]; then
    REAL_MIDNIGHT=$(( $(date -d "$year-12-31 23:59:59" +%s) + 1 ))
    REAL_MIDNIGHT_YEAR="$year"
  fi
  if [[ -n "$REHEARSAL_MIDNIGHT" ]] && (( NOW >= REHEARSAL_MIDNIGHT )); then
    REHEARSAL_MIDNIGHT=""
    log "Rehearsal midnight reached; back to waiting for December 31."
  fi
  MIDNIGHT="${REHEARSAL_MIDNIGHT:-$REAL_MIDNIGHT}"
}

countdown_is_due() {
  (( NOW >= MIDNIGHT - COUNTDOWN_ZERO_AT && NOW < MIDNIGHT )) &&
    [[ "$COUNTDOWN_PLAYED_FOR" != "$MIDNIGHT" ]]
}

# A rehearsal pretends midnight is a few minutes away.
handle_rehearsal_control() {
  local f="$CONTROL_DIR/rehearsal" minutes
  [[ -f "$f" ]] || return 0
  minutes="$(cat "$f" 2>/dev/null || true)"
  rm -f "$f"
  [[ "$minutes" =~ ^[0-9]+$ ]] || minutes=11
  update_clock
  REHEARSAL_MIDNIGHT=$(( NOW + 10#$minutes * 60 ))
  COUNTDOWN_PLAYED_FOR=""
  SCHEDULE_FOR=0  # a new test, or a cancelled one: start a new midnight list
  log "Rehearsal: midnight in $minutes minutes."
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

# ---------- Midnight list, for the web page ----------
# First line: "real" or "test", and the midnight. Then one line per step: name,
# planned time, and when it was done (0: not yet, -1: was already too late).
SCHEDULE_FOR=0  # the midnight the list is about
STEP_NAMES=() STEP_AT=() STEP_DONE=()

write_schedule() {
  local kind="$1" i
  {
    printf '%s %s\n' "$kind" "$SCHEDULE_FOR"
    for i in "${!STEP_NAMES[@]}"; do
      printf '%s %s %s\n' "${STEP_NAMES[i]}" "${STEP_AT[i]}" "${STEP_DONE[i]}"
    done
  } > "$SCHEDULE_FILE.$$"
  mv -f "$SCHEDULE_FILE.$$" "$SCHEDULE_FILE"
}

add_step() { # name, planned time, seconds during which it can still happen
  local state=0
  if (( NOW >= $2 + $3 )); then state=-1; fi
  STEP_NAMES+=("$1") STEP_AT+=("$2") STEP_DONE+=("$state")
}

# Starts a new list when the midnight being waited for changes. Once a midnight
# has passed, its list stays for 10 minutes so the results can be read.
refresh_schedule() {
  (( MIDNIGHT == SCHEDULE_FOR )) && return 0
  (( NOW >= SCHEDULE_FOR && NOW < SCHEDULE_FOR + 600 && NOW < MIDNIGHT - 660 )) && return 0

  SCHEDULE_FOR="$MIDNIGHT"
  SCHEDULE_KIND="real"
  [[ -z "$REHEARSAL_MIDNIGHT" ]] || SCHEDULE_KIND="test"
  STEP_NAMES=() STEP_AT=() STEP_DONE=()
  local minutes
  for minutes in $WARNING_MINUTES; do
    add_step "$minutes" $(( MIDNIGHT - minutes * 60 )) "$WARNING_SECONDS"
  done
  add_step video $(( MIDNIGHT - COUNTDOWN_ZERO_AT )) "$COUNTDOWN_ZERO_AT"
  write_schedule "$SCHEDULE_KIND"
  # With a new list, forget the last countdown unless it is still on screen.
  [[ "$(cat "$COUNTDOWN_STATUS" 2>/dev/null)" == playing* ]] || rm -f "$COUNTDOWN_STATUS"
}

mark_step() { # usage: mark_step NAME
  (( MIDNIGHT == SCHEDULE_FOR )) || return 0
  local i
  for i in "${!STEP_NAMES[@]}"; do
    if [[ "${STEP_NAMES[i]}" == "$1" && "${STEP_DONE[i]}" == 0 ]]; then
      STEP_DONE[i]="$NOW"
      write_schedule "$SCHEDULE_KIND"
    fi
  done
}

# ---------- New year warnings ----------
WARNING_SHOWN=""

# Called every turn of the loop: flashes "10 minutes" and the others.
update_warning() {
  local minutes since text=""
  refresh_schedule
  for minutes in $WARNING_MINUTES; do
    since=$(( NOW - (MIDNIGHT - minutes * 60) ))
    if (( since >= 0 && since < WARNING_SECONDS )); then
      if [[ -z "$WARNING_SHOWN" ]]; then
        log "Flashing: $minutes minutes"
        mark_step "$minutes"
      fi
      # One second shown, one second hidden.
      if (( since % 2 == 0 )); then text="$minutes minutes"; else text="$MARQ_BLANK"; fi
      break
    fi
  done

  if [[ -n "$text" && "$text" != "$WARNING_SHOWN" ]]; then
    write_marq "$text" "$BIG_MARQ_FILE"
    if [[ "$text" == "$MARQ_BLANK" ]]; then write_marq "$MARQ_BLANK"; else write_marq "$WARNING_SUBTITLE"; fi
  elif [[ -z "$text" && -n "$WARNING_SHOWN" ]]; then
    clear_marq
  fi
  WARNING_SHOWN="$text"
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
  [[ -f "$MARQ_FILE" && -f "$BIG_MARQ_FILE" ]] || clear_marq

  if [[ -f "$VLC_PID_FILE" ]]; then
    local pid
    pid="$(cat "$VLC_PID_FILE" 2>/dev/null || true)"
    if [[ -n "${pid:-}" ]] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  fi

  build_playlist || return 1

  log "Starting persistent VLC instance (RC on $RC_HOST:$RC_PORT)"

  # Two on-screen texts, one above the other; position 4 is "top, centred".
  local big="marq{file=$BIG_MARQ_FILE,position=4,y=$BIG_TEXT_TOP,size=$BIG_TEXT_SIZE}"
  local small="marq{file=$MARQ_FILE,position=4,y=$TEXT_TOP,size=$TEXT_SIZE}"

  cvlc -I dummy \
    --extraintf rc --rc-host "${RC_HOST}:${RC_PORT}" --rc-fake-tty \
    --fullscreen --no-video-title-show --quiet \
    --random --loop \
    --sub-source="$big:$small" \
    --marq-refresh=200 --marq-marquee=" " --marq-opacity=255 \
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

# For the web page: "playing", "done" or "failed", then when it was launched.
set_countdown_status() {
  printf '%s %s\n' "$1" "$2" > "$COUNTDOWN_STATUS.$$"
  mv -f "$COUNTDOWN_STATUS.$$" "$COUNTDOWN_STATUS"
}

# ---------- Countdown playback (no stop/clear to avoid console flash) ----------
# VLC cannot remove one video from its list through this interface. So it is
# handed a shortcut to the countdown, deleted once it plays: VLC keeps playing
# the file it has open, and skips that entry if its random order comes back.
play_countdown() {
  local mode="$1"  # "manual" or "auto"
  if [[ "$mode" == "auto" ]]; then COUNTDOWN_PLAYED_FOR="$MIDNIGHT"; fi
  [[ -f "$COUNTDOWN_VIDEO" ]] || { log "ERROR: Countdown not found: $COUNTDOWN_VIDEO"; return 1; }

  log "Switching to countdown ($mode)."
  ln -sf "$COUNTDOWN_VIDEO" "$COUNTDOWN_LINK"
  vlc_rc_quiet "add $COUNTDOWN_LINK"$'\n'"fullscreen on"

  local name="${COUNTDOWN_LINK##*/}" seen=0 result="done" asked_at reply position
  update_clock
  asked_at="$NOW"
  set_countdown_status playing "$asked_at"

  while true; do
    if consume_file "stop"; then panic_stop; fi
    handle_text_control

    if consume_file "clear"; then
      log "Control: clear (marquee)"
      clear_marq
    fi

    if consume_file "countdown"; then
      log "Control: countdown (already playing)"
    fi

    if consume_file "skip"; then
      log "Control: skip (skipping countdown)"
      vlc_rc_quiet "next"
      break
    fi

    update_clock
    update_warning
    # The scheduled countdown wins over one started by hand.
    if [[ "$mode" == "manual" ]] && countdown_is_due; then return 0; fi

    # VLC answers with the video being played, then the seconds played.
    reply="$(vlc_rc $'status\nget_time')"
    if [[ "$reply" == *"new input:"*"$name"* ]]; then
      if (( ! seen )) && [[ "$mode" == "auto" ]]; then mark_step video; fi
      seen=1
      position="$(awk '/^[> ]*[0-9]+[[:space:]]*$/ { gsub(/[^0-9]/, ""); print; exit }' <<<"$reply")"
      # The file is open by now, so the shortcut can go.
      if (( position >= 2 )); then rm -f "$COUNTDOWN_LINK"; fi
    elif (( seen )) && [[ "$reply" == *"state"* ]]; then
      break  # VLC has moved on
    elif (( ! seen && NOW - asked_at > 30 )); then
      log "ERROR: VLC did not start the countdown."
      result="failed"
      break
    fi

    sleep "$POLL_INTERVAL"
  done

  rm -f "$COUNTDOWN_LINK"
  set_countdown_status "$result" "$asked_at"
  log "Countdown over."
}

# ---------- Web page ----------
WEB_PID=""

# A failure here only costs the web page, never the videos.
start_web_page() {
  if ! command -v python3 >/dev/null 2>&1; then
    log "No python3: the web page is off."
    return 0
  fi
  python3 "$SCRIPT_DIR/web-page.py" "$CONTROL_DIR" "$WEB_PORT" "$COUNTDOWN_STATUS" "$SCHEDULE_FILE" "$RC_PORT" "$COUNTDOWN_VIDEO" &
  WEB_PID=$!
  trap 'kill "$WEB_PID" 2>/dev/null' EXIT
}

# --------- MAIN LOOP ----------
log "Starting kiosk loop."
log "Random videos: $VIDEO_DIR"
log "Countdown:     $COUNTDOWN_VIDEO"
log "Controls:      $CONTROL_DIR (skip, countdown, stop, text, clear, rehearsal)"
log "Marquee file:  $MARQ_FILE"
log "Web page:      port $WEB_PORT"

clear_marq
rm -f "$COUNTDOWN_STATUS" "$SCHEDULE_FILE" # nothing done yet since this start
start_web_page

while true; do
  if consume_file "stop"; then panic_stop; fi

  start_vlc_if_needed || { sleep 2; continue; }

  handle_text_control
  handle_rehearsal_control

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

  update_clock
  update_warning

  if countdown_is_due; then
    log "Midnight is close; time for the countdown."
    play_countdown "auto"
    sleep "$POLL_INTERVAL"
    continue
  fi

  sleep "$POLL_INTERVAL"
done
