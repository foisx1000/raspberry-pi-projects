#!/usr/bin/env bash
# Puts an empty black screen behind the videos: when VLC lets go of the screen,
# that shows instead of the console and its text. Run as root by
# new-year-kiosk.service, "on" before the kiosk starts and "off" after it stops.

SCREEN=8  # a virtual terminal nothing else writes to; logins use 1 to 6

case "${1:-}" in
    on)
        chvt "$SCREEN"
        # Plain colours (a black background), empty screen, no cursor.
        printf '\033[0m\033[2J\033[H\033[?25l' > "/dev/tty$SCREEN"
        dmesg --console-off  # system messages go to whichever screen is shown
        ;;
    off)
        # After a crash the kiosk starts again by itself: stay black meanwhile.
        [[ "${SERVICE_RESULT:-success}" == success ]] || exit 0
        dmesg --console-on
        chvt 1
        ;;
esac
