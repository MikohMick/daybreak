# Session file formats

Checked on 2026-11-29 against the real files on this Mac. Formats are undocumented and change between
versions, so re-check this page when an agent updates and something stops showing up.

## Claude Code (version 2.1.332)

### Where the files are

```
~/.claude/projects/<encoded-start-folder>/<session-uuid>.jsonl
```

- One file per session, named after the session ID. Each line is one JSON object (a "record").
- **Only `*.jsonl` directly inside a project folder are sessions.** Nested folders hold other tools' data
  (e.g. `<folder>/vercel-plugin/skill-injections.jsonl`). Ignore anything deeper than one level.
- Some project folders contain no session files at all (only plugin data). Skip them.
- **Don't decode the folder name.** The encoding is lossy (`/`, spaces and `.` all become `-`), and other tools
  create folders with a different encoding (some keep the spaces). Read the folder from inside the file.
- Old sessions are deleted automatically. Claude Code's `cleanupPeriodDays` setting is not set here, so the
  default applies (about 30 days). On this Mac only 5 session files exist.
- Files are big: 1 MB to 260 MB here. Read the head and the tail, never the whole file.

### Sessions are long-running

A session often lasts weeks: the user resumes the same session every day (examples here run 1–29 Nov). So
"yesterday's sessions" means "sessions with activity in the last workday", not "sessions started yesterday".
`derived-from` records mean a session was continued from earlier ones; it still has one session ID.

### Record types we use

Every record has `type`. Most have `sessionId`. There are 20+ other types (`attachment`, `api-request`,
`cost-state`, `file-history-snapshot`, …): ignore them.

| Need | Where to find it |
|---|---|
| Session ID | `sessionId` on any record (equals the file name). Use it for `claude --resume <id>`. |
| **Start folder** (where to `cd` before resuming) | The **first** `cwd` in the file. The `cwd` changes during a session (e.g. `…/My App` → `…/My App/web`). The session is stored under the start folder, and `--resume` only finds it from there. |
| Last activity | The last `timestamp` on a `user` or `assistant` record (ISO 8601 UTC with milliseconds, e.g. `2026-11-28T21:41:39.834Z`). Fall back to the file's modification time. |
| Start time | The first `timestamp` on a `user` or `assistant` record. |
| Title | The **last** `ai-title` record: `{"type":"ai-title","aiTitle":"…","sessionId":"…"}`. Short (about 3–8 words). Rewritten often, so take the latest. |
| Last prompt | The **last** `last-prompt` record: `{"type":"last-prompt","lastPrompt":"…","leafUuid":"…","sessionId":"…"}`. Already the user's own text. Also the first line of the file. |
| Model | `message.model` on the last `assistant` record, e.g. `claude-opus-5-5`. Skip `<synthetic>`. Also `requestedModel` on assistant records. |
| Last reply snippet | The last `text` part in `message.content` of the last `assistant` record (skip `thinking` and `tool_use` parts). |
| Git branch | `gitBranch` on user/assistant records (optional extra). |
| Sub-agent traffic | `isSidechain: true`. None appear in these files, but filter them anyway. |

### Which `user` records are really the user

`type: "user"` is used for much more than typed prompts. In the files here:

| Kind | How to recognise it | Typed by the user? |
|---|---|---|
| Typed prompt | `message.content` is a string that doesn't start with `<` | Yes |
| Typed prompt with images | `message.content` is a list of `text`/`image` parts, no `tool_result` | Yes |
| Tool result | `message.content` list contains a `tool_result` part | No (most user records) |
| Slash command / local output | content string starts with `<` (e.g. `<command-name>`, `<local-command-stdout>`) | No |
| Meta | `isMeta: true` | No |

Prefer the `last-prompt` record for "last prompt"; use these rules only as a fallback.

### Example records (redacted)

```json
{"type":"last-prompt","lastPrompt":"check analytics","leafUuid":"…","sessionId":"1a2b3c4d-…"}
{"type":"user","isSidechain":false,"cwd":"/Users/<you>/Desktop/Projects/My App","sessionId":"1a2b3c4d-…","timestamp":"2026-11-29T06:39:43.484Z","message":{"role":"user","content":"check analytics"},"gitBranch":"master","version":"2.1.332","entrypoint":"cli","userType":"external","uuid":"…","parentUuid":"…"}
{"type":"assistant","isSidechain":false,"cwd":"…","sessionId":"1a2b3c4d-…","timestamp":"…","message":{"role":"assistant","model":"claude-opus-5-5","content":[{"type":"thinking","thinking":"…"},{"type":"text","text":"…"}]},"requestedModel":"claude-opus-5-5"}
{"type":"ai-title","aiTitle":"My app analytics check","sessionId":"1a2b3c4d-…"}
```

### Resume command (from `claude --help`, version 2.1.332)

```
cd '<start folder>' && claude --resume <session-id>
```

- `--resume <session-id>` (`-r`) continues that session. Run it from the start folder.
- `--continue` (`-c`) continues the most recent session in the current folder (not useful for us: we know the ID).
- `--fork-session` with `--resume` makes a new session ID instead of continuing the old one (not used).
- `--model <m>` can force the model. Not needed for resuming: the session keeps its own model setting.

## Codex

Not installed on this Mac (`~/.codex/sessions` doesn't exist and `codex` isn't on the PATH). Expected layout,
**unverified**: `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`, first line a session-meta record with the
session ID and `cwd`, resumed with `codex resume <id>`. Install Codex and verify before writing its reader.

## Gemini CLI

Not checked yet (later version).
