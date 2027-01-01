import XCTest
@testable import KnockCore

final class SessionStoreTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let desktop = "claude\tclaude-desktop\tlocal_273a-1\t\tcom.anthropic.claudefordesktop\t\t"
    private let codexID = "019b0000-1111-7222-8333-444455556666"

    private func event(_ name: String, _ extra: [String: Any] = [:], session: String = "s1", cwd: String = "/Users/me/garden", header: String? = nil) -> HookEvent {
        var json: [String: Any] = ["hook_event_name": name, "session_id": session, "cwd": cwd]
        json.merge(extra) { $1 }
        return HookEvent(file: Data((header ?? desktop).utf8) + Data("\n".utf8) + (try! JSONSerialization.data(withJSONObject: json)))!
    }

    private func rows(_ events: [HookEvent], after: TimeInterval = 60) -> [Row] {
        var store = SessionStore()
        for (i, e) in events.enumerated() { store.apply(e, at: t0 + Double(i)) }
        return store.rows(now: t0 + after)
    }

    private let push: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "git push origin main", "description": "Push"]]

    func testPermissionShowsAndClearsWhenThatCallFinishes() {
        let ask = event("PermissionRequest", push)
        XCTAssertEqual(rows([ask]).first?.detail, "Needs permission · git push origin main")
        XCTAssertEqual(rows([ask]).first?.project, "garden")
        XCTAssertEqual(rows([ask]).first?.state, .blocked)
        XCTAssertEqual(rows([ask, event("PostToolUse", push)]).map(\.state), [.working])
    }

    func testAnotherParallelCallDoesNotClearThePermission() {
        let other = event("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": "ls"]])
        XCTAssertEqual(rows([event("PermissionRequest", push), other]).map(\.state), [.blocked])
    }

    func testLateNoticeDoesNotReplaceTheRealReason() {
        let notice = event("Notification", ["notification_type": "permission_prompt", "message": "Claude needs your permission"])
        XCTAssertEqual(rows([event("PermissionRequest", push), notice]).first?.detail, "Needs permission · git push origin main")
        XCTAssertEqual(rows([notice]).first?.detail, "Needs permission")
        XCTAssertEqual(rows([notice, event("PostToolUse", push)]).map(\.state), [.working])
    }

    func testQuestionIsOneRowAndClearsWithItsAnswer() {
        let input: [String: Any] = ["questions": [["question": "Hangi fırça seti kalsın?"]]]
        let asked = [event("PreToolUse", ["tool_name": "AskUserQuestion", "tool_input": input]),
                     event("PermissionRequest", ["tool_name": "AskUserQuestion", "tool_input": input])]
        XCTAssertEqual(rows(asked).map(\.detail), ["Asking · Hangi fırça seti kalsın?"])
        let answered = input.merging(["answers": ["Hangi fırça seti kalsın?": "A"]]) { $1 }
        XCTAssertEqual(rows(asked + [event("PostToolUse", ["tool_name": "AskUserQuestion", "tool_input": answered])]).map(\.state), [.working])
    }

    func testStop() {
        let done = rows([event("Stop", ["last_assistant_message": "## **Testler geçti**\n\n3 dosya değişti."])]).first
        XCTAssertEqual(done?.detail, "Done · Testler geçti")
        XCTAssertEqual(done?.state, .done)
        let asks = rows([event("Stop", ["last_assistant_message": "Hazır.\n\nİkisi de olur. Hangisini yapayım?"])]).first
        XCTAssertEqual(asks?.detail, "Asking · Hangisini yapayım?")
        XCTAssertEqual(asks?.state, .blocked)
    }

    func testBackgroundWorkKeepsASessionWorking() {
        let build: [String: Any] = ["id": "1", "type": "shell", "status": "running", "description": "Build the app", "command": "make"]
        func stop(_ message: String, _ tasks: [[String: Any]]) -> HookEvent { event("Stop", ["last_assistant_message": message, "background_tasks": tasks]) }
        XCTAssertEqual(rows([stop("Bekliyorum", [build])]).map(\.detail), ["In background · Build the app"])
        XCTAssertEqual(rows([stop("Bekliyorum", [build])]).map(\.state), [.working])
        XCTAssertEqual(rows([stop("Bekliyorum", [build, build, build])]).map(\.detail), ["In background · 3 tasks"])
        XCTAssertEqual(rows([stop("Bekliyorum", [["id": "1"]])]).map(\.detail), ["In background"])
        XCTAssertEqual(rows([stop("Bekliyorum", [build]), stop("Hazır", [])]).map(\.detail), ["Done · Hazır"])
        XCTAssertEqual(rows([stop("Bekliyorum", [build]), event("UserPromptSubmit")]).map(\.detail), ["Working"])

        var store = SessionStore()
        store.apply(stop("Hangisini kurayım?", [build]), at: t0)
        XCTAssertEqual(store.rows(now: t0).map(\.state), [.blocked], "a question needs you, whatever is running")
        store.open("claude:s1")
        XCTAssertEqual(store.rows(now: t0).map(\.detail), ["In background · Build the app"])
    }

    func testListeningToAnArtifactIsNoWork() {
        let build: [String: Any] = ["id": "1", "type": "shell", "status": "running", "description": "Build the app", "command": "make"]
        let listener: [String: Any] = ["id": "2", "type": "monitor", "status": "running", "description": "live updates for artifact https://claude.ai/code/artifact/1"]
        func stop(_ tasks: [[String: Any]]) -> HookEvent { event("Stop", ["last_assistant_message": "Hazır", "background_tasks": tasks]) }
        XCTAssertEqual(rows([stop([listener])]).map(\.detail), ["Done · Hazır"])
        XCTAssertEqual(rows([stop([listener])]).map(\.state), rows([stop([])]).map(\.state))
        XCTAssertEqual(rows([stop([listener, build])]).map(\.detail), ["In background · Build the app"])
    }

    func testReplyStartsWorkAndEndClears() {
        XCTAssertEqual(rows([event("Stop"), event("UserPromptSubmit")]).map(\.detail), ["Working"])
        for name in ["SessionEnd", "Interrupt"] {
            XCTAssertTrue(rows([event("Stop"), event(name)]).isEmpty, name)
        }
    }

    func testOrderAndExpiry() {
        let list = [event("UserPromptSubmit", session: "busy"), event("PermissionRequest", push, session: "old"), event("Stop", session: "done"), event("StopFailure", ["error": "rate_limit"], session: "new")]
        XCTAssertEqual(rows(list).map(\.id), ["claude:new", "claude:old", "claude:done", "claude:busy"])
        XCTAssertEqual(rows(list, after: 13 * 3600).map(\.id), ["claude:new", "claude:old", "claude:busy"])
    }

    func testOpening() {
        var store = SessionStore()
        store.apply(event("PermissionRequest", push, session: "asks"), at: t0)
        store.apply(event("Stop", session: "done"), at: t0)
        store.open("claude:asks")
        store.open("claude:done")
        XCTAssertEqual(store.rows(now: t0).map(\.id), ["claude:asks"])
        XCTAssertEqual(store.rows(now: t0).map(\.state), [.working])
    }

    func testPlaces() {
        func place(_ header: String, session: String = "s1") -> Place { event("Stop", session: session, header: header).place }
        XCTAssertEqual(place(desktop), .link(URL(string: "claude://code/continue?session=local_273a-1")!, label: "Claude"))
        XCTAssertEqual(place("claude\tclaude-desktop\tlocal_x&y=1\t\t\t\t"), .app(bundleID: "com.anthropic.claudefordesktop"))
        XCTAssertEqual(place("codex\t\t\t\tcom.openai.codex\t\t", session: codexID), .link(URL(string: "codex://threads/\(codexID)")!, label: "Codex"))
        let guid = "5C2F6A9E-0B1D-4E55-9A50-0123456789AB"
        // A CLI started inside a desktop session inherits its id, but lives in the terminal.
        XCTAssertEqual(place("claude\tcli\tlocal_1\tiTerm.app\tcom.googlecode.iterm2\tw0t1p0:\(guid)\t"), .iterm(session: guid))
        XCTAssertEqual(place("codex\t\t\tiTerm.app\tcom.googlecode.iterm2\tw0t0p0:\" & evil\t", session: codexID), .app(bundleID: "com.googlecode.iterm2"))
        XCTAssertEqual(place("claude\tcli\t\tApple_Terminal\tcom.apple.Terminal\t\tttys004"), .terminal(tty: "/dev/ttys004"))
        XCTAssertEqual(place("claude\tclaude-vscode\t\tvscode\tcom.microsoft.VSCode\t\t"), .app(bundleID: "com.microsoft.VSCode"))
    }

    func testPhrases() {
        XCTAssertEqual(Phrase.project("/Users/me/garden/.claude/worktrees/fix-1/ios"), "garden")
        XCTAssertEqual(Phrase.clip(String(repeating: "a", count: 80)).count, Phrase.limit)
        XCTAssertEqual(Phrase.age(since: t0, now: t0 + 59), "now")
        XCTAssertEqual(Phrase.age(since: t0, now: t0 + 7300), "2h")
        XCTAssertEqual(Phrase.ask(event("PermissionRequest", ["tool_name": "mcp__gmail__send_message", "tool_input": [:]])), "Needs permission · send message")
        XCTAssertEqual(Phrase.ask(event("PermissionRequest", ["tool_name": "apply_patch", "tool_input": ["command": "*** Begin Patch"]])), "Needs permission · edit files")
    }
}
