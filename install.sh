#!/bin/zsh
# Builds Deckless, installs it to Applications and connects it to Claude Code.
set -e
cd "${0:A:h}"
command -v swiftc >/dev/null || { echo "Install the Xcode Command Line Tools first:  xcode-select --install"; exit 1; }
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || { echo "Deckless needs macOS 14 or later."; exit 1; }
DIR="${APPS:-/Applications}"
[ -w "$DIR" ] || { DIR="$HOME/Applications"; mkdir -p "$DIR"; }
APP="$DIR/Deckless.app"
echo "Building…"
./build.sh
[ -n "$INSTALL_ONLY" ] || pkill -x Deckless || true
ditto Deckless.app "$APP"
echo "Installed: $APP"
python3 hooks.py install
# Remember where claude lives: apps do not see your shell's PATH.
CLAUDE="$(whence -p claude || true)"
[ -x "$CLAUDE" ] && defaults write io.github.vanccha.deckless claudePath "$CLAUDE"
[ -n "$INSTALL_ONLY" ] || open "$APP"
echo "Ready. Start a Claude Code session and it shows up in the panel."
