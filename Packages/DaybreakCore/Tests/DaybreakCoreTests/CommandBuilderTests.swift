import XCTest
@testable import DaybreakCore

final class CommandBuilderTests: XCTestCase {
    func session(_ path: String, id: String = "11111111-1111-4111-8111-111111111111", model: String? = "claude-opus-5-5",
                 title: String? = "A title", agent: AgentSession.Agent = .claude) -> AgentSession {
        AgentSession(id: id, agent: agent, cwd: URL(fileURLWithPath: path, isDirectory: true), startedAt: nil,
                     lastActivityAt: Date(), activity: [Date()], title: title, model: model, lastUserPrompt: nil,
                     lastAssistantSnippet: nil, gitBranch: nil, fileURL: URL(fileURLWithPath: "/tmp/x.jsonl"))
    }

    /// Runs the command through a real shell, with `claude` replaced by `echo`, and returns what it printed.
    func shellRun(_ command: String, in folder: URL) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", "claude() { echo \"$PWD|$@\"; }; " + command]
        let pipe = Pipe()
        p.standardOutput = pipe
        try p.run()
        p.waitUntilExit()
        return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func testBasicCommand() {
        XCTAssertEqual(CommandBuilder().command(for: session("/Users/demo/Code/api")),
                       "cd '/Users/demo/Code/api' && claude --resume '11111111-1111-4111-8111-111111111111'")
    }

    func testQuoting() {
        XCTAssertEqual(CommandBuilder.quote("My Projects"), "'My Projects'")
        XCTAssertEqual(CommandBuilder.quote("Mick's Stuff"), #"'Mick'\''s Stuff'"#)
        XCTAssertEqual(CommandBuilder.quote("$HOME `rm -rf` \"x\""), #"'$HOME `rm -rf` "x"'"#)
    }

    func testModelIsOptional() {
        let s = session("/a")
        XCTAssertFalse(CommandBuilder().command(for: s).contains("--model"))
        XCTAssertTrue(CommandBuilder(reuseModel: true).command(for: s).hasSuffix("--model 'claude-opus-5-5'"))
        XCTAssertFalse(CommandBuilder(reuseModel: true).command(for: session("/a", model: nil)).contains("--model"))
    }

    func testShortTabTitles() {
        let s = session("/Users/demo/Desktop/My Projects/Coffee Shop")
        let builder = CommandBuilder(shortTabTitles: true)
        XCTAssertEqual(builder.tabTitle(for: s), "Coffee Shop")
        XCTAssertEqual(builder.agentCommand(for: s),
                       "CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1 claude --resume '11111111-1111-4111-8111-111111111111'")
        XCTAssertEqual(CommandBuilder().tabTitle(for: s), "A title")
        XCTAssertEqual(builder.command(for: s),
                       #"cd '/Users/demo/Desktop/My Projects/Coffee Shop' && printf '\033]1;%s\007' 'Coffee Shop' && "#
                       + "CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1 claude --resume '11111111-1111-4111-8111-111111111111'")
    }

    func testCodexCommand() {
        XCTAssertEqual(CommandBuilder().agentCommand(for: session("/a", id: "abc", agent: .codex)), "codex resume 'abc'")
    }

    /// The real test: a shell must land in awkward folders and pass the ID through untouched.
    func testShellRunsInAwkwardFolders() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("daybreak-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        for name in ["My Projects/Coffee Shop", "Mick's Stuff", "Idées ☕", "$HOME and `ticks`", "quote \" inside"] {
            let folder = base.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let out = try shellRun(CommandBuilder().command(for: session(folder.path)), in: folder)
            let resolved = folder.resolvingSymlinksInPath().path
            XCTAssertEqual(out, "\(resolved)|--resume 11111111-1111-4111-8111-111111111111", name)
        }
    }
}

final class ResumerTests: XCTestCase {
    let sessions = ClaudeReader(root: ClaudeReaderTests.root).readSessions()

    func testPlanSkipsMissingFolders() {
        let resumer = Resumer(dryRun: true, folderExists: { !$0.path.contains("old-site") })
        let (items, skipped) = resumer.plan(sessions)
        XCTAssertEqual(items.count, sessions.count - 1)
        XCTAssertEqual(skipped.map { String($0.session.id.prefix(4)) }, ["6666"])
        XCTAssertTrue(skipped[0].reason.hasPrefix("folder not found"))
    }

