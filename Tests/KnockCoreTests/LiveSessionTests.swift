import XCTest
@testable import KnockCore

/// Record files shaped like the real ones, in a throwaway home folder.
final class LiveSessionTests: XCTestCase {
    private var home: URL!
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appending(path: "knock-" + UUID().uuidString)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    private func write(_ json: [String: Any], _ path: String) throws {
        let file = home.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: json).write(to: file)
    }

    private func ms(_ offset: Double) -> Int { Int((t0.timeIntervalSince1970 + offset) * 1000) }

    /// `seen`: when the desktop app last had it in front.
    private func record(_ id: String, _ status: String, at offset: Double = 0, seen: Double? = nil, pid: Int = 10, extra: [String: Any] = [:]) throws {
        var json: [String: Any] = ["pid": pid, "sessionId": id, "cwd": "/Users/me/garden", "kind": "interactive", "entrypoint": "claude-desktop",
                                   "hostSessionId": "local_\(id)", "name": "Name \(id)", "status": status, "statusUpdatedAt": ms(offset)]
        json.merge(extra) { $1 }
        try write(json, ".claude/sessions/\(id).json")
        if let seen { try write(["lastFocusedAt": ms(seen), "isArchived": false], "Library/Application Support/Claude/claude-code-sessions/a/o/local_\(id).json") }
    }

    private func live() -> [LiveSession] { LiveSession.claude(home: home) { $0 != 99 } }

    private func event(_ name: String, _ id: String, more: String = "") -> HookEvent {
        HookEvent(file: Data("claude\tclaude-desktop\tlocal_\(id)\t\t\t\t\n{\"hook_event_name\":\"\(name)\",\"session_id\":\"\(id)\",\"cwd\":\"/Users/me/garden\"\(more)}".utf8))!
    }

    func testLaunchBringsInWhatWasThere() throws {
        try record("busy", "busy", extra: ["promptedAt": ms(-120)])
        try record("unread", "idle", seen: -60)
        try record("read", "idle", seen: 60)
        try record("waits", "waiting", extra: ["waitingFor": "permission prompt"])
        try record("dead", "busy", pid: 99)
        try record("script", "busy", extra: ["entrypoint": "sdk-cli"])
        try record("terminal", "busy", extra: ["entrypoint": "cli", "hostSessionId": ""])
        var store = SessionStore()
        store.sync(claude: live(), isLaunch: true)
        let rows = store.rows(now: t0 + 60)
        XCTAssertEqual(rows.map(\.title), ["Name waits", "Name unread", "Name busy"])
        XCTAssertEqual(rows.map(\.detail), ["Waiting · permission prompt", "Done", "Working · garden"])
        XCTAssertEqual(rows[2].since, t0 - 120)
        XCTAssertEqual(rows[2].place, .link(URL(string: "claude://code/continue?session=local_busy")!, label: "Claude"))

        var later = SessionStore()
        later.sync(claude: live())
        XCTAssertEqual(later.rows(now: t0).map(\.id), ["claude:waits", "claude:busy"], "finished ones only at launch")
    }

    func testDismissedStaysAwayAlsoAfterARestart() throws {
        try record("a", "idle", seen: -60)
        var store = SessionStore()
        store.sync(claude: live(), isLaunch: true)
        store.apply(event("PermissionRequest", "b"), at: t0)
        store.dismiss("claude:b", now: t0)
        store.dismiss("claude:a", now: t0)
        XCTAssertEqual(store.rows(now: t0).map(\.id), ["claude:b"], "only finished ones can be waved away")

        var restarted = SessionStore(dismissed: store.dismissed)
        restarted.sync(claude: live(), isLaunch: true)
        XCTAssertTrue(restarted.rows(now: t0).isEmpty)
        try record("a", "idle", at: 600, seen: -60)
        restarted.sync(claude: live(), isLaunch: true)
        XCTAssertEqual(restarted.rows(now: t0 + 600).map(\.id), ["claude:a"], "finished again since")
    }

    func testInterruptedTurnLeaves() throws {
        var store = SessionStore()
        store.apply(event("UserPromptSubmit", "a"), at: t0)
        try record("a", "idle", at: -30)
        store.sync(claude: live())
        XCTAssertEqual(store.rows(now: t0).map(\.state), [.working], "the record is older than the prompt")
        try record("a", "idle", at: 30)
        store.sync(claude: live())
        XCTAssertTrue(store.rows(now: t0).isEmpty)
    }

    func testBackgroundWorkIsNotAnInterruption() throws {
        var store = SessionStore()
        store.apply(event("UserPromptSubmit", "a"), at: t0)
        store.apply(event("Stop", "a", more: #","background_tasks":[{"id":"1","description":"Build"}]"#), at: t0 + 30)
        for (status, offset) in [("busy", 5.0), ("idle", 31), ("idle", 90)] {
            try record("a", status, at: offset)
            store.sync(claude: live())
            XCTAssertEqual(store.rows(now: t0).map(\.detail), ["In background · Build"], "\(status) \(offset)")
        }
        try record("a", "busy", at: 120)
        store.sync(claude: live())
        XCTAssertEqual(store.rows(now: t0).map(\.detail), ["Working · garden"], "the work came back")
        XCTAssertEqual(store.rows(now: t0).map(\.since), [t0 + 120])
        try record("a", "idle", at: 130)
        store.sync(claude: live())
        XCTAssertTrue(store.rows(now: t0).isEmpty, "and now you interrupted it")

        store.apply(event("Stop", "a", more: #","background_tasks":[{"id":"1"}]"#), at: t0 + 200)
        store.sync(claude: [])
        XCTAssertTrue(store.rows(now: t0).isEmpty, "the session was closed")
    }

    func testFinishedStaysUntilItWorksAgain() throws {
        var store = SessionStore()
        store.apply(event("Stop", "a"), at: t0)
        for (status, offset) in [("busy", -5.0), ("idle", 1)] {
            try record("a", status, at: offset)
            store.sync(claude: live())
            XCTAssertEqual(store.rows(now: t0).map(\.state), [.done], status)
        }
        try record("a", "busy", at: 20)
        store.sync(claude: live())
        XCTAssertEqual(store.rows(now: t0).map(\.state), [.working])
    }

    func testAClosedSessionStopsWorkingButStaysFinished() {
        var store = SessionStore()
        store.apply(event("UserPromptSubmit", "a"), at: t0)
        store.apply(event("Stop", "b"), at: t0)
        store.sync(claude: [])
        XCTAssertEqual(store.rows(now: t0).map(\.id), ["claude:b"])
    }

    func testCodexNames() throws {
        try FileManager.default.createDirectory(at: home.appending(path: ".codex"), withIntermediateDirectories: true)
        try "{\"id\":\"x\",\"thread_name\":\"Old\"}\nbroken\n{\"id\":\"x\",\"thread_name\":\"New\"}\n".write(to: home.appending(path: ".codex/session_index.jsonl"), atomically: true, encoding: .utf8)
        XCTAssertEqual(LiveSession.codexNames(home: home), ["x": "New"])
    }
}
