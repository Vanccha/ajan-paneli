#!/bin/zsh
# Removes the hooks, quits the app and moves it to the Trash.
cd "${0:A:h}"
python3 hooks.py remove
APP="/Applications/Agent Panel.app"
[ -d "$APP" ] && "$APP/Contents/MacOS/AgentPanel" --login-off
pkill -x AgentPanel
[ -d "$APP" ] && mv "$APP" ~/.Trash/"Agent Panel $(date +%H%M%S).app"
echo "Removed."
