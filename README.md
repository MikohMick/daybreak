# Daybreak

**Reopen yesterday's Claude Code sessions in one click.**

Every morning: open Terminal, `cd` into each project, `claude --resume`, find the right session, repeat.
Daybreak is a small native macOS menu-bar app that does that for you.

![The Daybreak panel](docs/screenshots/1-panel.png)

## What it does

- **Lives in your menu bar.** Click the icon or press **⌥⌘R** to see the sessions you worked on yesterday:
  project, session title, model, time and your last message.
- **Tick what you want, press Resume.** They open as **tabs in one Terminal window**, each continuing its
  conversation.
- **Never opens a session twice.** Sessions that are already running are marked; **Show** jumps to their tab.
  Start with one, add more later: they join the same window.
- **Tabs are named after the project**, not a session ID.
- **A once-a-day "Good Morning" reminder** when you come back to your Mac.
- **Days run 5 am to 5 am**, so late-night work counts as the day before.
- **Native and private.** SwiftUI, follows macOS design. Daybreak only reads `~/.claude` on your Mac and makes
  no network calls.

| | |
|---|---|
| ![Morning reminder](docs/screenshots/2-morning-reminder.png) | ![Tabs](docs/screenshots/3-tabs.png) |

![Settings](docs/screenshots/4-settings.png)

## Install

**Requirements:** macOS 14 or later, and [Claude Code](https://docs.anthropic.com/en/docs/claude-code) installed.

1. Download `Daybreak-x.y.z.zip` from [Releases](../../releases) and unzip it.
2. Move **Daybreak.app** into **Applications** and open it.
3. Daybreak isn't notarised by Apple yet, so macOS will say it can't verify the app. Open
   **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to Daybreak, and confirm.
   (Or in Terminal: `xattr -dr com.apple.quarantine /Applications/Daybreak.app`.)

The first time you resume sessions, macOS asks for:

- **Automation → Terminal**, so Daybreak can open your sessions.
- **Accessibility**, so it can open them as tabs (Terminal has no other way to open a tab from an app).
  Without it, sessions open as separate windows.
- **Notifications**, for the morning reminder (optional).

In **Settings** (⋯ → Settings…) you can turn on **Open at login**, change the terminal, and set when your day
starts. iTerm2 and Warp are supported too, but less tested than Terminal.

## Build from source

```sh
brew install xcodegen
git clone <this repo> && cd daybreak
./scripts/build-app.sh            # builds build/Build/Products/Debug/Daybreak.app
open build/Build/Products/Debug/Daybreak.app
```

The logic lives in a Swift package with tests:

```sh
cd Packages/DaybreakCore
swift test
swift run -c release daybreak-cli list      # the sessions Daybreak would show
swift run -c release daybreak-cli resume --dry-run
```

`docs/FORMATS.md` describes Claude Code's session files and `docs/DECISIONS.md` the design choices.

## How it works

Claude Code keeps each session in `~/.claude/projects/<folder>/<session-id>.jsonl`. Daybreak reads only the start
and end of each file (they can be hundreds of MB), finds the folder the session started in, its title, model and
your last message, and groups sessions into days. Resuming runs, in a new tab:

```sh
cd '<project folder>' && claude --resume '<session id>'
```

## Daybreak Pro (coming soon)

Any date range (last 7 or 30 days, custom dates), search, Codex and Gemini CLI support, and pinned projects.
Interested? [Join the waitlist](https://tally.so/r/Kp1gpz).

## License

MIT. See [LICENSE](LICENSE).
