# Decisions (where Daybreak differs from the original guide)

## Days run 5 am to 5 am, not "stop at a 6-hour break" (Phase 2, 2026-11-29)
The guide's idle-gap rule split a real Saturday in two: work until 14:02, then a late-night session
00:13–00:50 (a 10-hour break), so "yesterday" showed only the late-night session. A day now runs from
`dayStartHour` (default 5 am) to the same hour next day: work after midnight belongs to the evening before,
and "yesterday" is everything from that day. Settings should offer "My day starts at 5:00" instead of an
idle gap. `workdayToResume(now:)` returns the last finished day: if there's already activity today, the one
before it.

## Activity comes from a cheap timestamp scan, not only the parsed tail (Phase 2)
Sessions run for weeks and files reach hundreds of MB. The last 256 KB of a busy session can cover just
minutes, so yesterday's work in it was invisible and the session dropped out of yesterday's list. The reader
still parses only the last 256 KB for title, prompt and model, but also scans backwards for
`"timestamp":"…"` values (no JSON parsing) until about 48 hours are covered. Reading all 5 real sessions
(up to 260 MB each) takes about 0.7 s in a release build.

## Sessions belong to every day they had activity in
A long-running session appears on each day it was used, with its own start date shown separately.