    func testDryRunDoesNothing() throws {
        let resumer = Resumer(terminal: .terminal, dryRun: true, folderExists: { _ in true })
        var r = resumer
        let result = try r.resume(sessions)
        XCTAssertEqual(result.items.count, sessions.count)
    }

    func testTerminalScriptEscapesQuotes() {
        var resumer = Resumer(terminal: .terminal, dryRun: true, folderExists: { _ in true })
        resumer.terminalTabs = false
        let items = resumer.plan(sessions).items
        let script = resumer.script(for: items)
        XCTAssertTrue(script.hasPrefix("tell application \"Terminal\""))
        XCTAssertEqual(script.components(separatedBy: "do script").count - 1, items.count) // one window each
        // Inside the AppleScript string the shell's '\'' becomes '\\'' (AppleScript escapes the backslash);
        // AppleScript hands the shell the original '\''. Verified for real in the end-to-end run.
        XCTAssertTrue(script.contains(#"Mick'\\''s Stuff"#), script)
        XCTAssertTrue(script.contains(#"set custom title of tab0 to "API rate limiting""#))
    }

    /// AppleScript itself must read the literal back as exactly the original command.
    func testAppleScriptRoundTrip() throws {
        for value in [#"cd 'Mick'\''s Stuff' && claude --resume 'x'"#, #"say "hi" \ bye"#, "Idées ☕ `$HOME`"] {
            let script = try XCTUnwrap(NSAppleScript(source: "return " + AppleScript.literal(value)))
            var error: NSDictionary?
            let result = script.executeAndReturnError(&error)
            XCTAssertNil(error)
            XCTAssertEqual(result.stringValue, value)
        }
    }

    func testTerminalTabsScript() throws {
        let resumer = Resumer(terminal: .terminal, dryRun: true, folderExists: { _ in true })
        let items = resumer.plan(sessions).items
        let script = resumer.script(for: items)
        XCTAssertEqual(script.components(separatedBy: "of menu \"Shell\" of menu bar 1").count - 1, items.count - 1)
        // Each extra tab is typed into only after a new tab is confirmed; never "selected tab of front window".
        XCTAssertEqual(script.components(separatedBy: "in newTab").count - 1, items.count - 1)
        XCTAssertFalse(script.contains("in selected tab of front window"))
        XCTAssertEqual(script.components(separatedBy: "number 9001").count - 1, items.count - 1)
        // It must at least compile as AppleScript.
        var error: NSDictionary?
        XCTAssertTrue(try XCTUnwrap(NSAppleScript(source: script)).compileAndReturnError(&error), "\(String(describing: error))")
    }

    func testTerminalWindowsWhenTabsOff() {
        var resumer = Resumer(terminal: .terminal, dryRun: true, folderExists: { _ in true })
        resumer.terminalTabs = false
        XCTAssertFalse(resumer.script(for: resumer.plan(sessions).items).contains("keystroke"))
    }

    func testAppleScriptLiteral() {
        XCTAssertEqual(AppleScript.literal(#"say "hi" \ bye"#), #""say \"hi\" \\ bye""#)
    }

    func testITermScriptOpensTabs() {
        let resumer = Resumer(terminal: .iterm, dryRun: true, folderExists: { _ in true })
        let items = resumer.plan(sessions).items
        let script = resumer.script(for: items)
        XCTAssertEqual(script.components(separatedBy: "create tab").count - 1, items.count - 1)
        XCTAssertEqual(script.components(separatedBy: "write text").count - 1, items.count)
    }

    func testWarpYaml() {
        let resumer = Resumer(terminal: .warp, dryRun: true, folderExists: { _ in true })
        let yaml = resumer.script(for: resumer.plan(sessions).items)
        XCTAssertTrue(yaml.contains(#"cwd: "/Users/demo/Desktop/Mick's Stuff/Idées ☕""#))
        XCTAssertTrue(yaml.contains(#"exec: "claude --resume '33333333-3333-4333-8333-333333333333'""#))
        XCTAssertFalse(yaml.contains("cd '")) // Warp sets the folder itself
    }
}

final class RunningSessionsTests: XCTestCase {
    func testParsesClaudeProcesses() {
        let ps = """
          101 ttys000  -zsh
          102 ttys000  claude --continue
          103 ttys001  claude --resume 09e0f9d7-b6a4-4555-8cbb-cac0d498ec73
          104 ttys002  /Users/demo/.local/bin/claude --resume=d82c16ec-b8c4-4ca3-9b69-cbc0efd883f6 --model opus
          105 ttys003  claude -r abc123
          106 ??       claude --resume should-be-ignored-no-tty
          107 ttys004  node /usr/lib/claude-code/cli.js --resume other
          108 ttys005  grep claude --resume
          109 ttys006  claude
        """
        let found = RunningSessions.parse(psOutput: ps)
        XCTAssertEqual(found.map(\.pid), [102, 103, 104, 105, 109])
        XCTAssertEqual(found.first { $0.pid == 102 }?.sessionId, nil) // --continue: matched by folder later
        XCTAssertEqual(found.first { $0.pid == 103 }?.sessionId, "09e0f9d7-b6a4-4555-8cbb-cac0d498ec73")
        XCTAssertEqual(found.first { $0.pid == 104 }?.sessionId, "d82c16ec-b8c4-4ca3-9b69-cbc0efd883f6")
        XCTAssertEqual(found.first { $0.pid == 104 }?.tty, "/dev/ttys002")
        XCTAssertEqual(found.first { $0.pid == 105 }?.sessionId, "abc123")
        XCTAssertNil(found.first { $0.pid == 109 }?.sessionId)
    }

    func testParsesLsofWorkingDirectories() {
        let lsof = "p102\nfcwd\nn/Users/demo/Desktop/My Projects/Coffee Shop\np109\nfcwd\nn/Users/demo/Code/api\n"
        XCTAssertEqual(RunningSessions.parseWorkingDirectories(lsofOutput: lsof),
                       [102: "/Users/demo/Desktop/My Projects/Coffee Shop", 109: "/Users/demo/Code/api"])
    }

    func testCurrentDoesNotCrash() {
        _ = RunningSessions.current()
    }

    func testShortModel() {
        func s(_ m: String?) -> AgentSession {
            AgentSession(id: "x", agent: .claude, cwd: URL(fileURLWithPath: "/"), startedAt: nil, lastActivityAt: Date(),
                         activity: [], title: nil, model: m, lastUserPrompt: nil, lastAssistantSnippet: nil,
                         gitBranch: nil, fileURL: URL(fileURLWithPath: "/x"))
        }
        XCTAssertEqual(s("claude-opus-5-5").shortModel, "opus")
        XCTAssertEqual(s("claude-sonnet-5-5").shortModel, "sonnet")
        XCTAssertEqual(s("gpt-5").shortModel, "gpt-5")
        XCTAssertNil(s(nil).shortModel)
    }
}

final class JoiningTests: XCTestCase {
    let sessions = ClaudeReader(root: ClaudeReaderTests.root).readSessions()

    func testTerminalJoinAddsTabsToTheOpenWindow() throws {
        let resumer = Resumer(terminal: .terminal, dryRun: true, folderExists: { _ in true })
        let items = Array(resumer.plan(sessions).items.prefix(2))
        let script = TerminalLauncher.tabsScript(for: items, joining: "/dev/ttys001")
        XCTAssertTrue(script.contains(#"if tty of selected tab of w is "/dev/ttys001" then"#))
        // Joining: every item gets a new tab (none opens a window of its own).
        XCTAssertEqual(script.components(separatedBy: "of menu \"Shell\" of menu bar 1").count - 1, items.count)
        XCTAssertFalse(script.contains("set t to do script"))
        var error: NSDictionary?
        XCTAssertTrue(try XCTUnwrap(NSAppleScript(source: script)).compileAndReturnError(&error), "\(String(describing: error))")
    }

    func testITermJoinAndFocusCompile() throws {
        let resumer = Resumer(terminal: .iterm, dryRun: true, folderExists: { _ in true })
        let items = Array(resumer.plan(sessions).items.prefix(2))
        for script in [ITermLauncher.appleScript(for: items, joining: "/dev/ttys001"), ITermLauncher.focusScript(tty: "/dev/ttys001"),
                       TerminalLauncher.focusScript(tty: "/dev/ttys001")] {
            XCTAssertNotNil(NSAppleScript(source: script))
        }
        XCTAssertEqual(ITermLauncher.appleScript(for: items, joining: "/dev/ttys001")
            .components(separatedBy: "create tab").count - 1, items.count)
    }
}
