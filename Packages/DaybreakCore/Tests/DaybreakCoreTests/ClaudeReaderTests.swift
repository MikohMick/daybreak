import XCTest
@testable import DaybreakCore

final class ClaudeReaderTests: XCTestCase {
    static let root = Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("claude")
    let reader = ClaudeReader(root: ClaudeReaderTests.root)

    func session(_ prefix: String, in sessions: [AgentSession]) -> AgentSession? {
        sessions.first { $0.id.hasPrefix(prefix) }
    }

    func date(_ iso: String) -> Date { Timestamps.parse(iso)! }

    func testFindsOnlyRealSessions() {
        let ids = Set(reader.readSessions().map { String($0.id.prefix(4)) })
        // 7777 is empty, 8888 is garbage; plugin files in subfolders and the Ads folder are ignored.
        XCTAssertEqual(ids, ["1111", "2222", "3333", "4444", "5555", "6666"])
        XCTAssertFalse(reader.sessionFiles().contains { $0.path.contains("vercel-plugin") })
    }

    func testFolderWithSpacesTitlePromptAndModel() throws {
        let s = try XCTUnwrap(session("1111", in: reader.readSessions()))
        XCTAssertEqual(s.agent, .claude)
        XCTAssertEqual(s.id, "11111111-1111-4111-8111-111111111111")
        // The start folder, not the subfolder the work moved into later.
        XCTAssertEqual(s.cwd.path, "/Users/demo/Desktop/My Projects/Coffee Shop")
        XCTAssertEqual(s.title, "Coffee shop menu and checkout fixes") // the latest of two titles
        XCTAssertEqual(s.lastUserPrompt, "fix the checkout button colour")
        XCTAssertEqual(s.model, "claude-opus-5-5")
        XCTAssertEqual(s.lastAssistantSnippet, "Fixed: the button now uses the brand green.")
        XCTAssertEqual(s.gitBranch, "main")
        // The sub-agent line at 14:07 doesn't count as activity.
        XCTAssertEqual(s.lastActivityAt, date("2026-11-27T14:06:30.000Z"))
        XCTAssertEqual(s.startedAt, date("2026-11-27T06:02:00.000Z"))
    }

    func testTwoSessionsInOneFolderStaySeparate() throws {
        let sessions = reader.readSessions()
        let a = try XCTUnwrap(session("1111", in: sessions))
        let b = try XCTUnwrap(session("2222", in: sessions))
        XCTAssertEqual(a.cwd, b.cwd)
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertEqual(b.title, "Coffee shop README")
        XCTAssertEqual(b.model, "claude-sonnet-5-5")
    }

    func testApostropheAndUnicodeFolderAndFallbacks() throws {
        let s = try XCTUnwrap(session("4444", in: reader.readSessions()))
        XCTAssertEqual(s.cwd.path, "/Users/demo/Desktop/Mick's Stuff/Idées ☕")
        XCTAssertNil(s.title)
        XCTAssertEqual(s.displayName, "Idées ☕") // falls back to the folder name
        XCTAssertEqual(s.lastUserPrompt, "brainstorm names") // no last-prompt record: the typed prompt
    }

    func testLongRunningSessionKeepsItsStart() throws {
        let s = try XCTUnwrap(session("5555", in: reader.readSessions()))
        XCTAssertEqual(s.startedAt, date("2026-11-01T09:00:00.000Z"))
        XCTAssertEqual(s.lastActivityAt, date("2026-11-27T16:25:00.000Z"))
    }

    func testEmptyGarbageAndMissingData() {
        let fixtures = Self.root.appendingPathComponent("projects")
        XCTAssertNil(reader.read(fixtures.appendingPathComponent("-Users-demo-Code-empty/77777777-7777-4777-8777-777777777777.jsonl")))
        XCTAssertNil(reader.read(fixtures.appendingPathComponent("-Users-demo-Code-garbage/88888888-8888-4888-8888-888888888888.jsonl")))
        let missing = ClaudeReader(root: URL(fileURLWithPath: "/nonexistent/daybreak-\(UUID().uuidString)"))
        XCTAssertEqual(missing.readSessions(), [])
    }

    func testScanningFindsActivityBeyondTheParsedTail() throws {
        // A big session whose last 256 KB covers only minutes: yesterday's activity must still be found.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("daybreak-\(UUID().uuidString)")
        let folder = dir.appendingPathComponent("projects/-Users-demo-Long")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = folder.appendingPathComponent("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.jsonl")
        func line(_ ts: String, pad: Int) -> String {
            #"{"type":"user","cwd":"/Users/demo/Long","sessionId":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","timestamp":""# + ts
                + #"","message":{"role":"user","content":"work"},"pad":""# + String(repeating: "x", count: pad) + #""}"#
        }
        var text = ""
        for hour in 9...17 { text += line(String(format: "2026-11-27T%02d:00:00.000Z", hour), pad: 300_000) + "\n" } // yesterday, ~2.7 MB
        text += line("2026-11-28T08:00:00.000Z", pad: 10) + "\n" // today, the only thing in the tail
        try text.write(to: file, atomically: true, encoding: .utf8)
        let s = try XCTUnwrap(ClaudeReader(root: dir).read(file))
        XCTAssertTrue(s.activity.contains(Timestamps.parse("2026-11-27T12:00:00.000Z")!))
        XCTAssertEqual(s.lastActivityAt, Timestamps.parse("2026-11-28T08:00:00.000Z"))
    }

    func testSortedMostRecentFirst() {
        let sessions = reader.readSessions()
        XCTAssertEqual(sessions.first.map { String($0.id.prefix(4)) }, "3333")
        XCTAssertEqual(sessions.map(\.lastActivityAt), sessions.map(\.lastActivityAt).sorted(by: >))
    }

    /// A 60 MB session must be read quickly: only its head and tail are touched.
    func testHugeFileIsReadQuickly() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("daybreak-\(UUID().uuidString)")
        let folder = dir.appendingPathComponent("projects/-Users-demo-Big")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = folder.appendingPathComponent("99999999-9999-4999-8999-999999999999.jsonl")
        let first = #"{"type":"user","cwd":"/Users/demo/Big Project","sessionId":"99999999-9999-4999-8999-999999999999","timestamp":"2026-11-20T09:00:00.000Z","message":{"role":"user","content":"start"}}"#
        let filler = #"{"type":"api-request","sessionId":"x","params":{"blob":""# + String(repeating: "x", count: 4000) + #""}}"#
        let last = #"{"type":"assistant","cwd":"/Users/demo/Big Project","sessionId":"99999999-9999-4999-8999-999999999999","timestamp":"2026-11-27T18:00:00.000Z","message":{"role":"assistant","model":"claude-opus-5-5","content":[{"type":"text","text":"done"}]}}"#
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        handle.write(Data((first + "\n").utf8))
        let block = Data(String(repeating: filler + "\n", count: 1000).utf8) // ~4 MB
        for _ in 0..<15 { handle.write(block) }
        handle.write(Data((last + "\n").utf8))
        try handle.close()

        let started = Date()
        let s = try XCTUnwrap(ClaudeReader(root: dir).readSessions().first)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0)
        XCTAssertEqual(s.cwd.path, "/Users/demo/Big Project")
        XCTAssertEqual(s.lastActivityAt, date("2026-11-27T18:00:00.000Z"))
        XCTAssertEqual(s.lastAssistantSnippet, "done")
    }
}
