import XCTest
@testable import KnockCore

/// Runs the real script and edits real files, inside a throwaway home folder.
final class HookTests: XCTestCase {
    private var home: URL!
    private var support: URL { home.appending(path: "Library/Application Support/Knock") }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appending(path: "knock-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: support.appending(path: "events"), withIntermediateDirectories: true)
        try HookScript.write(to: support)
        try setPID("\(ProcessInfo.processInfo.processIdentifier)")
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: home) }

    private func setPID(_ text: String) throws { try (text + "\n").write(to: support.appending(path: "pid"), atomically: true, encoding: .utf8) }

    /// Runs the installed command line the way an agent does, and returns the events it left.
    private func run(_ command: String, env: [String: String] = [:], input: String = #"{"hook_event_name":"Stop","session_id":"s1","cwd":"/a/ömür"}"#, exits status: Int32 = 0) throws -> [HookEvent] {
        let process = Process(), stdin = Pipe(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"].merging(env) { $1 }
        process.standardInput = stdin
        process.standardOutput = output
        process.standardError = output
        try process.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        XCTAssertEqual(output.fileHandleForReading.readDataToEndOfFile(), Data(), "hooks must stay silent")
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, status)
        let events = support.appending(path: "events")
        return try FileManager.default.contentsOfDirectory(at: events, includingPropertiesForKeys: nil).map { file in
            XCTAssertEqual(file.pathExtension, "event")
            defer { try? FileManager.default.removeItem(at: file) }
            return try XCTUnwrap(HookEvent(file: Data(contentsOf: file)))
        }
    }

    private func command(_ agent: Agent, _ event: String) throws -> String {
        let settings = HookSettings(agent: agent, home: home)
        try settings.install()
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: settings.file)) as! [String: Any]
        let group = ((json["hooks"] as! [String: Any])[event] as! [[String: Any]]).last!
        return (group["hooks"] as! [[String: Any]])[0]["command"] as! String
    }

    func testInstalledCommandDelivers() throws {
        let events = try run(command(.claude, "Stop"), env: ["CLAUDE_CODE_ENTRYPOINT": "claude-desktop", "CLAUDE_CODE_HOST_SESSION_ID": "local_1"])
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].cwd, "/a/ömür")
        XCTAssertEqual(events[0].place, .link(URL(string: "claude://code/continue?session=local_1")!, label: "Claude"))
        XCTAssertEqual(try run(command(.codex, "Stop")).first?.agent, .codex)
    }

    func testTerminalLookupStaysSilent() throws {
        XCTAssertEqual(try run(command(.claude, "Stop"), env: ["TERM_PROGRAM": "Apple_Terminal", "CLAUDE_CODE_ENTRYPOINT": "cli"]).count, 1)
    }

    func testStaysOutOfTheWay() throws {
        let stop = try command(.claude, "Stop"), after = try command(.claude, "PostToolUse")
        let big = #"{"hook_event_name":"PostToolUse","session_id":"s1","x":""# + String(repeating: "a", count: 300_000) + "\"}"
        XCTAssertEqual(try run(after, input: big).count, 0, "nobody is blocked")
        try Data().write(to: support.appending(path: "blocked"))
        XCTAssertEqual(try run(after, input: big).count, 1)
        XCTAssertEqual(try run(stop, env: ["CLAUDE_CODE_ENTRYPOINT": "sdk-cli"]).count, 0, "scripted run")
        for pid in ["999999", "", "x"] {
            try setPID(pid)
            XCTAssertEqual(try run(stop).count, 0, "app not running")
        }
        try FileManager.default.removeItem(at: support.appending(path: "pid"))
        XCTAssertEqual(try run(stop).count, 0)
    }

    func testInstallKeepsEverythingElseAndRemoveRestoresIt() throws {
        let settings = HookSettings(agent: .claude, home: home)
        let original = """
        {
          "zeta": "a/b ğ",
          "hooks": {
            "Stop": [
              {
                "hooks": [
                  {
                    "type": "command",
                    "command": "/other/hook.sh"
                  }
                ]
              }
            ]
          },
          "alpha": 12345678901,
          "empty": []
        }

        """
        try FileManager.default.createDirectory(at: settings.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try original.write(to: settings.file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settings.file.path)

        XCTAssertFalse(settings.isInstalled)
        try settings.install()
        let once = try String(contentsOf: settings.file, encoding: .utf8)
        try settings.install()
        XCTAssertEqual(try String(contentsOf: settings.file, encoding: .utf8), once, "installing twice changes nothing")
        XCTAssertTrue(settings.isInstalled)
        XCTAssertTrue(once.contains("/other/hook.sh"))
        XCTAssertEqual(once.components(separatedBy: HookSettings.marker).count - 1, settings.definitions.count)

        try settings.remove()
        XCTAssertEqual(try String(contentsOf: settings.file, encoding: .utf8), original)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: settings.file.path)[.posixPermissions] as? Int, 0o600)
    }

    func testBrokenSettingsAreLeftAlone() throws {
        let settings = HookSettings(agent: .codex, home: home)
        try FileManager.default.createDirectory(at: settings.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        for broken in ["{ // yorum\n}", "[]", #"{"hooks": []}"#, #"{"hooks": {"Stop": {}}}"#] {
            try broken.write(to: settings.file, atomically: true, encoding: .utf8)
            XCTAssertThrowsError(try settings.install())
            XCTAssertEqual(try String(contentsOf: settings.file, encoding: .utf8), broken)
        }
    }

    /// A hook may do more than notify, so only the notification may go missing.
    func testOnlyTheNotificationIsQuietAndOnlyWhileKnockRuns() throws {
        let settings = HookSettings(agent: .claude, home: home)
        let bin = home.appending(path: "bin"), notified = home.appending(path: "notified"), ran = home.appending(path: "ran")
        for folder in [bin, settings.file.deletingLastPathComponent()] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try "#!/bin/sh\ntouch '\(notified.path)'\n".write(to: bin.appending(path: "terminal-notifier"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appending(path: "terminal-notifier").path)
        let own = "terminal-notifier -message blocked; x=$(osascript -e 'return 4'); [ \"$x\" = 4 ] && touch '\(ran.path)'; exit 2"
        func write(_ command: String) throws {
            try JSONSerialization.data(withJSONObject: ["hooks": ["Stop": [["hooks": [["type": "command", "command": command]]]]]]).write(to: settings.file)
        }
        func first() throws -> String {
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: settings.file)) as! [String: Any]
            return (((json["hooks"] as! [String: Any])["Stop"] as! [[String: Any]])[0]["hooks"] as! [[String: Any]])[0]["command"] as! String
        }
        /// Did the notification come through? The rest of the hook always has to.
        func notifies() throws -> Bool {
            for file in [notified, ran] { try? FileManager.default.removeItem(at: file) }
            _ = try run(first(), env: ["PATH": bin.path + ":/usr/bin:/bin"], exits: 2)
            XCTAssertTrue(FileManager.default.fileExists(atPath: ran.path))
            return FileManager.default.fileExists(atPath: notified.path)
        }
        try write(own)
        try settings.install()
        try settings.install()
        XCTAssertEqual(try first(), HookSettings.guardPrefix + own)
        XCTAssertFalse(try notifies())
        let running = try String(contentsOf: support.appending(path: "pid"), encoding: .utf8)
        try setPID("999999")
        XCTAssertTrue(try notifies(), "Knock is not running")
        try setPID(running)

        // Turned on in the settings: they fire next to Knock, and Knock stays connected.
        let connected = try String(contentsOf: settings.file, encoding: .utf8)
        try settings.setNotifiersQuiet(false)
        XCTAssertEqual(try first(), own)
        XCTAssertTrue(try notifies())
        XCTAssertTrue(settings.isInstalled)
        try settings.setNotifiersQuiet(true)
        XCTAssertEqual(try String(contentsOf: settings.file, encoding: .utf8), connected)

        // A prefix that skipped the whole hook is replaced, not stacked.
        try write(HookSettings.guardPrefix.components(separatedBy: "PATH=")[0] + "exit 0; " + own)
        try settings.setNotifiersQuiet(true)
        XCTAssertEqual(try first(), HookSettings.guardPrefix + own)
        try settings.remove()
        XCTAssertEqual(try first(), own)
    }

    /// Hooks that can allow or block something keep every byte. So do all of Codex's: it stops running
    /// a changed hook until it is trusted again.
    func testHooksThatDecideAndCodexHooksAreNeverChanged() throws {
        let own = "terminal-notifier -message blocked; exit 2"
        for (agent, event) in [(Agent.claude, "PreToolUse"), (.claude, "PermissionRequest"), (.claude, "UserPromptSubmit"), (.codex, "Stop")] {
            let settings = HookSettings(agent: agent, home: home)
            try FileManager.default.createDirectory(at: settings.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: ["hooks": [event: [["hooks": [["type": "command", "command": own]]]]]]).write(to: settings.file)
            for change in [settings.install, { try settings.setNotifiersQuiet(true) }, { try settings.setNotifiersQuiet(false) }, settings.remove] {
                try change()
                let json = try JSONSerialization.jsonObject(with: Data(contentsOf: settings.file)) as! [String: Any]
                let first = (((json["hooks"] as! [String: Any])[event] as! [[String: Any]])[0]["hooks"] as! [[String: Any]])[0]
                XCTAssertEqual(first["command"] as? String, own, event)
            }
        }
    }

    func testQuietOsascriptOnlySwallowsPlainNotifications() throws {
        let quiet = "'" + support.appending(path: "quiet/osascript").path + "'"
        // These would fail to compile if they reached the real osascript.
        _ = try run(quiet + #" -e 'display notification "x" (('"#)
        for more in [#"-e 'return 4' -e 'display notification "x" (('"#, "-e 'display notification \"x\"\n(('", #"-e '(( display notification "x"'"#] {
            _ = try run(quiet + " " + more + " 2>/dev/null", exits: 1)
        }
        _ = try run("[ \"$(\(quiet) -e 'return 4')\" = 4 ]")
    }

    func testChannelGoesBackToWhatItWas() throws {
        let settings = HookSettings(agent: .claude, home: home)
        XCTAssertNil(try settings.setChannel("notifications_disabled"), "no file, nothing to do")
        try settings.install()
        let before = try String(contentsOf: settings.file, encoding: .utf8)
        XCTAssertNil(try settings.setChannel("notifications_disabled"))
        XCTAssertEqual(try settings.setChannel("iterm2"), "notifications_disabled")
        XCTAssertEqual(try settings.setChannel(nil), "iterm2")
        XCTAssertEqual(try String(contentsOf: settings.file, encoding: .utf8), before)
    }

    func testCodexConfigRoundTrips() {
        let line = "tui.notifications = false # muted by Knock\n"
        XCTAssertEqual(CodexConfig.mute("model = \"x\"\n[a]\n"), line + "model = \"x\"\n[a]\n")
        XCTAssertTrue(CodexConfig.mute("[tui]\ntheme = \"a\"\n").hasPrefix("[tui]\nnotifications = false #"))
        for text in ["", "model = \"x\"\n\n[tui.keys]\na = 1\n", "[tui]\ntheme = \"a\"\n[b]\nnotifications = 1", "[tui] # hi\nnotifications = [\"a\"]\n",
                     "[tui]\nnotifications = [\n \"a\"\n]\n", "tui.notifications = true\n"] {
            let muted = CodexConfig.mute(text)
            XCTAssertEqual(CodexConfig.mute(muted), muted)
            XCTAssertEqual(CodexConfig.unmute(muted), text)
        }
        XCTAssertEqual(CodexConfig.mute("tui.notifications = true\n"), "tui.notifications = true\n")
    }
}
