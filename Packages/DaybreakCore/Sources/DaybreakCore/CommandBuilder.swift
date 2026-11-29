import Foundation

/// Builds the shell command that reopens a session. Everything user-controlled is single-quoted, so
/// spaces, apostrophes, `$`, backticks and unicode in folder names are safe.
public struct CommandBuilder: Sendable {
    /// Pass the session's last model with `--model`. Off by default: a resumed session keeps its own model.
    public var reuseModel: Bool

    public init(reuseModel: Bool = false) {
        self.reuseModel = reuseModel
    }

    /// The agent command alone, to run inside the session's folder.
    public func agentCommand(for session: AgentSession) -> String {
        switch session.agent {
        case .claude:
            var parts = ["claude", "--resume", Self.quote(session.id)]
            if reuseModel, let model = session.model { parts += ["--model", Self.quote(model)] }
            return parts.joined(separator: " ")
        case .codex:
            return "codex resume \(Self.quote(session.id))"
        }
    }

    /// `cd '<folder>' && <agent command>`: what to type into a fresh shell.
    public func command(for session: AgentSession) -> String {
        "cd \(Self.quote(session.cwd.path)) && \(agentCommand(for: session))"
    }

    /// POSIX single-quoting: wrap in '…' and turn every ' into '\''.
    public static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}
