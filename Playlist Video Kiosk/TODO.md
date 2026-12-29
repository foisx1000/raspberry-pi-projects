# TODO

## TODO-URGENT: master volume, and the read-only fixes

Found while building the Fizz Electric Chair (`E:\DEV\x1k\Fizz Electric Chair`),
whose `manage.sh` started as a copy of this one. Its `manage.sh` has the working code,
and its `AGENTS.md` ("Volume straight on the card", and Findings) has the reasons and
the measurements. Not yet checked on this project's own Pi, but the code here is the
same, so it very likely has the same problems.

### 1. The master volume is probably stuck at 40, which is −20 dB

**What it does now, and why it is wrong**

`playlist-video.sh` and `install` set `VOLUME` with `wpctl set-volume @DEFAULT_AUDIO_SINK@`. On
the Fizz Pi that never reached the jack, for three reasons:

- After a few reboots the default output was HDMI, so `@DEFAULT_AUDIO_SINK@` set HDMI,
  and the jack was untouched.
- At boot the player opens the jack straight through ALSA about 12 s before
  WirePlumber starts. WirePlumber then skips the jack entirely, so `wpctl` can neither
  see nor set it.
- Whenever the jack is free for a moment, during a restart for example, WirePlumber
  takes it on after all and puts its own saved level on it.

The jack stays at WirePlumber's default for a card it has no saved level for, 0.40,
which is −20 dB: everything sounds quiet. Check on this Pi first:
`amixer -c Headphones sget PCM` showing `-19.88dB` means it is stuck at 40, and
`wpctl status -n` shows whether the jack (`...mailbox...`) is listed at all.

**What it should do**

Set the volume straight on the card, and keep WirePlumber away from the jack:

- `install` writes `/etc/wireplumber/wireplumber.conf.d/51-playlist-video.conf`, a rule that
  disables the jack's card in WirePlumber (`device.disabled = true` on
  `device.name = "~alsa_card.platform-.*mailbox"`), and restarts `pi`'s WirePlumber.
  `uninstall` removes the rule and restarts it again, which gives the jack back to
  the desktop.
- `install`, `start` and `restart` set the level with
  `amixer -q -c Headphones -- sset PCM <dB>dB` (the `--` is needed for negative values),
  then `alsactl store Headphones`, so a pulled plug does not lose it.
  dB = 4 + 60 × log10(volume / 100): 83 is −0.86 dB, 100 is +4 dB.
- Drop the `wpctl` retry loop from `playlist-video.sh`.
- HDMI is not covered either way: its card's control stays at 0 dB and WirePlumber's
  HDMI volume is software, so neither the old code nor this sets HDMI's volume.

### 2. `volume`: 0 to 100, and set it from the command line

**What it does now:** shows `VOLUME` (0.0 to 1.0) against `@DEFAULT_AUDIO_SINK@`, which
may be HDMI.

**What it should do**

- Call it the master volume, from 0 to 100 like the desktop slider, so it is never
  mistaken for anything else. 83 is the default: 100 is +4 dB, which distorts anything
  recorded near full volume, and 85 is about unity.
- `./manage.sh volume` reads the jack's card (`amixer -c Headphones sget PCM`), turns
  the dB back into 0 to 100, and says when it does not match the setting.
- `./manage.sh volume 80` sets it and writes it into the setting in `playlist-video.sh`, so the
  next start or restart keeps it. Rewrite the file in place (`NEW=$(sed ...)`, then
  `printf '%s\n' "$NEW" > file`), so it keeps its owner when run under sudo. Warn above
  85. Refuse anything but a whole number from 0 to 100 before asking for a password.
  Reading needs no sudo; setting does (`alsactl store`).

### 3. The master volume in `status`

A `master` line read from the card, for example
`master    volume 83 of 100, the Pi's main volume for all sounds`, plus a line when it
does not match the setting, saying `./manage.sh restart` puts it back.

### 4. `readonly` / `writable` (lock / unlock)

- **`writable` leaves the boot partition read-only after the reboot.** While read-only
  is on, `raspi-config` cannot edit `/etc/fstab`, which is on the protected card, so
  the boot partition's `ro` stays. Anything that writes there then fails, a kernel
  update included. Fix: while the overlay is on (`findmnt -n -o FSTYPE /` is
  `overlay`), `mount -o remount,rw /media/root-ro`, remove the `ro` from the boot line
  of `/media/root-ro/etc/fstab`, and `mount -o remount,ro /media/root-ro`. Rewrite the
  file in place: with `sed -i`, which replaces the file, the remount back to read-only
  failed with "mount point is busy".
- **`readonly` fails silently when the Pi is offline the first time.** `raspi-config`
  cannot download `overlayroot`, but still writes `overlayroot=tmpfs` and the `ro`, and
  reports no error. The card then boots writable without a word, and
  `get_overlay_now` claims read-only. Fix: after `do_overlayfs 0`, check that
  `dpkg-query -W -f='${Status}' overlayroot` says `ok installed`. If not, undo with
  `do_overlayfs 1` and print "Read-only is NOT on".
- `readonly` should refuse when the service is not installed: installing it afterwards
  would not stick.
- `status` should show an `sd card` line: read-only now (the overlay test above), and
  from the next boot (`raspi-config nonint get_overlay_conf`, which works without
  root).

### Also found, not urgent

- `install` writes `ExecStart` unquoted, so a folder with a space in its name breaks
  the service (systemd splits the path at the space). Quote it:
  `ExecStart="/path/playlist-video.sh"`.
- `exec sudo "$0" "$@"` fails with "command not found" when the script is run as
  `bash manage.sh` without its executable bit, as in a clone made from Windows, where
  git does not record the bit. `exec sudo bash "$0" "$@"` works either way.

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
