# Playlist Video Kiosk

Plays every video in the `videos` folder, one after another, forever, starting at boot.
Any mix of codecs, resolutions and bitrates works.

For one video repeating with no gap, use
[Seamless-loop Single Video Kiosk](../Seamless-loop%20Single%20Video%20Kiosk/README.md).

## Setup

Put your videos in `videos/`, then:

```bash
chmod +x manage.sh
./manage.sh install
./manage.sh start
```

It starts at every boot from then on. No `sudo` needed — the script asks when it needs
it.

| Command | Does |
| --- | --- |
| `./manage.sh install` | Installs the service, enables it at boot |
| `./manage.sh uninstall` | Removes it |
| `./manage.sh start` | Starts it now |
| `./manage.sh stop` | Stops it |
| `./manage.sh restart` | Stops then starts it |
| `./manage.sh status` | Is it playing, and is the board happy |
| `./manage.sh volume` | The configured level, and what is actually on the card |
| `./manage.sh log` | Shows the log for this boot |
| `./manage.sh readonly` | Stops the SD card being written to |
| `./manage.sh writable` | Undoes that |

Also answers to `setup`, `delete`, `remove`, `run`, `play`, `halt`, `reload`, `logs`,
`info`, `vol`, `lock`/`protect` and `unlock`/`unprotect`.

`status` is the one to reach for over SSH. It answers **PLAYING** or **NOT PLAYING**
by checking that the player actually holds the screen, not by guessing from CPU load:

```text
PLAYING
  service   active, enabled at boot
  vlc       running, 48.9% cpu, screen: yes
  now       2014-08-01 09-13-23 Oiseaux roche.m2ts
  videos    25 in /home/pi/playlist/videos
  order     off
  board     49.4'C, no throttling or power trouble since boot
```

`now` is the video playing at that moment. VLC keeps the file it is playing open, so
this reads it from `/proc` rather than needing a control interface on the player.

## Surviving the plug being pulled

```bash
./manage.sh readonly
sudo reboot
```

The system now runs from a read-only SD card with changes held in memory, so pulling the
plug cannot corrupt it. It also write-protects the boot partition.

The catch: nothing you change afterwards survives a reboot. To make changes:

```bash
./manage.sh writable
sudo reboot
# change things, swap the video, whatever
./manage.sh readonly
sudo reboot
```

Worth a label on the Pi, because a change that quietly disappears is confusing.

## Sound

Set `AUDIO_DEVICE` at the top of `playlist-video.sh`:

| Value | Output |
| --- | --- |
| `plughw:CARD=Headphones,DEV=0` | The 3.5mm jack (default) |
| `plughw:CARD=vc4hdmi,DEV=0` | The HDMI cable |

Run `aplay -L` on the Pi for the full list.

`VOLUME` (default `0.83`) is on the same scale as the desktop volume slider.
**`1.0` is not the loudest clean setting** — on this card it is **+4 dB**, which clips
anything mastered near full scale. `0.85` is about unity; `0.83` leaves a little room
for peaks that land between samples and reconstruct louder than the file itself.

It is set through WirePlumber (`wpctl`), not `amixer`. WirePlumber owns the mixer on
Raspberry Pi OS: it saves whatever it is told and restores it at every boot, exactly as
the desktop slider does. Setting the hardware directly with `amixer` only holds until
WirePlumber restores its own level over the top, a few seconds into every boot.

`install` also applies it, so the level is right from the first boot, and
`./manage.sh volume` shows the configured value against what WirePlumber currently holds.

**There is no automatic switching.** The jack and HDMI are separate sound cards, and the
sound goes to whichever one `AUDIO_DEVICE` names, whether or not anything is plugged in
there. Plugging headphones in does not move the sound, and with both a HDMI screen and
headphones connected you hear only the one selected here.

Sound is pinned to ALSA on purpose: left to itself VLC tries PulseAudio, which a system
service cannot reach because it has no desktop session, and then plays silently.

## Order

Set `RANDOM_MODE` at the top of `playlist-video.sh`:

| Mode | Order |
| --- | --- |
| `off` | Name order, then back to the top |
| `shuffle` | Shuffled, every video once, then shuffled again |
| `random` | A fresh independent pick each time, so a video can repeat and others may wait a while |

`off` and `shuffle` are VLC's own ordering. `random` is drawn with `shuf -r`, which
picks independently each time; `RANDOM_BATCH` (1000) is how many picks are lined up
before the sequence starts again.

The running order is built before playback rather than a video being chosen when one
is needed, which is why adding a video interrupts what is playing. See `TODO.md`.

Every file in the folder is tried, whatever its extension. Anything VLC cannot play is
logged and skipped. Subfolders and hidden files are ignored. Adding, removing or renaming
a video is noticed within a few seconds and the running order is rebuilt.

## One VLC, never restarted

VLC is started once, told to loop the whole running order, and kept alive for as long as
the service runs. It never reaches the end of the list and never exits, so **the screen
is never released and the picture never blinks** — not between videos, and not when the
order starts again.

The only thing that restarts it is the videos folder changing, which is checked every
few seconds. So adding a video costs one interruption, at the moment you add it, rather
than one every time the list goes round.

## Boot mode

**The Pi has to boot to the console**, or the desktop owns the screen and nothing
appears. `install` offers to set it, or:

```bash
sudo raspi-config nonint do_boot_target B1
```

## Stopping it from the Pi

**Press ESC, Q or Ctrl+C on the Pi's keyboard.** Start again with `./manage.sh start`.

Keys are listed in `playlist-video.trigger`. No blank lines in that file — `thd` logs a
parse error for each one.

## Notes

The kiosk runs from this folder; nothing is copied elsewhere, so editing
`playlist-video.sh` takes effect on the next start. Keep the folder where it is.

Logs: `journalctl -u playlist-video -b`

| File | What |
| --- | --- |
| `TODO.md` | Urgent fixes (the master volume, read-only), and known rough edges |
| `playlist-video.sh` | Finds the videos and plays them |
| `playlist-video.service` | Unit template; `install` points `ExecStart` here |
| `playlist-video.trigger` | Which keys stop playback |
| `manage.sh` | Install, start, stop, read-only, and the rest |
