#!/bin/zsh
# Builds Deckless, installs it to Applications and connects it to Claude Code.
set -e
cd "${0:A:h}"
command -v swiftc >/dev/null || { echo "Install the Xcode Command Line Tools first:  xcode-select --install"; exit 1; }
APP="${APPS:-/Applications}/Deckless.app"
echo "Building…"
./build.sh
[ -n "$INSTALL_ONLY" ] || pkill -x Deckless || true
ditto Deckless.app "$APP"
echo "Installed: $APP"
python3 hooks.py install
[ -n "$INSTALL_ONLY" ] || open "$APP"
echo "Ready. Start a Claude Code session and it shows up in the panel."
