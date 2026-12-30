#!/usr/bin/env python3
"""Web page with the kiosk's buttons, for phones on the same Wi-Fi.

Started by new-year-kiosk.sh. A button writes the same control file as
manage.sh does, and the kiosk does the rest. Standard library only.
"""

import json
import os
import re
import socket
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote

PAGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "web-page.html")


def write_control(folder, name, content):
    """Publish a complete file, so the kiosk never reads half of it."""
    handle, temporary = tempfile.mkstemp(prefix="." + name + ".", dir=folder)
    with os.fdopen(handle, "w", encoding="utf-8") as file:
        file.write(content)
    os.replace(temporary, os.path.join(folder, name))


def schedule(schedule_file):
    """What the kiosk plans around midnight, and what it has done."""
    try:
        with open(schedule_file, encoding="utf-8") as file:
            first, *lines = file.read().splitlines()
        kind, midnight = first.split()
        steps = []
        for line in lines:
            name, at, done = line.split()
            steps.append({"name": name, "at": int(at), "done": int(done)})
        return {"test": kind == "test", "midnight": int(midnight), "steps": steps}
    except (OSError, ValueError):
        return None


class Player:
    """Asks VLC which video it is playing, however many phones are looking.

    VLC talks to one caller at a time and the kiosk needs it too, so calls are
    short and at least 3 seconds apart.
    """

    def __init__(self, port):
        self.port = port
        self.lock = threading.Lock()
        self.asked_at = None
        self.name = None

    def video(self):
        with self.lock:
            now = time.monotonic()
            if self.asked_at is None or now - self.asked_at >= 3:
                self.update_name()
                self.asked_at = time.monotonic()
            return self.name

    def update_name(self):
        reply = b""
        try:
            with socket.create_connection(("127.0.0.1", self.port), 1) as vlc:
                vlc.sendall(b"status\n")
                deadline = time.monotonic() + 1
                # The state comes after the video's name.
                while b"( state " not in reply:
                    vlc.settimeout(max(0.01, deadline - time.monotonic()))
                    part = vlc.recv(4096)
                    if not part:
                        break
                    reply += part
        except socket.timeout:
            pass  # VLC is struggling: the last name is the one worth reading
        except OSError:
            self.name = None  # VLC is not running
            return
        found = re.search(r"new input: (.*) \)", reply.decode("utf-8", "replace"))
        if found:
            file = unquote(found.group(1)).rsplit("/", 1)[-1]
            self.name = os.path.splitext(file)[0]
        elif b"( state " in reply:
            self.name = None  # nothing is playing


def status(countdown_file, schedule_file, player, countdown_video):
    """The Pi's clock, the video, the last countdown and the midnight list."""
    try:
        with open(countdown_file, encoding="utf-8") as file:
            state, since = file.read().split()
        countdown = {"state": state, "since": int(since)}
    except (OSError, ValueError):
        countdown = None
    # During the countdown the kiosk itself keeps VLC busy with questions, and
    # VLC only knows the video by its shortcut: give the real file name.
    if countdown and countdown["state"] == "playing":
        video = os.path.basename(countdown_video)
    else:
        video = player.video()
    now = time.time()
    return {
        "now": int(now * 1000),
        "offset": time.localtime(now).tm_gmtoff // 60,
        "video": video,
        "countdown": countdown,
        "schedule": schedule(schedule_file),
    }


class Handler(BaseHTTPRequestHandler):
    timeout = 10
    controls = ""  # folder watched by the kiosk
    countdown_file = ""  # written by the kiosk
    schedule_file = ""  # written by the kiosk
    player = None
    countdown_video = ""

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
            state = status(
                self.countdown_file,
                self.schedule_file,
                self.player,
                self.countdown_video,
            )
            body = json.dumps(state).encode()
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
        elif action == "rehearsal" and body in ("0", "11"):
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
    Handler.schedule_file = sys.argv[4]
    Handler.player = Player(int(sys.argv[5]))
    Handler.countdown_video = sys.argv[6]
    with ThreadingHTTPServer(("", int(sys.argv[2])), Handler) as server:
        server.serve_forever()


if __name__ == "__main__":
    main()
