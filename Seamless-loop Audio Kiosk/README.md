# Seamless-loop Audio Kiosk

Plays one audio file on an endless loop at boot, with no gap or click where it repeats.

ffmpeg repeats the file into a pipe and VLC plays that pipe, so the player never reaches
the end of the file and never seeks back.

It never touches the screen, so it runs happily alongside a video kiosk or a desktop.

## Setup

Put your audio next to `audio-loop.sh`, set `AUDIO_FILE` to its name, then:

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

## Use FLAC or WAV, not MP3

MP3 and AAC carry padding at both ends of the file, and copying the file cannot remove
it, so you hear a click every time round. Measured on a Pi, recording the actual audio
output over 8 loops of a one-second tone:

| Format | Gaps heard |
| --- | --- |
| FLAC | none |
| WAV | none |
| MP3 | one per loop |

`audio-loop.sh` warns in the log if the file is a format that will click. To convert:

```bash
ffmpeg -i yours.mp3 -c:a flac yours.flac
```

The file also has to loop as *content*: the sound should be at the same level at the
start and end, ideally cut at a silent point or a zero crossing. Nothing in software can
hide a join that does not join.

## Sound

Two settings at the top of `audio-loop.sh`. Uncomment the output you want:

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

There is no automatic switching: the sound goes to whichever device is named here whether
or not anything is plugged in. Run `aplay -L` for the full list.

## Why not just tell VLC to loop

Because it leaves an audible hole. Recorded from the Pi's own output, `cvlc --loop` on a
one-second FLAC gave about **220 ms of silence at every loop**. Through the pipe, the
same file measured zero gaps across twelve loops.

## Surviving the plug being pulled

```bash
./manage.sh readonly
sudo reboot
```

The SD card stops being written to, so pulling the plug cannot corrupt it. Nothing you
change afterwards survives a reboot, so to make changes: `writable`, reboot, change,
`readonly`, reboot.

## Notes

The kiosk runs from this folder; nothing is copied elsewhere, so editing
`audio-loop.sh` takes effect on the next start. Keep the folder where it is.

There is no keyboard shortcut to stop it, unlike the video kiosks. They need one because
the video covers the console; here the console stays usable, and a global hotkey would
stop the sound whenever you happened to type that key. Use `./manage.sh stop`.

Logs: `journalctl -u audio-loop -b`

| File | What |
| --- | --- |
| `audio-loop.sh` | Runs ffmpeg and VLC |
| `audio-loop.service` | Unit template; `install` points `ExecStart` here |
| `manage.sh` | Install, start, stop, read-only, and the rest |
| `TODO.md` | Urgent fixes to make: the master volume, and read-only |
