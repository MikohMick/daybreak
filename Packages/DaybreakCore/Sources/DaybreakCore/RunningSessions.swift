import Foundation

/// Which sessions are open right now, from the running `claude` processes, so the panel can mark them as
/// open (never offering a duplicate) and add new tabs to the same window.
public enum RunningSessions {
    /// A running `claude` process.
    public struct Process: Equatable, Sendable {
        public let pid: Int32
        /// Terminal device, e.g. `/dev/ttys001`.
        public let tty: String
        /// The session ID when started with `--resume <id>`; nil for plain `claude` or `claude --continue`.
        public let sessionId: String?
    }

    /// Session ID → tty for every open session that can be identified.
    /// Processes started with `--resume <id>` are matched by ID. Others (`claude`, `claude --continue`) are
    /// matched by the folder they run in: that folder's most recently active session among `sessions`.
    public static func current(matching sessions: [AgentSession] = []) -> [String: String] {
        let processes = parse(psOutput: run("/bin/ps", ["-axo", "pid=,tty=,args="]))
        var found: [String: String] = [:]
        for p in processes { if let id = p.sessionId { found[id] = p.tty } }
        let unnamed = processes.filter { $0.sessionId == nil }
        guard !unnamed.isEmpty, !sessions.isEmpty else { return found }
        let folders = workingDirectories(of: unnamed.map(\.pid))
        for p in unnamed {
            guard let folder = folders[p.pid] else { continue }
            let candidate = sessions
                .filter { $0.cwd.standardizedFileURL.path == folder && found[$0.id] == nil }
                .max { $0.lastActivityAt < $1.lastActivityAt }
            if let candidate { found[candidate.id] = p.tty }
        }
        return found
    }

    /// Parses `ps -axo pid=,tty=,args=` output into the running `claude` processes that have a terminal.
    public static func parse(psOutput: String) -> [Process] {
        var processes: [Process] = []
        for line in psOutput.split(separator: "\n") {
            let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard tokens.count >= 3, let pid = Int32(tokens[0]), tokens[1] != "??", tokens[1] != "-" else { continue }
            let args = Array(tokens.dropFirst(2))
            // The program itself must be claude (not e.g. `grep claude` or a node script).
            guard (args[0] as NSString).lastPathComponent == "claude" else { continue }
            var id: String?
            var i = 1
            while i < args.count {
                let token = args[i]
                if token.hasPrefix("--resume=") {
                    id = String(token.dropFirst("--resume=".count))
                } else if token == "--resume" || token == "-r", i + 1 < args.count, !args[i + 1].hasPrefix("-") {
                    id = args[i + 1]
                    i += 1
                }
                i += 1
            }
            let tty = tokens[1].hasPrefix("/dev/") ? tokens[1] : "/dev/" + tokens[1]
            processes.append(Process(pid: pid, tty: tty, sessionId: id?.isEmpty == true ? nil : id))
        }
        return processes
    }

    /// Parses `lsof -a -d cwd -p … -Fpn` output: pid → working directory.
    public static func parseWorkingDirectories(lsofOutput: String) -> [Int32: String] {
        var result: [Int32: String] = [:]
        var pid: Int32?
        for line in lsofOutput.split(separator: "\n") {
            if line.hasPrefix("p") { pid = Int32(line.dropFirst()) }
            if line.hasPrefix("n"), let pid { result[pid] = String(line.dropFirst()) }
        }
        return result
    }

    static func workingDirectories(of pids: [Int32]) -> [Int32: String] {
        guard !pids.isEmpty else { return [:] }
        let list = pids.map(String.init).joined(separator: ",")
        return parseWorkingDirectories(lsofOutput: run("/usr/sbin/lsof", ["-a", "-d", "cwd", "-p", list, "-Fpn"]))
    }

    private static func run(_ path: String, _ arguments: [String]) -> String {
        let process = Foundation.Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

extension AgentSession {
    /// A short model name for display: `claude-opus-5-5` → `opus`.
    public var shortModel: String? {
        guard let model else { return nil }
        let parts = model.split(separator: "-")
        if parts.first == "claude", parts.count > 1 { return String(parts[1]) }
        return model
    }
}
