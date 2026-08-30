# TODO

## Pick the next video when it is needed, not in advance

**What it does now, and why it is wrong**

The script writes a playlist file and hands it to VLC, which plays it start to
finish. Two things follow from that, both bad:

- `random` pre-draws its whole running order with `shuf -r` (1000 picks). The
  order is decided long before the videos play, so it is a fixed sequence that
  merely looks random, and it repeats once VLC reaches the end.
- The folder is only read when the playlist is built. To notice a video being
  added or removed, the script kills VLC and starts again — **cutting off
  whatever was playing, mid-video**.

**What it should do**

Choose each video at the moment it is needed, from whatever is in the folder
right then. No playlist written ahead of time.

- When the current video is ending, pick the next one at random from the
  folder as it stands at that moment.
- A video added to the folder is therefore in the running from the next pick,
  with nothing interrupted and nothing restarted.
- If picking at the last instant leaves a gap on screen, choose a few seconds
  early, or during playback, and have it queued and ready.

**Notes for whoever does this**

VLC has to stay running throughout — a restart is the very thing being removed.
That means driving it while it plays, through its RC interface:

```bash
cvlc -I dummy --extraintf rc --rc-host 127.0.0.1:4212 --rc-fake-tty ...
printf 'get_time\n'   | nc -w 2 127.0.0.1 4212   # how far into the video
printf 'get_length\n' | nc -w 2 127.0.0.1 4212   # how long it is
printf 'enqueue /path/to/next.mp4\n' | nc -w 2 127.0.0.1 4212
```

Verified working on a Pi 3B with VLC 3.0.23: the RC port, `get_length`,
`playlist`, and `next`. `enqueue` is documented but was not tested.

Watch out for:

- VLC's own `--random` cannot be used here; the script does the choosing.
- The queue needs trimming as it grows, or it climbs without limit over weeks
  of playback. `playlist` lists it and `delete <index>` removes an entry.
- `netcat` becomes a dependency again.
- `off` and `shuffle` do not have this problem: VLC's own ordering handles them
  and needs no playlist rebuild. Only the folder-change restart affects them,
  and that goes away once the folder is read at pick time.

## The console shows through between videos

**Symptom**

Now and then the terminal appears for a moment as one video gives way to the
next, instead of the picture running straight on.

**Leads**

Not yet reproduced or measured; what follows is where to start looking.

- VLC negotiates a video output before it can draw. The log shows it trying
  several and falling back:

  ```
  gles2 vout display error: parent window not available
  xcb vout display error: window not available
  drm_vout vout display error: Failed to get xlease
  ```

  If that happens per video rather than once, the display is being released
  and retaken each time, and the console underneath shows in the gap. Worth
  checking whether those lines appear once at startup or at every change.

- The videos in the folder are a mix of sizes and codecs. VLC tears down and
  rebuilds its output when the format changes, so the gaps may line up with
  those boundaries rather than being random. Check the log timestamps against
  which videos were playing.

- Whatever the cause, the console being *visible* is a separate matter from
  the output dropping. Even with the drop fixed, it is worth making the thing
  underneath black rather than a terminal, so a momentary gap shows nothing:
  a blank virtual terminal, the cursor turned off, and a quiet boot
  (`vt.global_cursor_default=0`, `logo.nologo`, `quiet` on the kernel command
  line).

The single-video kiosk does not have this problem: ffmpeg feeds VLC one endless
stream, so there is never a change of file to renegotiate around.
