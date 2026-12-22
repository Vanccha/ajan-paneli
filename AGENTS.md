# Installing Deckless for a user

Deckless is a macOS panel that shows the user's Claude Code sessions. These are the steps to install it when they ask you to.

1. **Check the Mac.** `sw_vers -productVersion` must be 14 or later. `xcode-select -p` must print a path; if it fails, ask the user to run `xcode-select --install`, finish the dialog, and tell you when it is done.
2. **Get the code** and enter the folder:
   ```bash
   git clone https://github.com/Vanccha/deckless.git
   cd deckless
   ```
3. **Install.** This takes about a minute and asks no questions:
   ```bash
   ./install.sh
   ```
   It builds the app, copies it to Applications, backs up `~/.claude/settings.json`, adds the hooks to it and opens the app. It does not change other settings.
4. **Check it.** `pgrep -x Deckless` prints a process id when the app is running.
5. **Tell the user:**
   - Their open sessions show up as small characters in the top right corner of the screen. The panel hides when no session is open.
   - Hover over the characters and press the arrows to expand the panel.
   - The first time they click a Terminal agent, macOS asks to let Deckless control Terminal. Allowing it lets Deckless bring the exact window forward.
   - To start it with the Mac, right-click the character in the menu bar and choose "Start with Mac".

To update, run `git pull` and `./install.sh` again. To remove it, run `./uninstall.sh`.

## Working on the code

The app is one file, `main.swift`, with no dependencies. `./build.sh` builds it and `./test.sh` runs every test. Run the tests before you commit.
