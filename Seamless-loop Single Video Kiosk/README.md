# Seamless-loop Single Video Kiosk

Plays one video on an endless loop at boot, with no gap or flicker where it repeats.

ffmpeg repeats the file into a pipe and VLC plays that pipe, so the player never
reaches the end of the file and the loop has no gap.

## Setup

Put your video at `/home/pi/video-loop/myvideo.mp4`, then:

```bash
chmod +x manage.sh
./manage.sh install
./manage.sh start
```

It starts automatically at every boot from then on. No need for `sudo` — the script
asks for it when it needs it.

| Command | Does |
| --- | --- |
| `./manage.sh install` | Installs the script and service, enables it at boot |
| `./manage.sh uninstall` | Removes both |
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
  ffmpeg    running, 14.2% cpu
  vlc       running, 39.2% cpu, screen: yes
  video     png.m2ts
  board     49.4'C, no throttling or power trouble since boot
```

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

## Boot mode

**The Pi has to boot to the console.** Booting to the desktop leaves the compositor
owning the screen, and this service has no desktop session to draw into, so no video
appears. `install` offers to set this for you.

By hand it is `sudo raspi-config` → **System Options → Boot / Auto Login**:

| | Boots to |
| --- | --- |
| `B1` | Console — **what this needs** |
| `B2` | Desktop |

or without the menus: `sudo raspi-config nonint do_boot_target B1`

Logging in automatically is a separate setting, under **System Options → Auto Login**.
The video does not need it: the service starts on its own whether or not anyone logs in.

Note if you follow guides elsewhere: many describe a `B1`–`B4` list where `B2` is
"console autologin". That is an older `raspi-config` function (`do_boot_behaviour`,
still in the file) rather than the menu above, where `B2` means desktop. Setting `B2`
from an old guide would boot you to the desktop and the video would not start.

**The kiosk runs from this folder.** `kiosk-video.sh` is not copied anywhere, so editing
it takes effect on the next `./manage.sh start`. Keep the folder where it is: the
service points at it, and moving or deleting it breaks the kiosk.

To change the video path, edit `VIDEO_FILE` at the top of `kiosk-video.sh` and restart.

Logs: `journalctl -u kiosk-video -b`

## Sound

Two settings at the top of `kiosk-video.sh`. Uncomment the output you want:

```bash
AUDIO_DEVICE="plughw:CARD=Headphones,DEV=0"    # the 3.5mm headphone jack
#AUDIO_DEVICE="plughw:CARD=vc4hdmi,DEV=0"      # the HDMI cable
```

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

**There is no automatic switching.** The jack and HDMI are separate sound cards, so the
sound goes to whichever one is set here whether or not anything is plugged in. Plugging
headphones in does not move it.

Sound is pinned to ALSA on purpose: left to itself VLC tries PulseAudio, which a system
service cannot reach because it has no desktop session, and then plays silently.

## Stopping it from the Pi itself

**Press ESC, Q or Ctrl+C on the keyboard plugged into the Pi.** The video stops and you
get the login prompt. Start it again with `./manage.sh start`, or just reboot.

This works through `triggerhappy`, a small daemon that watches the keyboard devices
directly rather than going through the screen or a terminal — which is why it works when
pressing keys at the video does nothing. `install` sets it up.

Because it reads the keyboard directly, it does not matter what is on screen: while the
video is playing, typing `q` or `Ctrl+C` at a console stops it as well. Once stopped the
keys do nothing, so this only bites if you restart the kiosk and then keep typing on the
Pi's own keyboard.

Keys are listed in `kiosk-video.trigger`, one per line. Delete any you do not want, add
others using the kernel's names (`KEY_F12`, `KEY_SPACE`), then run `./manage.sh install`
again. Leave no blank lines in that file — `thd` logs a parse error for each one.

## Files

| File | What |
| --- | --- |
| `kiosk-video.sh` | Runs ffmpeg and VLC. Runs from here, not copied. |
| `kiosk-video.service` | Template for the unit. `install` writes it to `/etc/systemd/system/` with `ExecStart` pointing here. |
| `kiosk-video.trigger` | Which key stops the video. Installed to `/etc/triggerhappy/triggers.d/`. |
| `manage.sh` | Install, uninstall, start, stop. |
| `TODO.md` | Urgent fixes to make: the master volume, and read-only. |
