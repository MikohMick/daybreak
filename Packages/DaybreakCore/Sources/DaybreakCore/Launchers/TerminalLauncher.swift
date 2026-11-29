import Foundation

/// Terminal.app: one window per session (Terminal can't open tabs by script without Accessibility
/// permission), each titled with the session's name.
enum TerminalLauncher {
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

/// iTerm2: one window, one tab per session.
enum ITermLauncher {
    static func appleScript(for items: [ResumeItem]) -> String {
        var lines = ["tell application \"iTerm\"", "  activate", "  set w to (create window with default profile)"]
        for (i, item) in items.enumerated() {
            if i > 0 {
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
