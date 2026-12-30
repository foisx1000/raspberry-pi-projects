# New Year Video Kiosk

The control filenames in `kiosk_controls/` (`skip`, `countdown`, `stop`, `text`,
`clear`) are those of the first kiosk's standalone helpers. Keep them compatible
with existing Pi installations.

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
would forget everything at the next restart.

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

The video's name comes from VLC itself, asked by `web-page.py` only while a page
is open. VLC's port serves one caller at a time, so the page does not ask during
the countdown, when the kiosk does. If VLC is too slow to answer, the last name
stays: it is likely the video causing trouble.

`black-screen.sh` shows an empty virtual terminal behind VLC, so a gap or a video
the Pi struggles with shows black instead of the console. It hides the problem,
it does not make the video play. The service runs it as root. Not yet verified
on a real Pi.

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
a restart. Neither these commands nor the package installation has been
verified on a real Pi yet.
