# New Year Video Kiosk

Plays shuffled videos on a Raspberry Pi. On December 31, local time, it
flashes "10 minutes", "5 minutes" and "3 minutes" (with "avant minuit" under
them) over the videos for one minute each, starts the countdown video so that
its zero falls at midnight, then goes back to the videos without it. The text
sizes suit 1080p videos.

## Setup

1. Connect a screen and sign in as `pi` on Raspberry Pi OS. Check the clock
   and time zone with `timedatectl`.
2. Install the player and create the media folders.

   ```bash
   sudo apt install vlc netcat-openbsd
   mkdir -p ~/Videos/Loop ~/Videos/Countdown
   ```

3. Put regular videos in `~/Videos/Loop/` and the countdown at
   `~/Videos/Countdown/Countdown_and_fireworks.mp4`. Then, at the top of
   `new-year-kiosk.sh`, set `COUNTDOWN_ZERO_AT` to the second of that video
   where its zero shows (now 39). The paths and warnings are set there too.
4. From this folder, enable playback at boot and start it now. Keep the
   folder in place after installing.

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
./manage.sh rehearsal 4             # Shorter: "3 minutes", then the countdown
./manage.sh status
./manage.sh log
./manage.sh restart                 # Reload videos and settings
./manage.sh stop
./manage.sh uninstall               # Stop and remove the boot service
```

See [AGENTS.md](AGENTS.md) for maintenance notes.
