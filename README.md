<p align="center"><img src="docs/logo.png" width="128" alt="Deckless icon"></p>
<h1 align="center">Deckless</h1>
<p align="center">A small macOS panel that shows your Claude Code sessions live, right on your desktop.<br>
Which one is working, which one is done, which one needs you: at a glance.</p>
<p align="center"><img src="docs/demo.gif" width="470" alt="Deckless in action"></p>

## Why?

Run a few agents at once and you end up touring your windows: is this one done, is that one waiting for my permission?
Some people buy a Stream Deck for this. Deckless does the job in the corner of your screen, no deck required. Hence the name.

## Features

- **Live status:** a working agent types on its laptop, one that needs you jumps and waves, a finished one smiles, a failed one lies on its back and an idle one sleeps.
- **Subagents on strings:** an agent that manages others shows how many. Click the number and they unfold as smaller cards hanging under it. Click a card to see its task, what it is doing, its latest steps and, when it is done, its result.
- **Hide what you are done with:** hover over a card and press the close button. The session stays open, and its card comes back when it works again or needs you.
- **Compact view:** shrink the panel and only the characters stay on your desktop.
- **Color is the project, character is the agent:** pick from 8 colors and 6 characters, and drag the tiles into any order.
- **Click to jump:** in Terminal, only that agent's window and tab come to the front.
- **Sounds:** when an agent needs permission, and when one finishes while you are in another app.
- **Light:** the graphics layer plays the animations. With 6 agents it measured under 1% CPU.

<p align="center"><img src="docs/compact.png" width="350" alt="Compact view"></p>
<p align="center"><img src="docs/subagent.png" width="390" alt="Details of a subagent"></p>
<p align="center"><img src="docs/customize.png" width="390" alt="Customizing a tile"></p>

## Install

### Let your agent do it

Send this to Claude Code:

```
Install Deckless on my Mac: https://github.com/Vanccha/deckless
```

It finds everything it needs in [AGENTS.md](AGENTS.md).

### Or do it yourself

You need macOS 14 or later, [Claude Code](https://code.claude.com/docs) and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Vanccha/deckless.git
cd deckless
./install.sh
```

`install.sh` builds the app, puts it in Applications, backs up `~/.claude/settings.json` and adds the hooks. It leaves your other settings alone.
To start it with your Mac, right-click the character in the menu bar. The first time you click a Terminal agent, macOS asks for permission to control Terminal.

To remove it: `./uninstall.sh`

## How it works

```
Claude Code ── hooks ──► local Unix socket ──► Deckless
            ◄── claude agents --json ─────────
```

Hooks report every change right away. `claude agents --json` lists the open sessions and repairs any state that was missed.

**Privacy:** the panel makes no network connections. Events pass through a local socket that only your user can reach, and are never written to disk.
When the panel is closed, the hooks exit without doing anything.

## Known limits

- Cloud sessions and sessions on other computers do not show up.
- Jumping to the exact window works in macOS Terminal only; for other apps, the app itself comes forward.
- In the Claude desktop app, an agent can keep showing "Needs you" after you allow a command, until that command finishes.

## Development

`./Deckless.app/Contents/MacOS/Deckless --demo` opens a panel with sample teams, handy for trying the interface. `./build.sh` builds it and `./test.sh` runs every test. The whole app lives in [main.swift](main.swift) and has no dependencies.

It is an early version. Ideas and bug reports are welcome in [Issues](https://github.com/Vanccha/deckless/issues).

---

*Independent project, not affiliated with Anthropic or Elgato. "Claude" is a trademark of Anthropic and "Stream Deck" is a trademark of Elgato (Corsair).*

[MIT license](LICENSE)
