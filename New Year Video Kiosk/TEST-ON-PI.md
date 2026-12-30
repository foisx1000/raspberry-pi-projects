# Test on the real Pi (Zero W)

The kiosk has only run on a fake Pi, with no real Pi hardware. This checks what
the fake one cannot: smooth playback, the TV, the clock and the start at boot.

## Before you start

- The user on the Pi must be called `pi` (check with `whoami`).
- Raspberry Pi OS **Lite**, 32-bit: a Zero 1 cannot run 64-bit, and the kiosk
  starts VLC without a desktop.
- The Pi is on Wi-Fi with Internet. It has no clock of its own.

## 1. Get the branch

```bash
sudo apt update
sudo apt install -y git vlc netcat-openbsd python3
git clone -b NYE-2027 https://github.com/foisx1000/raspberry-pi-projects.git
cd "raspberry-pi-projects/New Year Video Kiosk"
```

Installing VLC takes a while on a Zero. If the repository is already on the Pi:
`git fetch && git switch NYE-2027 && git pull`.

## 2. Copy the videos from the Drive

- Regular videos go in `~/Videos/Loop/`.
- The countdown goes in `~/Videos/Countdown/`, renamed to exactly
  `Countdown_and_fireworks.mp4`. Do not leave a copy of it in `Loop`.
- MP4 (H.264), 1920x1080, 30 frames a second at most.
- The countdown we test with is last year's: its zero is at second 39
  (`COUNTDOWN_ZERO_AT`). We will set it again for the final video.

```bash
mkdir -p ~/Videos/Loop ~/Videos/Countdown
```

From your computer, for example:

```bash
scp *.mp4 pi@raspberrypi.local:Videos/Loop/
```

## 3. Set the time zone and start

```bash
sudo timedatectl set-timezone America/Toronto
timedatectl                 # "System clock synchronized: yes"
bash manage.sh install
bash manage.sh start
```

## 4. Check

Let a few videos play, full screen. Are they smooth?

Then start a stopwatch as you run:

```bash
bash manage.sh rehearsal 4     # pretends midnight is in 4 minutes
```

| Stopwatch | You should see |
|---|---|
| 1:00 to 2:00 | "3 minutes" flashing, big, with "avant minuit" under it |
| about 3:20 | the countdown starts by itself |
| 4:00 | the zero of the countdown (note how early or late it is) |
| about 8:10 | with last year's countdown, the regular videos come back, without it |

While it runs, watch for: stutter (mostly while the text flashes), text that is
cut off, a black screen or the text console between videos.

Last, unplug the Pi and plug it back in: the videos should start by themselves.

`bash manage.sh rehearsal` runs the whole 11 minutes, with "10 minutes" and
"5 minutes" too.

## 5. The web page

On a phone on the same Wi-Fi, open `http://raspberrypi.local:8080`. If it does
not open, use the Pi's address (`hostname -I`) with `:8080`. The buttons are in
French. Check that the time shown is right, then try "Suivante" (next
video) and a message with "Afficher 10 secondes" (show for 10 seconds).

"Test complet (11 min)" runs the whole midnight sequence. The list under the
time ticks each step when the Pi does it, and turns a line red if it did not.
A tick does not prove the TV shows it, so look at the screen too.

## 6. Tell us

- Smooth or not, with and without the text?
- Which address opened the web page?
- At what stopwatch time did the zero show?
- Will the router have Internet on December 31?
- Does the Wi-Fi reach the room of the party?
- Then copy what this prints: `bash manage.sh log`

After a change on our side: `git pull && bash manage.sh restart`.
