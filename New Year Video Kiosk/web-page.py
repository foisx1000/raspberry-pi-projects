#!/usr/bin/env python3
"""Web page with the kiosk's buttons, for phones on the same Wi-Fi.

Started by new-year-kiosk.sh. A button writes the same control file as
manage.sh does, and the kiosk does the rest. Standard library only.
"""

import json
import os
import sys
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PAGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "web-page.html")


def write_control(folder, name, content):
    """Publish a complete file, so the kiosk never reads half of it."""
    handle, temporary = tempfile.mkstemp(prefix="." + name + ".", dir=folder)
    with os.fdopen(handle, "w", encoding="utf-8") as file:
        file.write(content)
    os.replace(temporary, os.path.join(folder, name))


def status(countdown_file):
    """The Pi's clock, and the last countdown the kiosk launched, if any."""
    try:
        with open(countdown_file, encoding="utf-8") as file:
            state, since = file.read().split()
        countdown = {"state": state, "since": int(since)}
    except (OSError, ValueError):
        countdown = None
    now = time.time()
    return {
        "now": int(now * 1000),
        "offset": time.localtime(now).tm_gmtoff // 60,
        "countdown": countdown,
    }


class Handler(BaseHTTPRequestHandler):
    timeout = 10
    controls = ""  # folder watched by the kiosk
    countdown_file = ""  # written by the kiosk

    def reply(self, status, kind="text/plain", body=b""):
        self.send_response(status)
        self.send_header("Content-Type", kind + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/":
            with open(PAGE, "rb") as file:
                self.reply(200, "text/html", file.read())
        elif self.path == "/status":
            body = json.dumps(status(self.countdown_file)).encode()
            self.reply(200, "application/json", body)
        else:
            self.reply(404)

    def do_POST(self):
        # Only our own page can send this header: another web site open on a
        # phone cannot press the buttons behind its owner's back.
        if self.headers.get("X-Kiosk") != "1":
            return self.reply(403)
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            return self.reply(400)
        if not 0 <= length <= 1000:
            return self.reply(400)
        body = self.rfile.read(length).decode("utf-8", "replace").strip()
        action = self.path[1:]
        if action in ("skip", "countdown", "clear"):
            content = ""
        elif action == "text" and body:
            content = body.replace("%", "%%")  # VLC reads % as a date code
        elif action == "rehearsal" and body in ("0", "4"):
            content = body
        else:
            return self.reply(400)
        write_control(self.controls, action, content)
        self.reply(200)

    def log_message(self, *args):
        pass  # the page asks for the time all night: keep the kiosk log short


def main():
    Handler.controls = sys.argv[1]
    Handler.countdown_file = sys.argv[3]
    with ThreadingHTTPServer(("", int(sys.argv[2])), Handler) as server:
        server.serve_forever()


if __name__ == "__main__":
    main()
