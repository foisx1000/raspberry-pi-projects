#!/bin/bash
# Manages this project: its service, and the machine settings it needs. Asks for sudo itself when it needs it.
#
#   ./manage.sh install     copy the script and service into place, enable at boot
#   ./manage.sh uninstall   remove them
#   ./manage.sh start
#   ./manage.sh stop
#   ./manage.sh restart
#   ./manage.sh status      is it playing, and is the board happy
#   ./manage.sh volume      the configured level, and what is on the card
#   ./manage.sh log         show the log, newest last
#   ./manage.sh readonly    stop the SD card being written to, so the plug
#                            can be pulled without damaging the system
#   ./manage.sh writable    undo that, so changes stick again
#
# Each also answers to a few other names: delete/remove, run/play, logs.

set -e

NAME=playlist-video
HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT=/home/pi/playlist-video.sh
UNIT=/etc/systemd/system/$NAME.service
TRIGGER=/etc/triggerhappy/triggers.d/$NAME.conf

# Check the command before asking for a password, so a typo does not make you
# authenticate first only to be told it was wrong.
case "${1:-}" in
	install | setup) CMD=install ;;
	uninstall | delete | remove) CMD=uninstall ;;
	start | run | play) CMD=start ;;
	stop | halt) CMD=stop ;;
	restart | reload) CMD=restart ;;
	log | logs) CMD=log ;;
	status | info) CMD=status ;;
	volume | vol) CMD=volume ;;
	readonly | protect | lock) CMD=readonly ;;
	writable | unprotect | unlock) CMD=writable ;;
	*)
		echo "Usage: $0 install|uninstall|start|stop|restart|log|status|volume|readonly|writable" >&2
		exit 1
		;;
esac

# Everything except reading the log needs root, so ask once here rather than
# have you remember which does. Re-runs this same script under sudo.
if [ "$CMD" != "log" ] && [ "$CMD" != "status" ] && [ "$CMD" != "volume" ] && [ "$(id -u)" -ne 0 ]; then
	exec sudo "$0" "$@"
fi

# Temperature, and whether the board has been struggling. Used by status.
status_board() {
	command -v vcgencmd >/dev/null || return 0
	FLAGS=$(($(vcgencmd get_throttled | cut -d= -f2)))
	if [ "$FLAGS" -eq 0 ]; then
		echo "  board     $(vcgencmd measure_temp | cut -d= -f2), no throttling or power trouble since boot"
	else
		echo "  board     $(vcgencmd measure_temp | cut -d= -f2)"
		[ $((FLAGS & 0x1)) -ne 0 ] && echo "            UNDER-VOLTAGE right now, check the power supply"
		[ $((FLAGS & 0x4)) -ne 0 ] && echo "            THROTTLED right now, too hot"
		[ $((FLAGS & 0x10000)) -ne 0 ] && echo "            under-voltage has happened since boot"
		[ $((FLAGS & 0x40000)) -ne 0 ] && echo "            throttling has happened since boot"
	fi
	return 0
}

