import Foundation

/// Reads Claude Code sessions from `~/.claude/projects/<folder>/<session-id>.jsonl` (see docs/FORMATS.md).
/// Read-only: never writes to the agent's files.
public struct ClaudeReader: Sendable {
    public let root: URL
    /// How much of the end of each file to read for recent activity, title, last prompt and model.
    public var tailBytes = 256 * 1024
    /// How far into the file to look for the start folder before giving up.
    public var headMaxBytes = 4 * 1024 * 1024
    /// How much recent history to cover with timestamps, so a huge session's activity yesterday is still
    /// seen even when its last 256 KB only covers the last few minutes.
    public var activityWindow: TimeInterval = 48 * 3600

    public init(root: URL = ClaudeReader.defaultRoot) {
        self.root = root
    }

    /// `~/.claude`, or `DAYBREAK_CLAUDE_DIR` when set (tests and fixtures).
    public static var defaultRoot: URL {
        if let override = ProcessInfo.processInfo.environment["DAYBREAK_CLAUDE_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
    }

    /// Session files: `*.jsonl` directly inside each project folder. Deeper files belong to other tools.
    public func sessionFiles() -> [URL] {
        let fm = FileManager.default
        let projects = root.appendingPathComponent("projects", isDirectory: true)
        guard let folders = try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: [.isDirectoryKey],
                                                         options: [.skipsHiddenFiles]) else { return [] }
        return folders.flatMap { folder -> [URL] in
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true,
                  let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles]) else { return [] }
            return files.filter {
                $0.pathExtension == "jsonl" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            }
        }
    }

    /// Every readable session. Files that aren't sessions (empty, garbage, no folder) are skipped.
    /// `modifiedSince` skips files that weren't touched since then, which keeps the scan fast.
    public func readSessions(modifiedSince: Date? = nil) -> [AgentSession] {
        sessionFiles()
            .filter { file in
                guard let since = modifiedSince else { return true }
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                return (modified ?? .distantFuture) >= since
            }
            .compactMap(read)
            .sorted { $0.lastActivityAt > $1.lastActivityAt }
    }

    public func read(_ file: URL) -> AgentSession? {
        var tail = Tail()
        for record in JSONLines.tail(of: file, bytes: tailBytes) { tail.add(record) }
        if tail.activity.isEmpty {
            // A tail made only of large non-conversation records: look further back once.
            tail = Tail()
            for record in JSONLines.tail(of: file, bytes: tailBytes * 16) { tail.add(record) }
        }

        var head = Head()
        JSONLines.head(of: file, maxBytes: headMaxBytes) { head.add($0) }

        guard let start = head.cwd ?? tail.firstCwd else { return nil } // can't resume without a folder
        let conversation = head.activity + tail.activity
        guard let lastActivity = conversation.max() else { return nil } // no conversation in it
        // Recent activity for grouping sessions into workdays. Every timestamped record counts, so the
        // last-activity time (conversation only) can be slightly earlier than the newest of these.
        let scanned = JSONLines.recentTimestamps(of: file, window: activityWindow)
        let activity = Self.thinned(Array(Set(conversation + scanned)).sorted())

        let id = tail.sessionId ?? head.sessionId ?? file.deletingPathExtension().lastPathComponent
        return AgentSession(
            id: id,
            agent: .claude,
            cwd: URL(fileURLWithPath: start, isDirectory: true),
            startedAt: head.firstTimestamp ?? activity.first,
            lastActivityAt: lastActivity,
            activity: activity,
            title: tail.title.flatMap(Text.clean),
            model: tail.model,
            lastUserPrompt: (tail.lastPromptRecord ?? tail.lastTypedPrompt ?? head.firstTypedPrompt).flatMap(Text.clean),
            lastAssistantSnippet: tail.lastReply.flatMap(Text.clean),
            gitBranch: tail.gitBranch,
            fileURL: file
        )
    }
}

