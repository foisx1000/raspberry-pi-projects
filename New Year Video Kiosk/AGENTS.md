# New Year Video Kiosk

The original player and command notes came from the repository's ignored
`tmp/` folder. `new-year-commands.txt` records the old standalone helpers.
Keep their control filenames compatible with existing Pi installations.

The player and manage.sh use the same kiosk_controls directory beside the
script. VLC stays open while the script drives it through its local control
port. That port cannot remove one video from VLC's list (VLC 3.0 has no delete
command there), so the script hands VLC a shortcut to the countdown and deletes
it once it plays. VLC skips that dead entry if its random order comes back to
it, and the order is never restarted.

The videos live in the project's `videos/` folder, so each kiosk keeps its own.
`videos/pool/` is shuffled; the countdown has its own `videos/countdown/`, which
keeps it out of the list. Git ignores the videos themselves.

`manage.sh install` asks apt only for the packages that are missing, so
installing again works without Internet. It refuses on a protected card, which
would forget everything at the next restart. The package installation has been
tried with stand-ins only, not on a real Pi.

The warnings use two VLC marquees, one per line, because VLC reads only the
first line of a marquee file. Their sizes and positions are in pixels of the
video. Messages sent by hand use the small one.

The web page (`web-page.py` and `web-page.html`, started by the kiosk script)
only writes the same control files as `manage.sh`, so the kiosk logic stays in
one place. What it shows comes from two files the kiosk writes in
`~/.kiosk_state`: `countdown_status` and `schedule` (the midnight list, kept
for 10 minutes after a midnight has passed; a new list clears the old countdown
status). The countdown line is "in progress" from the start of a test, or the
first real warning, until the countdown video ends. A step is ticked when the kiosk
writes the warning or VLC reports the countdown, not when it is seen on the
TV. The page needs only the Python standard library. Its style and logo load from foisx1000.github.io,
so it is plain without Internet.

The countdown starts on its own only before midnight: restarting the kiosk in
that last stretch plays it again, restarting after midnight does not. A
rehearsal is only held in memory, so a restart ends it.

The party Pi is unplugged without a shutdown, so `manage.sh readonly` turns on
the overlay file system of `raspi-config`. It works around two faults noted in
the other kiosks' TODO.md: `raspi-config` reports no error when the
`overlayroot` package could not be downloaded, and cannot make the boot
partition writable while the overlay is on, so `writable` edits the fstab on the
card itself. `status` looks at the real root file system. A Pi Zero has no
clock: after a restart it starts from an old time until Internet time arrives.
The kiosk reads the clock at every turn of its loop, so it then follows without
a restart. These commands have been tried with stand-ins only, not on a real Pi.

## Trying it without a Pi

`tools/faux-pi.sh` runs the kiosk in a GitHub Codespace with made-up videos and
shows the screen in the browser. From the root of the repository:

```bash
bash "New Year Video Kiosk/tools/faux-pi.sh"
```

To try your own videos, put them in `videos/pool/` and `videos/countdown/` as
on a Pi, then run it again. The script lists each one with its length and format.
Where there are none, it links made-up ones there, kept in `/home/pi/made-up`,
and removes those links at the next run.

It does not show how smoothly a real Pi plays, the TV output, or the start at
boot. It refuses to run outside a Codespace, because it replaces `systemctl`.
