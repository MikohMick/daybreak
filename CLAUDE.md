# Daybreak

macOS menu-bar app (Swift 5.10+/Swift 6, SwiftUI, macOS 14+) that finds the user's AI coding-agent sessions
(Claude Code now; Codex and Gemini CLI later) from their last workday and reopens each one in the terminal.

Read `docs/FORMATS.md` before touching any reader (the real session files on this Mac) and `docs/DECISIONS.md`
(where this project differs from the original guide, e.g. 5 am day boundaries instead of an idle gap).

Debug with the CLI: `cd Packages/DaybreakCore && swift run -c release daybreak-cli list` (add `--today` or `--all`).

## Ground rules
- All logic lives in `Packages/DaybreakCore`. The App target is a thin SwiftUI shell.
- Run `cd Packages/DaybreakCore && swift test` after every change to core logic. Never leave tests red.
- Build the app with `scripts/build-app.sh` (xcodegen + xcodebuild, then signs with this Mac's Apple Development
  certificate so macOS keeps its Automation/Accessibility permissions between builds). Run: `open build/Build/Products/Debug/Daybreak.app`.
  The user's everyday copy lives in /Applications: update it with `scripts/install-app.sh`.
- UI: native macOS only (user's request). System controls, SF Symbols, system accent colour, Liquid Glass via
  `.glassProminent` on macOS 26 with standard fallbacks. No custom colours, fonts or badges.
- Session files under `~/.claude` and `~/.codex` are READ-ONLY. Never write, move or delete them.
- Session formats are undocumented and change between versions: parse defensively, skip malformed lines, never
  crash on unknown fields or record types.
- Session files can be hundreds of MB. Never read a whole file: read the head (first ~64 KB) for the starting
  folder and the tail (last ~256 KB) for last activity, title, last prompt and model.
- Always shell-quote paths and arguments (paths contain spaces and apostrophes, and may be in iCloud Drive).
- `DRY_RUN=1`: launchers print the commands instead of opening terminals.
- `DAYBREAK_CLAUDE_DIR` / `DAYBREAK_CODEX_DIR` override the data roots (for tests and fixtures).
- No network calls. No analytics. No third-party dependencies except sindresorhus/KeyboardShortcuts.
- Small commits with clear messages after each working step.
- Test fixtures are synthetic. Never copy real session content into the repo.