extension ClaudeReader {
    /// Keeps at most one time per minute: plenty for finding breaks of hours, and keeps the list small.
    static func thinned(_ sorted: [Date]) -> [Date] {
        var out: [Date] = []
        for date in sorted where out.last.map({ date.timeIntervalSince($0) >= 60 }) ?? true {
            out.append(date)
        }
        if let last = sorted.last, out.last != last { out.append(last) }
        return out
    }
}

// MARK: - Record parsing

private enum Records {
    static func isConversation(_ r: JSONLines.Record) -> Bool {
        let type = r["type"] as? String
        return (type == "user" || type == "assistant") && (r["isSidechain"] as? Bool) != true
    }

    /// The text a person typed, or nil for tool results, slash-command output and meta records.
    static func typedPrompt(_ r: JSONLines.Record) -> String? {
        guard r["type"] as? String == "user", (r["isSidechain"] as? Bool) != true, (r["isMeta"] as? Bool) != true,
              let message = r["message"] as? [String: Any] else { return nil }
        if let text = message["content"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || trimmed.hasPrefix("<") ? nil : trimmed
        }
        guard let parts = message["content"] as? [[String: Any]],
              !parts.contains(where: { $0["type"] as? String == "tool_result" }) else { return nil }
        let text = parts.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text.hasPrefix("<") ? nil : text
    }

    static func replyText(_ r: JSONLines.Record) -> String? {
        guard r["type"] as? String == "assistant", let message = r["message"] as? [String: Any],
              let parts = message["content"] as? [[String: Any]] else { return nil }
        return parts.last(where: { $0["type"] as? String == "text" })?["text"] as? String
    }
}

private struct Tail {
    var activity: [Date] = []
    var firstCwd: String?
    var sessionId: String?
    var title: String?
    var lastPromptRecord: String?
    var lastTypedPrompt: String?
    var model: String?
    var lastReply: String?
    var gitBranch: String?

    mutating func add(_ r: JSONLines.Record) {
        if sessionId == nil { sessionId = r["sessionId"] as? String }
        switch r["type"] as? String {
        case "ai-title":
            title = (r["aiTitle"] as? String) ?? title
        case "last-prompt":
            lastPromptRecord = (r["lastPrompt"] as? String) ?? lastPromptRecord
        default:
            break
        }
        guard Records.isConversation(r) else { return }
        if firstCwd == nil { firstCwd = r["cwd"] as? String }
        if let date = Timestamps.parse(r["timestamp"]) { activity.append(date) }
        if let branch = r["gitBranch"] as? String, !branch.isEmpty { gitBranch = branch }
        if let prompt = Records.typedPrompt(r) { lastTypedPrompt = prompt }
        if r["type"] as? String == "assistant" {
            if let m = (r["message"] as? [String: Any])?["model"] as? String, !m.hasPrefix("<") { model = m }
            if let reply = Records.replyText(r) { lastReply = reply }
        }
    }
}

private struct Head {
    var cwd: String?
    var sessionId: String?
    var firstTimestamp: Date?
    var firstTypedPrompt: String?
    var activity: [Date] = []

    /// Returns false once everything the head is needed for has been found.
    mutating func add(_ r: JSONLines.Record) -> Bool {
        if sessionId == nil { sessionId = r["sessionId"] as? String }
        if Records.isConversation(r) {
            if cwd == nil { cwd = r["cwd"] as? String }
            if let date = Timestamps.parse(r["timestamp"]) {
                if firstTimestamp == nil { firstTimestamp = date }
                if activity.count < 50 { activity.append(date) }
            }
            if firstTypedPrompt == nil { firstTypedPrompt = Records.typedPrompt(r) }
        }
        return !(cwd != nil && firstTimestamp != nil && firstTypedPrompt != nil)
    }
}

enum Text {
    /// One line, collapsed whitespace, at most 300 characters.
    static func clean(_ text: String) -> String? {
        let single = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !single.isEmpty else { return nil }
        return single.count > 300 ? String(single.prefix(299)) + "…" : single
    }
}
