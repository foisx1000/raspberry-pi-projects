#!/usr/bin/env bash
set -euo pipefail

service=new-year-kiosk.service
project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
controls="$project_dir/kiosk_controls"
unit="/etc/systemd/system/$service"
command_name=${1:-}

case "$command_name" in
    install)
        if ! command -v cvlc >/dev/null || ! command -v nc >/dev/null; then
            echo "Run sudo apt install vlc netcat-openbsd" >&2
            exit 1
        fi
        # systemd expands percent specifiers even in directory names.
        directory=${project_dir//%/%%}
        while IFS= read -r line; do
            if [[ "$line" == WorkingDirectory=* ]]; then
                line="WorkingDirectory=$directory"
            fi
            printf '%s\n' "$line"
        done < "$project_dir/$service" | sudo tee "$unit" >/dev/null
        sudo systemctl daemon-reload
        sudo systemctl enable "$service"
        ;;
    uninstall)
        if [[ -f "$unit" ]]; then
            sudo systemctl disable --now "$service"
            sudo rm -f "$unit"
            sudo systemctl daemon-reload
        fi
        ;;
    start|stop|restart)
        sudo systemctl "$command_name" "$service"
        ;;
    status)
        # The card first: systemctl ends with an error when the kiosk is stopped.
        if command -v raspi-config >/dev/null; then
            # Look at the real root, not at what was asked: protected means
            # changes are only held in memory.
            now=writable
            [[ "$(findmnt -n -o FSTYPE /)" == overlay ]] && now=protected
            next=writable
            [[ "$(raspi-config nonint get_overlay_conf)" == 0 ]] && next=protected
            echo "SD card: $now now, $next after the next restart"
        else
            echo "SD card: unknown (not a Raspberry Pi)"
        fi
        systemctl status "$service" --no-pager
        ;;
    readonly)
        if ! command -v raspi-config >/dev/null; then
            echo "This only works on a Raspberry Pi." >&2
            exit 1
        fi
        # What is installed after the protection does not stick.
        if ! systemctl is-enabled --quiet "$service"; then
            echo "Install the kiosk first with ./manage.sh install" >&2
            exit 1
        fi
        sudo raspi-config nonint do_overlayfs 0 || true
        # Without Internet the needed package is not installed, yet raspi-config
        # reports no error: the card would stay writable without a word.
        package=$(dpkg-query -W -f='${Status}' overlayroot 2>/dev/null || true)
        if [[ "$package" != *"ok installed"* || "$(raspi-config nonint get_overlay_conf)" != 0 ]]; then
            sudo raspi-config nonint do_overlayfs 1 || true
            echo "The SD card is NOT protected. Connect the Pi to the Internet and try again." >&2
            exit 1
        fi
        echo "The SD card will be protected after: sudo reboot"
        echo "From then on, anything you change is forgotten at the next restart."
        echo "To change something: ./manage.sh writable, then sudo reboot."
        ;;
    writable)
        if ! command -v raspi-config >/dev/null; then
            echo "This only works on a Raspberry Pi." >&2
            exit 1
        fi
        sudo raspi-config nonint do_overlayfs 1
        # While the card is protected, raspi-config cannot make the boot
        # partition writable again: change the setting on the card itself.
        if [[ "$(findmnt -n -o FSTYPE /)" == overlay ]]; then
            fstab=/media/root-ro/etc/fstab
            sudo mount -o remount,rw /media/root-ro
            fixed=$(sed -E '/[[:space:]]\/boot(\/firmware)?[[:space:]]/ s/defaults,ro/defaults/' "$fstab")
            # Written in place: replacing the file would keep the card busy.
            printf '%s\n' "$fixed" | sudo tee "$fstab" >/dev/null
            # The restart that follows protects the card anyway if this fails.
            sudo mount -o remount,ro /media/root-ro || true
        fi
        echo "Now run: sudo reboot. After that, changes stick again."
        ;;
    log)
        tail -n 100 /home/pi/vlc_kiosk.log
        ;;
    skip|countdown|clear|text|rehearsal)
        shift
        if [[ "$command_name" == text && $# == 0 ]]; then
            echo "Usage: $0 text MESSAGE" >&2
            exit 1
        fi
        if [[ "$command_name" == rehearsal && ! "${1:-11}" =~ ^[0-9]+$ ]]; then
            echo "Usage: $0 rehearsal [MINUTES]" >&2
            exit 1
        fi
        if ! systemctl is-active --quiet "$service"; then
            echo "Start the kiosk first with ./manage.sh start" >&2
            exit 1
        fi
        mkdir -p "$controls"
        if [[ "$command_name" == text || "$command_name" == rehearsal ]]; then
            # Publish only the complete message to the polling player.
            message=$(mktemp "$controls/.$command_name.XXXXXX")
            trap 'rm -f "$message"' EXIT
            if [[ "$command_name" == text ]]; then
                printf '%s' "$*" > "$message"
            else
                printf '%s' "${1:-11}" > "$message"
            fi
            mv -f "$message" "$controls/$command_name"
        else
            touch "$controls/$command_name"
        fi
        ;;
    *)
        echo "Usage: $0 install|uninstall|start|stop|restart|status|readonly|writable|log|skip|countdown|text MESSAGE|clear|rehearsal [MINUTES]" >&2
        exit 1
        ;;
esac
