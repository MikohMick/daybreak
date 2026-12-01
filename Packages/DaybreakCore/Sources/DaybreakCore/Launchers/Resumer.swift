import Foundation

public enum TerminalApp: String, CaseIterable, Sendable {
    case terminal, iterm, warp

    public var displayName: String {
        switch self {
        case .terminal: "Terminal"
        case .iterm: "iTerm2"
        case .warp: "Warp"
        }
    }
}

/// One session ready to reopen.
public struct ResumeItem: Sendable, Equatable {
    public let session: AgentSession
    /// Full command for a fresh shell: `cd '<folder>' && claude --resume '<id>'`.
    public let command: String
    /// The agent command alone, for terminals that set the folder themselves (Warp).
    public let agentCommand: String
    public let title: String
}

public struct Skipped: Sendable, Equatable {
    public let session: AgentSession
    public let reason: String
}

public enum LaunchError: Error, Equatable, CustomStringConvertible {
    case automationDenied(TerminalApp)
    case accessibilityDenied
    case systemEventsDenied
    case tabNotOpened
    case appNotFound(TerminalApp)
    case failed(TerminalApp, String)

    public var description: String {
        switch self {
        case .automationDenied(let app):
            "Daybreak isn't allowed to control \(app.displayName). Turn it on in System Settings → Privacy & Security → Automation."
        case .accessibilityDenied:
            "Opening Terminal tabs needs Accessibility permission. Turn it on for the app running Daybreak in System Settings → Privacy & Security → Accessibility."
        case .systemEventsDenied:
            "Opening Terminal tabs needs Daybreak to control System Events. Turn it on in System Settings → Privacy & Security → Automation → Daybreak → System Events."
        case .tabNotOpened:
            "Terminal didn't open a new tab in time, so Daybreak didn't type anything. Try again."
        case .appNotFound(let app):
            "\(app.displayName) isn't installed."
        case .failed(let app, let message):
            "\(app.displayName) couldn't open the sessions: \(message)"
        }
    }
}

/// Turns sessions into terminal windows or tabs. With `dryRun` (or `DRY_RUN=1`) it only returns the plan.
public struct Resumer: Sendable {
    public var terminal: TerminalApp
    public var builder: CommandBuilder
    public var dryRun: Bool
    /// Terminal.app only: open tabs in one window (needs Accessibility permission) instead of windows.
    public var terminalTabs: Bool = true
    /// Injected so tests can pretend fixture folders exist.
    public var folderExists: @Sendable (URL) -> Bool

    public init(terminal: TerminalApp = .terminal, builder: CommandBuilder = CommandBuilder(),
                dryRun: Bool = ProcessInfo.processInfo.environment["DRY_RUN"] == "1",
                folderExists: @escaping @Sendable (URL) -> Bool = Resumer.directoryExists) {
        self.terminal = terminal
        self.builder = builder
        self.dryRun = dryRun
        self.folderExists = folderExists
    }

    public static let directoryExists: @Sendable (URL) -> Bool = { url in
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// What would be opened, and what can't be (e.g. the folder was deleted, or is an iCloud folder that
    /// isn't on this Mac any more).
    public func plan(_ sessions: [AgentSession]) -> (items: [ResumeItem], skipped: [Skipped]) {
        var items: [ResumeItem] = []
        var skipped: [Skipped] = []
        for session in sessions {
            guard folderExists(session.cwd) else {
                skipped.append(Skipped(session: session, reason: "folder not found: \(session.cwd.path)"))
                continue
            }
            items.append(ResumeItem(session: session, command: builder.command(for: session),
                                    agentCommand: builder.agentCommand(for: session), title: builder.tabTitle(for: session)))
        }
        return (items, skipped)
    }

    /// The script or file contents the chosen terminal would get, for dry runs and tests.
    public func script(for items: [ResumeItem]) -> String {
        switch terminal {
        case .terminal: terminalTabs && items.count > 1 ? TerminalLauncher.tabsScript(for: items) : TerminalLauncher.appleScript(for: items)
        case .iterm: ITermLauncher.appleScript(for: items)
        case .warp: WarpLauncher.yaml(for: items)
        }
    }

    /// Set when tabs weren't allowed and the sessions opened as separate windows instead.
    public private(set) var fellBackToWindows = false

    /// Opens the sessions (unless dry run). Returns the plan either way.
    /// `joining`: the tty of an open session; new tabs go into its window (Terminal and iTerm2).
    @discardableResult
    public mutating func resume(_ sessions: [AgentSession], joining tty: String? = nil) throws
        -> (items: [ResumeItem], skipped: [Skipped]) {
        let result = plan(sessions)
        fellBackToWindows = false
        guard !dryRun, !result.items.isEmpty else { return result }
        switch terminal {
        case .terminal where terminalTabs && (result.items.count > 1 || tty != nil):
            do {
                try AppleScript.run(TerminalLauncher.tabsScript(for: result.items, joining: tty), app: .terminal)
            } catch let error as LaunchError where error == .accessibilityDenied || error == .systemEventsDenied {
                // Opening a tab was refused. Joining: nothing has opened yet, so open them all as windows. Otherwise
                // the first tab is already open: open the rest as windows.
                let remaining = tty == nil ? Array(result.items.dropFirst()) : result.items
                try AppleScript.run(TerminalLauncher.appleScript(for: remaining), app: .terminal)
                fellBackToWindows = true
            }
        case .terminal: try AppleScript.run(TerminalLauncher.appleScript(for: result.items), app: .terminal)
        case .iterm: try AppleScript.run(ITermLauncher.appleScript(for: result.items, joining: tty), app: .iterm)
        case .warp: try WarpLauncher.launch(result.items)
        }
        return result
    }

    /// Brings an open session's tab to the front.
    public func show(tty: String) throws {
        switch terminal {
        case .terminal: try AppleScript.run(TerminalLauncher.focusScript(tty: tty), app: .terminal)
        case .iterm: try AppleScript.run(ITermLauncher.focusScript(tty: tty), app: .iterm)
        case .warp: break // Warp has no scripting to find a tab
        }
    }
}

enum AppleScript {
    /// A double-quoted AppleScript string literal.
    static func literal(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    static func run(_ source: String, app: TerminalApp) throws {
        guard let script = NSAppleScript(source: source) else { throw LaunchError.failed(app, "invalid script") }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return }
        let code = error[NSAppleScript.errorNumber] as? Int ?? 0
        let message = error[NSAppleScript.errorMessage] as? String ?? "unknown error"
        switch code {
        case -1743 where message.contains("System Events"): throw LaunchError.systemEventsDenied
        case -1743: throw LaunchError.automationDenied(app) // not authorised to send Apple events
        case -1719, -25211, -1002, 1002: throw LaunchError.accessibilityDenied // keystrokes not allowed
        case -1728, -10814: throw LaunchError.appNotFound(app) // can't find the application
        case 9001: throw LaunchError.tabNotOpened
        default: throw LaunchError.failed(app, "\(message) (\(code))")
        }
    }
}
