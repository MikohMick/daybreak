import DaybreakCore
import Foundation

// daybreak-cli: the ground truth for debugging. Reads sessions (read-only) and prints them.
//   daybreak-cli list   [--day-starts HOUR] [--today] [--all]
//   daybreak-cli resume [--day-starts HOUR] [--today] [--terminal terminal|iterm|warp] [--windows] [--model] [--dry-run]
// Terminal opens one window with a tab per session (needs Accessibility permission); --windows opens windows.
// DRY_RUN=1 or --dry-run prints what would be opened instead of opening it.
// By default it lists the last finished day's sessions. Days run from 5 am to 5 am.

let args = Array(CommandLine.arguments.dropFirst())
let command = args.first ?? "list"

func value(after flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

let time: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEE d MMM HH:mm"
    return f
}()

let home = FileManager.default.homeDirectoryForCurrentUser.path
func tidy(_ path: String) -> String { path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path }

func show(_ s: AgentSession) {
    let model = s.model.map { " · \($0)" } ?? ""
    print("• \(s.displayName)   [\(s.agent.rawValue)\(model)]   last active \(time.string(from: s.lastActivityAt))")
    print("    \(tidy(s.cwd.path))")
    if let prompt = s.lastUserPrompt { print("    › \(prompt.prefix(120))") }
    print("    id \(s.id)")
}

switch command {
case "list":
    let reader = ClaudeReader()
    let sessions = reader.readSessions()
    if args.contains("--all") {
        print("\(sessions.count) sessions in \(tidy(reader.root.path))\n")
        sessions.forEach(show)
        break
    }
    let detector = WorkdayDetector(dayStartHour: value(after: "--day-starts").flatMap(Int.init) ?? 5)
    let found = args.contains("--today") ? detector.lastWorkday(in: sessions) : detector.workdayToResume(in: sessions)
    guard let day = found else {
        print("No sessions found in \(tidy(reader.root.path)).")
        break
    }
    let count = day.sessions.count
    print("Day to resume: \(time.string(from: day.start)) → \(time.string(from: day.end))  (\(count) session\(count == 1 ? "" : "s"))\n")
    day.sessions.forEach(show)
case "resume":
    let detector = WorkdayDetector(dayStartHour: value(after: "--day-starts").flatMap(Int.init) ?? 5)
    let sessions = ClaudeReader().readSessions()
    let found = args.contains("--today") ? detector.lastWorkday(in: sessions) : detector.workdayToResume(in: sessions)
    guard let day = found else {
        print("Nothing to resume.")
        break
    }
    guard let terminal = TerminalApp(rawValue: value(after: "--terminal") ?? "terminal") else {
        print("Unknown terminal. Use terminal, iterm or warp.")
        exit(2)
    }
    var resumer = Resumer(terminal: terminal, builder: CommandBuilder(reuseModel: args.contains("--model"),
                                                                      shortTabTitles: !args.contains("--long-titles")))
    if args.contains("--dry-run") { resumer.dryRun = true }
    if args.contains("--windows") { resumer.terminalTabs = false }
    let joining = value(after: "--join") // debugging: add tabs to the window whose tab runs on this tty
    do {
        let (items, skipped) = try resumer.resume(day.sessions, joining: joining)
        let verb = resumer.dryRun ? "Would open" : "Opened"
        print("\(verb) \(items.count) session\(items.count == 1 ? "" : "s") in \(terminal.displayName) from \(time.string(from: day.start)) → \(time.string(from: day.end)):")
        for item in items { print("  • \(item.title)\n      \(item.command)") }
        for s in skipped { print("  ✗ \(s.session.displayName): \(s.reason)") }
        if resumer.fellBackToWindows { print("\n" + LaunchError.accessibilityDenied.description + " Opened windows instead.") }
        if resumer.dryRun { print("\n" + resumer.script(for: items)) }
    } catch {
        print("✗ \(error)")
        exit(1)
    }
default:
    print("Usage: daybreak-cli list|resume [--day-starts HOUR] [--today] [--all] [--terminal terminal|iterm|warp] [--model] [--dry-run]")
    exit(2)
}
