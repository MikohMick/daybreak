import Foundation

/// Builds the shell command that reopens a session. Everything user-controlled is single-quoted, so
/// spaces, apostrophes, `$`, backticks and unicode in folder names are safe.
public struct CommandBuilder: Sendable {
    /// Pass the session's last model with `--model`. Off by default: a resumed session keeps its own model.
    public var reuseModel: Bool
    /// Name each tab after its project folder: tells Claude Code not to replace the tab title with its
    /// own (CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1), so the short title Daybreak sets stays.
    public var shortTabTitles: Bool

    public init(reuseModel: Bool = false, shortTabTitles: Bool = false) {
        self.reuseModel = reuseModel
        self.shortTabTitles = shortTabTitles
    }

    /// The title for the session's tab.
    public func tabTitle(for session: AgentSession) -> String {
        shortTabTitles ? session.cwd.lastPathComponent : session.displayName
    }

    /// The agent command alone, to run inside the session's folder.
    public func agentCommand(for session: AgentSession) -> String {
        switch session.agent {
        case .claude:
            var parts = ["claude", "--resume", Self.quote(session.id)]
            if shortTabTitles { parts.insert("CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1", at: 0) }
            if reuseModel, let model = session.model { parts += ["--model", Self.quote(model)] }
            return parts.joined(separator: " ")
        case .codex:
            return "codex resume \(Self.quote(session.id))"
        }
    }

    /// `cd '<folder>' && <agent command>`: what to type into a fresh shell. With `shortTabTitles` it first
    /// names the tab after the project: OSC 1 (`ESC ] 1 ; name BEL`) is how a shell sets its tab's title in
    /// Terminal (AppleScript's `custom title` only sets the window title).
    public func command(for session: AgentSession) -> String {
        var parts = ["cd \(Self.quote(session.cwd.path))"]
        if shortTabTitles {
            parts.append("printf '\\033]1;%s\\007' \(Self.quote(tabTitle(for: session)))")
        }
        parts.append(agentCommand(for: session))
        return parts.joined(separator: " && ")
    }

    /// POSIX single-quoting: wrap in '…' and turn every ' into '\''.
    public static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
