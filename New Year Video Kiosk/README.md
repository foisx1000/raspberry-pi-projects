# New Year Video Kiosk

Plays shuffled videos on a Raspberry Pi. On December 31, local time, it
flashes "10 minutes", "5 minutes" and "3 minutes" (with "avant minuit" under
them) over the videos for one minute each, starts the countdown video so that
its zero falls at midnight, then goes back to the videos without it. The text
sizes suit 1080p videos.

## Setup

1. Connect a screen and sign in as `pi` on Raspberry Pi OS. Check the clock
   and time zone with `timedatectl`.
2. Create the media folders.

   ```bash
   mkdir -p ~/Videos/Loop ~/Videos/Countdown
   ```

3. Put regular videos in `~/Videos/Loop/` and the countdown at
   `~/Videos/Countdown/Countdown_and_fireworks.mp4`. Then, at the top of
   `new-year-kiosk.sh`, set `COUNTDOWN_ZERO_AT` to the second of that video
   where its zero shows (now 39). The paths and warnings are set there too.
4. From this folder, install and start. `install` adds VLC and the other
   packages the kiosk needs (Internet needed, several minutes on a Zero) and
   enables playback at boot. Keep the folder in place after installing.

   ```bash
   chmod +x manage.sh
   ./manage.sh install
   ./manage.sh start
   ```

## Controls

Run these from the same folder on the Pi, including over SSH.

```bash
./manage.sh text "Happy New Year!"  # Show for 10 seconds
./manage.sh clear                   # Clear the message
./manage.sh skip                    # Skip the current video
./manage.sh countdown               # Play the countdown now
./manage.sh rehearsal               # Pretend midnight is in 11 minutes
./manage.sh status
./manage.sh log
./manage.sh restart                 # Reload videos and settings
./manage.sh stop
./manage.sh uninstall               # Stop and remove the boot service
```

## Surviving the plug being pulled

Set everything up first (Wi-Fi of the party place, time zone, videos, kiosk):
once the SD card is protected, changes are forgotten at the next restart.

```bash
./manage.sh readonly   # needs Internet, several minutes on a Zero
sudo reboot
./manage.sh status     # SD card: protected now, protected after the next restart
```

To change something later:

```bash
./manage.sh writable
sudo reboot
# make the change
./manage.sh readonly
sudo reboot
```

A Pi that restarts without Internet has a wrong time: the countdown then has to
be started by hand, from the web page or with `./manage.sh countdown`.

## Web page

From a phone or a computer on the same Wi-Fi, open
`http://raspberrypi.local:8080`, or the Pi's address (`hostname -I`) with
`:8080`. It shows the Pi's time, whether the countdown is in progress, and a list
of what the kiosk did around midnight (each warning, then the countdown). It
has buttons for the countdown, the next video, a message and a rehearsal
("Tests"). There is no password: anyone on that Wi-Fi can use it.

See [AGENTS.md](AGENTS.md) for maintenance notes.
