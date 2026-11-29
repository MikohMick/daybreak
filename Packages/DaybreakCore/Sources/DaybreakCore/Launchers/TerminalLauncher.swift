import Foundation

/// Terminal.app. Its scripting can't open tabs, so `tabs` presses ⌘T through System Events, which needs
/// Accessibility permission. Without it, `windows` opens one titled window per session.
enum TerminalLauncher {
    /// Brings the window (tab) whose shell runs on `tty` to the front. Terminal lists each native tab
    /// as its own window, so this selects that tab in its window.
    static func focusScript(tty: String) -> String {
        [
            "tell application \"Terminal\"",
            "  activate",
            "  repeat with w in windows",
            "    if tty of selected tab of w is \(AppleScript.literal(tty)) then",
            "      set index of w to 1",
            "      exit repeat",
            "    end if",
            "  end repeat",
            "end tell",
        ].joined(separator: "\n")
    }

    /// A tab per session: in a new window, or added to the window holding `joining` (a tty).
    static func tabsScript(for items: [ResumeItem], joining tty: String? = nil) -> String {
        guard let first = items.first else { return "" }
        var lines: [String]
        var rest = items.dropFirst()
        if let tty {
            lines = [focusScript(tty: tty)]
            rest = items[...]
        } else {
            lines = [
                "tell application \"Terminal\"",
                "  activate",
                "  set t to do script \(AppleScript.literal(first.command))",
                "  set custom title of t to \(AppleScript.literal(first.title))",
                "end tell",
            ]
        }
        for item in rest {
            lines += [
                "delay 0.4",
                "tell application \"Terminal\" to activate",
                "tell application \"System Events\" to tell process \"Terminal\" to keystroke \"t\" using command down",
                "delay 0.6",
                "tell application \"Terminal\"",
                "  do script \(AppleScript.literal(item.command)) in selected tab of front window",
                "  set custom title of selected tab of front window to \(AppleScript.literal(item.title))",
                "end tell",
            ]
        }
        return lines.joined(separator: "\n")
    }

    /// One window per session, each titled with the session's name. Needs no extra permission.
    static func appleScript(for items: [ResumeItem]) -> String {
        var lines = ["tell application \"Terminal\"", "  activate"]
        for (i, item) in items.enumerated() {
            lines.append("  set tab\(i) to do script \(AppleScript.literal(item.command))")
            lines.append("  set custom title of tab\(i) to \(AppleScript.literal(item.title))")
        }
        lines.append("end tell")
        return lines.joined(separator: "\n")
    }
}

/// iTerm2: one window, one tab per session (or new tabs in the window holding `joining`).
enum ITermLauncher {
    static func focusScript(tty: String) -> String {
        [
            "tell application \"iTerm\"",
            "  activate",
            "  repeat with w in windows",
            "    repeat with t in tabs of w",
            "      repeat with s in sessions of t",
            "        if tty of s is \(AppleScript.literal(tty)) then",
            "          select w",
            "          select t",
            "          return",
            "        end if",
            "      end repeat",
            "    end repeat",
            "  end repeat",
            "end tell",
        ].joined(separator: "\n")
    }

    static func appleScript(for items: [ResumeItem], joining tty: String? = nil) -> String {
        var lines = ["tell application \"iTerm\"", "  activate", "  set w to missing value"]
        if let tty {
            lines += [
                "  repeat with cw in windows",
                "    repeat with ct in tabs of cw",
                "      repeat with s in sessions of ct",
                "        if tty of s is \(AppleScript.literal(tty)) then set w to cw",
                "      end repeat",
                "    end repeat",
                "  end repeat",
            ]
        }
        lines.append("  if w is missing value then set w to (create window with default profile)")
        for (i, item) in items.enumerated() {
            if i > 0 || tty != nil {
                lines.append("  tell w to set t to (create tab with default profile)")
            }
            lines.append("  tell current session of w")
            lines.append("    set name to \(AppleScript.literal(item.title))")
            lines.append("    write text \(AppleScript.literal(item.command))")
            lines.append("  end tell")
        }
        lines.append("end tell")
        return lines.joined(separator: "\n")
    }
}

/// Warp: writes a launch configuration (one tab per session, opened in its folder) and opens it.
enum WarpLauncher {
    static var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".warp/launch_configurations/daybreak.yaml")
    }

    static func yaml(for items: [ResumeItem]) -> String {
        var lines = ["---", "name: Daybreak", "windows:", "  - tabs:"]
        for item in items {
            lines += [
                "      - title: \(quoted(item.title))",
                "        layout:",
                "          cwd: \(quoted(item.session.cwd.path))",
                "          commands:",
                "            - exec: \(quoted(item.agentCommand))",
            ]
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func launch(_ items: [ResumeItem]) throws {
        let url = configURL
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try yaml(for: items).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw LaunchError.failed(.warp, error.localizedDescription)
        }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["warp://launch/daybreak.yaml"]
        do { try open.run() } catch { throw LaunchError.appNotFound(.warp) }
        open.waitUntilExit()
        if open.terminationStatus != 0 { throw LaunchError.appNotFound(.warp) }
    }

    /// A double-quoted YAML string.
    static func quoted(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
