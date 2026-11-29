#!/usr/bin/env python3
"""Writes synthetic Claude Code session files for DaybreakCore's tests.

Everything here is made up: no real session content. The shapes follow docs/FORMATS.md.
Tests treat "now" as 2026-11-28 08:30 local time; the last workday is Thursday 2026-11-27.

Run from the repo root:  python3 tools/make_fixtures.py
"""
import json
import pathlib
import shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent / "Packages/DaybreakCore/Tests/DaybreakCoreTests/Fixtures/claude"
PROJECTS = ROOT / "projects"
VERSION = "2.1.332"


def encode(path: str) -> str:
    # How Claude Code names project folders: lossy, every non-alphanumeric character becomes "-".
    return "".join(ch if ch.isalnum() else "-" for ch in path)


def base(kind, session, cwd, ts, **extra):
    return {"parentUuid": None, "isSidechain": False, "type": kind, "timestamp": ts, "userType": "external",
            "entrypoint": "cli", "cwd": cwd, "sessionId": session, "version": VERSION, "gitBranch": "main",
            "uuid": f"{session[:8]}-{ts}", **extra}


def user(session, cwd, ts, text, **extra):
    return base("user", session, cwd, ts, message={"role": "user", "content": text}, **extra)


def tool_result(session, cwd, ts):
    return base("user", session, cwd, ts, message={"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "toolu_x", "content": "ok"}]})


def assistant(session, cwd, ts, text, model="claude-opus-5-5", **extra):
    return base("assistant", session, cwd, ts, requestedModel=model, message={
        "role": "assistant", "model": model, "type": "message", "content": [
            {"type": "thinking", "thinking": "(thinking)"},
            {"type": "tool_use", "id": "toolu_x", "name": "Bash", "input": {"command": "ls"}},
            {"type": "text", "text": text}]}, **extra)


def write(start_folder: str, session: str, records: list, raw_lines=()):
    folder = PROJECTS / encode(start_folder)
    folder.mkdir(parents=True, exist_ok=True)
    lines = [json.dumps(r) for r in records] + list(raw_lines)
    (folder / f"{session}.jsonl").write_text("\n".join(lines) + "\n")


def main():
    shutil.rmtree(ROOT, ignore_errors=True)

    # 1. Folder with spaces; the cwd moves into a subfolder; meta, slash-command, sidechain and tool-result
    #    records that must not count as the last prompt; one malformed line; title rewritten twice.
    s1, f1 = "11111111-1111-4111-8111-111111111111", "/Users/demo/Desktop/My Projects/Coffee Shop"
    write(f1, s1, [
        {"type": "last-prompt", "lastPrompt": "add a menu page", "leafUuid": "x", "sessionId": s1},
        {"type": "file-history-snapshot", "messageId": "m", "snapshot": {}, "isSnapshotUpdate": False},
        user(s1, f1, "2026-11-27T06:02:00.000Z", "add a menu page"),
        assistant(s1, f1, "2026-11-27T06:03:10.000Z", "I'll start with the layout."),
        {"type": "ai-title", "aiTitle": "Coffee shop menu page", "sessionId": s1},
        tool_result(s1, f1 + "/web", "2026-11-27T09:15:00.000Z"),
        user(s1, f1 + "/web", "2026-11-27T13:40:00.000Z", "<command-name>/clear</command-name>"),
        user(s1, f1 + "/web", "2026-11-27T13:41:00.000Z", "Caveat: local command output", isMeta=True),
        user(s1, f1 + "/web", "2026-11-27T14:05:00.000Z", "fix the checkout button colour"),
        assistant(s1, f1 + "/web", "2026-11-27T14:06:30.000Z", "Fixed: the button now uses the brand green."),
        user(s1, f1 + "/web", "2026-11-27T14:07:00.000Z", "sub-agent chatter", isSidechain=True),
        {"type": "last-prompt", "lastPrompt": "fix the checkout button colour", "leafUuid": "y", "sessionId": s1},
        {"type": "ai-title", "aiTitle": "Coffee shop menu and checkout fixes", "sessionId": s1},
        {"type": "cost-state", "sessionId": s1, "totalCostUSD": 1.23},
    ], raw_lines=['{"type": "user", "cwd": "/broken', ""])

    # 2. A second session in the same folder: must stay a separate row with its own ID.
    s2 = "22222222-2222-4222-8222-222222222222"
    write(f1, s2, [
        {"type": "last-prompt", "lastPrompt": "write the README", "leafUuid": "x", "sessionId": s2},
        user(s2, f1, "2026-11-27T11:00:00.000Z", "write the README"),
        assistant(s2, f1, "2026-11-27T11:04:00.000Z", "README written.", model="claude-sonnet-5-5"),
        {"type": "ai-title", "aiTitle": "Coffee shop README", "sessionId": s2},
    ])

    # 3. Late night across midnight (23:48 -> 00:30 UTC): still the same workday.
    s3, f3 = "33333333-3333-4333-8333-333333333333", "/Users/demo/Code/api"
    write(f3, s3, [
        {"type": "last-prompt", "lastPrompt": "run the migration", "leafUuid": "x", "sessionId": s3},
        user(s3, f3, "2026-11-27T20:48:00.000Z", "add rate limiting"),
        assistant(s3, f3, "2026-11-27T20:50:00.000Z", "Added a limiter."),
        user(s3, f3, "2026-11-27T23:48:00.000Z", "run the migration"),
        assistant(s3, f3, "2026-11-28T00:30:00.000Z", "Migration done, 3 tables updated."),
        {"type": "ai-title", "aiTitle": "API rate limiting", "sessionId": s3},
    ])

    # 4. Apostrophe and unicode in the folder name.
    s4, f4 = "44444444-4444-4444-8444-444444444444", "/Users/demo/Desktop/Mick's Stuff/Idées ☕"
    write(f4, s4, [
        user(s4, f4, "2026-11-27T08:00:00.000Z", "brainstorm names"),
        assistant(s4, f4, "2026-11-27T08:01:00.000Z", "Here are ten names."),
    ])  # no ai-title or last-prompt record: fall back to the typed prompt

    # 5. A long-running session that started weeks ago but was active yesterday.
    s5, f5 = "55555555-5555-4555-8555-555555555555", "/Users/demo/Code/long-runner"
    write(f5, s5, [
        {"type": "last-prompt", "lastPrompt": "deploy it", "leafUuid": "x", "sessionId": s5},
        {"type": "derived-from", "v": 1, "sessionId": s5, "sessions": ["older-id"]},
        user(s5, f5, "2026-11-01T09:00:00.000Z", "start the project"),
        assistant(s5, f5, "2026-11-01T09:05:00.000Z", "Project set up."),
        user(s5, f5, "2026-11-27T16:20:00.000Z", "deploy it"),
        assistant(s5, f5, "2026-11-27T16:25:00.000Z", "Deployed."),
        {"type": "ai-title", "aiTitle": "Long runner deploys", "sessionId": s5},
    ])

    # 6. Old session from two workdays ago: must NOT count as the last workday.
    s6, f6 = "66666666-6666-4666-8666-666666666666", "/Users/demo/Code/old-site"
    write(f6, s6, [
        user(s6, f6, "2026-11-25T10:00:00.000Z", "update the footer"),
        assistant(s6, f6, "2026-11-25T10:02:00.000Z", "Footer updated."),
    ])

    # 7. Not a session: another tool's data nested one level deeper. Readers must ignore it.
    nested = PROJECTS / encode(f1) / "vercel-plugin"
    nested.mkdir(parents=True, exist_ok=True)
    (nested / "skill-injections.jsonl").write_text('{"skill": "nextjs", "ts": "2026-11-27T10:00:00Z"}\n')

    # 8. A project folder with no session files at all (only plugin data).
    empty = PROJECTS / "-Users-demo-Desktop-My-Projects-Ads" / "vercel-plugin"
    empty.mkdir(parents=True, exist_ok=True)
    (empty / "skill-injections.jsonl").write_text("{}\n")

    # 9. An empty session file and one made only of garbage.
    (PROJECTS / encode("/Users/demo/Code/empty")).mkdir(parents=True, exist_ok=True)
    (PROJECTS / encode("/Users/demo/Code/empty") / "77777777-7777-4777-8777-777777777777.jsonl").write_text("")
    (PROJECTS / encode("/Users/demo/Code/garbage")).mkdir(parents=True, exist_ok=True)
    (PROJECTS / encode("/Users/demo/Code/garbage") / "88888888-8888-4888-8888-888888888888.jsonl").write_text(
        "not json\n{\"type\": \n")

    print(f"Fixtures written to {ROOT}")


if __name__ == "__main__":
    main()
