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
        systemctl status "$service" --no-pager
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
        echo "Usage: $0 install|uninstall|start|stop|restart|status|log|skip|countdown|text MESSAGE|clear|rehearsal [MINUTES]" >&2
        exit 1
        ;;
esac