case "$CMD" in
	install)
		for cmd in cvlc; do
			if ! command -v "$cmd" >/dev/null; then
				echo "$cmd is not installed. Run: sudo apt install vlc" >&2
				exit 1
			fi
		done
		# The player runs from this folder, so editing it here takes effect on
		# the next restart with nothing to copy. That means the folder has to
		# stay where it is. The unit is generated rather than copied, because
		# the one in this folder points at a fixed path and this has to point
		# at wherever the folder actually sits. Only the ExecStart line differs.
		# Both, in case the folder arrived from Windows without the bit,
		# and this was run as "bash manage.sh"
		chmod +x "$HERE/playlist-video.sh" "$HERE/manage.sh"
		sed "s|^ExecStart=.*|ExecStart=$HERE/playlist-video.sh|" "$HERE/playlist-video.service" > "$UNIT"
		chmod 644 "$UNIT"

		# Older versions of this script copied the player to /home/pi. Clear
		# that away so there is only ever one copy to wonder about, but never
		# delete the project's own if the folder happens to be there.
		if [ "$SCRIPT" != "$HERE/playlist-video.sh" ]; then
			rm -f "$SCRIPT"
		fi

		# ESC on the Pi's own keyboard stops the video. triggerhappy watches
		# /dev/input directly, so it works no matter who owns the screen.
		# Its unit hardcodes --user nobody, which cannot stop a service, hence
		# the override.
		if ! command -v thd >/dev/null; then
			apt-get install -y triggerhappy
		fi
		mkdir -p /etc/triggerhappy/triggers.d
		install -m 644 "$HERE/playlist-video.trigger" "$TRIGGER"
		mkdir -p /etc/systemd/system/triggerhappy.service.d
		cat > /etc/systemd/system/triggerhappy.service.d/run-as-root.conf <<-'EOF'
			[Service]
			ExecStart=
			ExecStart=/usr/sbin/thd --triggers /etc/triggerhappy/triggers.d/ --socket /run/thd.socket --user root --deviceglob /dev/input/event*
		EOF

		systemctl daemon-reload
		systemctl enable "$NAME"
		systemctl enable triggerhappy
		systemctl restart triggerhappy
		# Seed the volume now, while WirePlumber is certainly running, so the
		# level is right from the very first boot. The value is read from the
		# player script, so there is still only one place that defines it.
		VOL=$(grep -E '^VOLUME=' "$HERE/playlist-video.sh" | head -1 | cut -d'"' -f2)
		RUN_USER="${SUDO_USER:-pi}"
		RUN_UID=$(id -u "$RUN_USER" 2>/dev/null || echo 1000)
		if [ -n "$VOL" ] && sudo -u "$RUN_USER" XDG_RUNTIME_DIR="/run/user/$RUN_UID" 			wpctl set-volume @DEFAULT_AUDIO_SINK@ "$VOL" >/dev/null 2>&1; then
			echo "Volume set to $VOL and remembered by WirePlumber."
		else
			echo "Could not set the volume; do it later with ./manage.sh restart." >&2
		fi

		echo "Installed, running from $HERE"
		echo "Leave the folder where it is, or the service will not find it."
		echo "Start it with: ./manage.sh start"
		echo "Press ESC, Q or Ctrl+C on the Pi's keyboard to stop the video."

		# The video needs the console. Booting to the desktop leaves the
		# compositor owning the screen, and this service has no desktop session
		# to draw into, so nothing appears.
		if [ -t 0 ]; then
			echo
			read -r -p "Set the Pi to boot from the console? The video only plays there. [Y/n] " reply
			case "$reply" in
				n | N)
					echo "Left as it is."
					;;
				*)
					# do_boot_target is what the raspi-config menu uses:
					# B1 console, B2 desktop. There is also an older
					# do_boot_behaviour taking B1-B4, which is where the
					# B1-B4 numbering you may see elsewhere comes from.
					raspi-config nonint do_boot_target B1
					echo "Set to boot to the console, from the next reboot."
					;;
			esac
		fi
		;;
	uninstall)
		systemctl stop "$NAME" 2>/dev/null || true
		systemctl disable "$NAME" 2>/dev/null || true
		rm -f "$UNIT" "$TRIGGER"
		# Older versions copied the player to /home/pi. Clear that away, but
		# never delete the project's own copy if the folder happens to be there.
		if [ "$SCRIPT" != "$HERE/playlist-video.sh" ]; then
			rm -f "$SCRIPT"
		fi
		rm -f /etc/systemd/system/triggerhappy.service.d/run-as-root.conf
		systemctl daemon-reload
		systemctl restart triggerhappy 2>/dev/null || true
		echo "Uninstalled."
		;;
	start)
		systemctl start "$NAME"
		systemctl --no-pager status "$NAME" | head -5
		;;
	stop)
		systemctl stop "$NAME"
		echo "Stopped."
		;;
	restart)
		systemctl restart "$NAME"
		systemctl --no-pager status "$NAME" | head -5
		;;
	status)
		# Playing or not is judged by VLC holding the screen (a /dev/dri
		# handle), not by CPU load, which varies with the video.
		VLC_PID=$(pgrep -x vlc | head -1)
		SCREEN=no
		if [ -n "$VLC_PID" ] && ls -l "/proc/$VLC_PID/fd" 2>/dev/null | grep -q /dev/dri; then
			SCREEN=yes
		fi

		if [ -n "$VLC_PID" ] && [ "$SCREEN" = "yes" ]; then
			echo "PLAYING"
		else
			echo "NOT PLAYING"
		fi

		echo "  service   $(systemctl is-active "$NAME" 2>&1), $(systemctl is-enabled "$NAME" 2>&1) at boot"
		if [ -n "$VLC_PID" ]; then
			echo "  vlc       running, $(ps -o pcpu= -p "$VLC_PID" | tr -d ' ')% cpu, screen: $SCREEN"
			# VLC keeps the file it is playing open, so /proc says which one
			# without needing a control interface on the player.
			NOW=$(ls -l "/proc/$VLC_PID/fd" 2>/dev/null | sed -n 's/.* -> //p' | grep "^$HERE/videos/" | head -1)
			[ -n "$NOW" ] && echo "  now       ${NOW##*/}"
		else
			echo "  vlc       not running"
		fi
		echo "  videos    $(find "$HERE/videos" -maxdepth 1 -type f ! -name '.*' 2>/dev/null | wc -l) in $HERE/videos"
		echo "  order     $(grep -E '^RANDOM_MODE=' "$HERE/playlist-video.sh" | cut -d'"' -f2)"
		status_board
		;;
	volume)
		# What the player script asks for, and what WirePlumber currently holds.
		WANT=$(grep -E '^VOLUME=' "$HERE/playlist-video.sh" | head -1 | cut -d'"' -f2)
		export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
		HAVE=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk '{print $2}')
		echo "  configured  $WANT   (VOLUME in playlist-video.sh)"
		echo "  now         ${HAVE:-could not ask WirePlumber}"
		if [ -n "$HAVE" ] && awk -v a="$WANT" -v b="$HAVE" 'BEGIN{exit !(a-b>0.005 || b-a>0.005)}'; then
			echo
			echo "  These do not match. Something moved the level since the player"
			echo "  started. Run ./manage.sh restart to put it back."
		fi
		;;
	log)
		# -b is this boot only, which is usually what you want. Drop it to see
		# further back, and add -f to follow as it happens.
		journalctl -u "$NAME" -b --no-pager
		;;
	readonly)
		# One call covers the overlay and write-protecting the boot partition.
		raspi-config nonint do_overlayfs 0
		echo "Read-only is on, from the next reboot."
		echo "The SD card stops being written to, so the plug can be pulled safely."
		echo "Anything you change from then on is forgotten at the next boot."
		echo
		echo "To make changes later:"
		echo "    ./manage.sh writable   then reboot, change things,"
		echo "    ./manage.sh readonly   then reboot again"
		;;
	writable)
		raspi-config nonint do_overlayfs 1
		echo "Read-only is off, from the next reboot. Changes will stick again."
		;;
esac
