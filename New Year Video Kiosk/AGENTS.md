# New Year Video Kiosk

The original player and command notes came from the repository's ignored
`tmp/` folder. `new-year-commands.txt` records the old standalone helpers.
Keep their control filenames compatible with existing Pi installations.

The player and manage.sh use the same kiosk_controls directory beside the
script. VLC stays open while the script adds and removes the countdown through
its local control port. Keep the countdown outside the shuffled video folder.

The script clears its countdown markers on startup. Restarting after the
trigger time on December 31 can play the countdown again.
