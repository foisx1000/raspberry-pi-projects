# Test on the real Pi (Zero W)

The kiosk has only run on a fake Pi, with no real Pi hardware. This checks what
the fake one cannot: smooth playback, the TV, the clock and the start at boot.

## Before you start

- The user on the Pi must be called `pi` (check with `whoami`).
- Raspberry Pi OS **Lite**, 32-bit: a Zero 1 cannot run 64-bit, and the kiosk
  starts VLC without a desktop.
- The Pi is on Wi-Fi with Internet. It has no clock of its own.
- The party Pi will be unplugged without a shutdown: finish with steps 6 and 7.

## 1. Get the branch

```bash
sudo apt update
sudo apt install -y git
git clone -b NYE-2027 https://github.com/foisx1000/raspberry-pi-projects.git
cd "raspberry-pi-projects/New Year Video Kiosk"
```

If the repository is already on the Pi:
`git fetch && git switch NYE-2027 && git pull`.

## 2. Copy the videos from the Drive

- Regular videos go in the kiosk's `videos/pool/` folder.
- The countdown goes in `videos/countdown/`, renamed to exactly
  `Countdown_and_fireworks.mp4`. Do not leave a copy of it in `pool/`.
- MP4 (H.264), 1920x1080, 30 frames a second at most.
- The countdown we test with is last year's: its zero is at second 39
  (`COUNTDOWN_ZERO_AT`). We will set it again for the final video.

From your computer, for example:

```bash
scp *.mp4 pi@raspberrypi.local:
```

Then on the Pi, from the kiosk folder:

```bash
mv ~/*.mp4 videos/pool/
mv videos/pool/Countdown_and_fireworks.mp4 videos/countdown/
```

**Videos already in `~/Videos`** (set up with an earlier version)? The kiosk no
longer looks there. Move them once, then restart it. If the card is already
protected, first run `bash manage.sh writable` and `sudo reboot` (step 7).

```bash
mv ~/Videos/Loop/* videos/pool/
mv ~/Videos/Countdown/* videos/countdown/
bash manage.sh restart
```

## 3. Set the time zone and start

```bash
sudo timedatectl set-timezone America/Toronto
timedatectl                 # "System clock synchronized: yes"
bash manage.sh install      # adds VLC and the rest: several minutes on a Zero
bash manage.sh start
```

## 4. Check

Let a few videos play, full screen. Are they smooth?

Then start a stopwatch as you run:

```bash
bash manage.sh rehearsal       # pretends midnight is in 11 minutes
```

| Stopwatch | You should see |
|---|---|
| 1:00 to 2:00 | "10 minutes" flashing, big, with "avant minuit" under it |
| 6:00 to 7:00 | "5 minutes" |
| 8:00 to 9:00 | "3 minutes" |
| about 10:20 | the countdown starts by itself |
| 11:00 | the zero of the countdown (note how early or late it is) |
| about 15:10 | with last year's countdown, the regular videos come back, without it |

While it runs, watch for: stutter (mostly while the text flashes), text that is
cut off, a black screen or the text console between videos.

Last, run `sudo reboot`: the videos should start by themselves. Do not pull
the plug before step 7.

## 5. The web page

On a phone on the same Wi-Fi, open `http://raspberrypi.local:8080`. If it does
not open, use the Pi's address (`hostname -I`) with `:8080`. The buttons are in
French. Check that the time shown is right, then try "Suivante" (next
video) and a message with "Afficher 10 secondes" (show for 10 seconds).

"Test complet (11 min)" runs the whole midnight sequence. The list under the
time ticks each step when the Pi does it, and turns a line red if it did not.
A tick does not prove the TV shows it, so look at the screen too.

## 6. Save the party Wi-Fi

The Pi must know the "Fois 1000" network **before** step 7, or it forgets it at
each restart. This saves it without leaving the network you are on. Replace
`THE-PASSWORD`, and never write the real one in the repository.

```bash
sudo nmcli connection add type wifi ifname wlan0 con-name "Fois 1000" ssid "Fois 1000" wifi-sec.key-mgmt wpa-psk wifi-sec.psk "THE-PASSWORD"
```

To check it, switch the router on and run `sudo nmcli connection up "Fois 1000"`.
Your SSH session drops until your computer is on that network too.

## 7. Protect the SD card (last)

Once protected, the Pi can be unplugged at any time. Anything changed afterwards
is forgotten at the next restart, so first finish steps 1 to 6 and put the final
videos on. This needs Internet and takes several minutes on a Zero.

```bash
bash manage.sh readonly
sudo reboot
```

After the restart:

```bash
bash manage.sh status        # SD card: protected now, protected after the next restart
bash manage.sh rehearsal     # run the test once more, protected
```

Then unplug the Pi and plug it back in. The videos should start, the web page
should open and show the right time.

To change something later (`git pull`, a new video):

```bash
bash manage.sh writable
sudo reboot
# make the change
bash manage.sh readonly
sudo reboot
```

**On the night:** a Pi that restarts without Internet has a wrong time (the web
page shows it). Then start the countdown by hand with "Lancer", when its zero
will fall at midnight: at 23:59:21 with last year's video.

## 8. Tell us

- Smooth or not, with and without the text?
- Which address opened the web page?
- At what stopwatch time did the zero show?
- Will the router have Internet on December 31?
- Does the Wi-Fi reach the room of the party?
- After unplugging the protected Pi, did the videos and the right time come back?
- Then copy what these print: `bash manage.sh status` and `bash manage.sh log`

After a change on our side: `git pull`, `bash manage.sh install`, then
`bash manage.sh restart`. If the card is protected, run `bash manage.sh writable`
and `sudo reboot` first, and protect it again afterwards (step 7).
