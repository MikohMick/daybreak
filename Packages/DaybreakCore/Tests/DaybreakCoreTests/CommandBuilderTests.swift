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
        XCTAssertEqual(script.components(separatedBy: "keystroke \"t\" using command down").count - 1, items.count - 1)
        XCTAssertEqual(script.components(separatedBy: "in selected tab of front window").count - 1, items.count - 1)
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
