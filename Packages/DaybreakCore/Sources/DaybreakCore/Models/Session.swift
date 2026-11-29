import Foundation

/// One AI coding-agent session, as much as Daybreak needs to show it and reopen it.
public struct AgentSession: Identifiable, Hashable, Sendable {
    public enum Agent: String, Sendable, CaseIterable {
        case claude, codex
    }

    /// The agent's own session ID, used to resume it.
    public let id: String
    public let agent: Agent
    /// The folder the session started in. Agents store sessions per start folder, so resuming must
    /// happen from here even if the work later moved into a subfolder.
    public let cwd: URL
    /// First activity found (may be weeks ago: sessions are often resumed daily).
    public let startedAt: Date?
    public let lastActivityAt: Date
    /// Activity times found in the parts of the file that were read, oldest first. Used to work out
    /// which sessions belong to the last workday.
    public let activity: [Date]
    /// Short title the agent generated for the session, if any.
    public let title: String?
    public let model: String?
    public let lastUserPrompt: String?
    public let lastAssistantSnippet: String?
    public let gitBranch: String?
    /// The session file it came from (read-only).
    public let fileURL: URL

    public init(id: String, agent: Agent, cwd: URL, startedAt: Date?, lastActivityAt: Date, activity: [Date],
                title: String?, model: String?, lastUserPrompt: String?, lastAssistantSnippet: String?,
                gitBranch: String?, fileURL: URL) {
        self.id = id
        self.agent = agent
        self.cwd = cwd
        self.startedAt = startedAt
        self.lastActivityAt = lastActivityAt
        self.activity = activity
        self.title = title
        self.model = model
        self.lastUserPrompt = lastUserPrompt
        self.lastAssistantSnippet = lastAssistantSnippet
        self.gitBranch = gitBranch
        self.fileURL = fileURL
    }

    /// The title, or the folder name when the agent didn't write one.
    public var displayName: String { title ?? cwd.lastPathComponent }
}
