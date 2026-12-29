# New Year Video Kiosk

Plays shuffled videos on a Raspberry Pi, switches to the countdown at 23:59
local time on December 31, then continues the playlist.

## Setup

1. Connect a screen and sign in as `pi` on Raspberry Pi OS. Check the clock
   and time zone with `timedatectl`.
2. Install the player and create the media folders.

   ```bash
   sudo apt install vlc netcat-openbsd
   mkdir -p ~/Videos/Loop ~/Videos/Countdown
   ```

3. Put regular videos in `~/Videos/Loop/` and the countdown at
   `~/Videos/Countdown/Countdown_and_fireworks.mp4`. To change the paths
   or start time, edit `new-year-kiosk.sh`.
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
./manage.sh status
./manage.sh log
./manage.sh restart                 # Reload videos and settings
./manage.sh stop
./manage.sh uninstall               # Stop and remove the boot service
```

See [AGENTS.md](AGENTS.md) for maintenance notes.
