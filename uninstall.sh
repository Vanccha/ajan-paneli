#!/bin/zsh
# Removes the hooks, quits the app and moves it to the Trash.
cd "${0:A:h}"
python3 hooks.py remove
APP="/Applications/Deckless.app"
[ -d "$APP" ] || APP="$HOME/Applications/Deckless.app"
[ -d "$APP" ] && "$APP/Contents/MacOS/Deckless" --login-off
pkill -x Deckless
[ -d "$APP" ] && mv "$APP" ~/.Trash/"Deckless $(date +%H%M%S).app"
echo "Removed."
