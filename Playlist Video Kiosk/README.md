# Playlist Video Kiosk

Plays every video in the `videos` folder, one after another, forever, starting at boot.
Any mix of codecs, resolutions and bitrates works.

For one video repeating with no gap, use
[Seamless-loop Single Video Kiosk](../Seamless-loop%20Single%20Video%20Kiosk/README.md).

## Setup

Put your videos in `videos/`, then:

```bash
chmod +x service.sh
./service.sh install
./service.sh start
```

It starts at every boot from then on. No `sudo` needed — the script asks when it needs
it.

| Command | Does |
| --- | --- |
| `./service.sh install` | Installs the service, enables it at boot |
| `./service.sh uninstall` | Removes it |
| `./service.sh start` | Starts it now |
| `./service.sh stop` | Stops it |
| `./service.sh restart` | Stops then starts it |
| `./service.sh log` | Shows the log for this boot |
| `./service.sh readonly` | Stops the SD card being written to |
| `./service.sh writable` | Undoes that |

Also answers to `setup`, `delete`, `remove`, `run`, `play`, `halt`, `reload`, `logs`,
`lock`/`protect` and `unlock`/`unprotect`.

## Surviving the plug being pulled

```bash
./service.sh readonly
sudo reboot
```

The system now runs from a read-only SD card with changes held in memory, so pulling the
plug cannot corrupt it. It also write-protects the boot partition.

The catch: nothing you change afterwards survives a reboot. To make changes:

```bash
./service.sh writable
sudo reboot
# change things, swap the video, whatever
./service.sh readonly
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

`VOLUME` (default `100%`) is applied before playing. The headphone jack sits around 78%
from cold, about 20 dB down, which sounds far too quiet.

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
| `random` | A random video each time, so one can repeat and others may wait a while |

Every file in the folder is tried, whatever its extension. Anything VLC cannot play is
logged and skipped. Subfolders and hidden files are ignored. The folder is re-read each
time round, so adding or removing videos needs no restart.

## Boot mode

**The Pi has to boot to the console**, or the desktop owns the screen and nothing
appears. `install` offers to set it, or:

```bash
sudo raspi-config nonint do_boot_target B1
```

## Stopping it from the Pi

**Press ESC, Q or Ctrl+C on the Pi's keyboard.** Start again with `./service.sh start`.

Keys are listed in `playlist-video.trigger`. No blank lines in that file — `thd` logs a
parse error for each one.

## Notes

The kiosk runs from this folder; nothing is copied elsewhere, so editing
`playlist-video.sh` takes effect on the next start. Keep the folder where it is.

Logs: `journalctl -u playlist-video -b`

| File | What |
| --- | --- |
| `playlist-video.sh` | Finds the videos and plays them |
| `playlist-video.service` | Unit template; `install` points `ExecStart` here |
| `playlist-video.trigger` | Which keys stop playback |
| `service.sh` | Install, uninstall, start, stop |
