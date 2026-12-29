import Foundation

/// A session as the agent itself records it. Claude Code keeps one small file per running
/// session in ~/.claude/sessions. This is how Knock knows about sessions that were already
/// open when it started, about names, and about turns you interrupted (no hook reports those).
public struct LiveSession {
    public enum Status: String { case busy, idle, waiting }

    let sessionID: String
    let name: String?
    let cwd: String
    let status: Status
    let waitingFor: String?
    let changed: Date
    let prompted: Date?
    let place: Place
    private let host: String
    private let home: URL
    /// Finished, and not opened in the desktop app since. Reads a file of about 1 MB, so ask only at launch.
    var isUnread: Bool { status == .idle && Self.isUnread(host: host, finished: changed, home: home) }

    /// - isAlive: a crashed session leaves its file behind.
    public static func claude(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                              isAlive: (Int32) -> Bool = { kill($0, 0) == 0 }) -> [LiveSession] {
        let folder = home.appending(path: ".claude/sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            guard let json = object(file), let pid = json["pid"] as? Int32, isAlive(pid) else { return nil }
            return LiveSession(json, home: home)
        }
    }

    private init?(_ json: [String: Any], home: URL) {
        let entrypoint = json["entrypoint"] as? String ?? ""
        guard let id = json["sessionId"] as? String, json["kind"] as? String ?? "interactive" == "interactive",
              !entrypoint.hasPrefix("sdk-"), json["spare"] as? Bool != true,
              let status = (json["status"] as? String).flatMap(Status.init),
              let changed = Self.date(json["statusUpdatedAt"] ?? json["updatedAt"]) else { return nil }
        let host = json["hostSessionId"] as? String ?? ""
        sessionID = id
        name = (json["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        cwd = json["cwd"] as? String ?? ""
        self.status = status
        waitingFor = json["waitingFor"] as? String
        self.changed = changed
        prompted = Self.date(json["promptedAt"])
        place = Place(agent: .claude, sessionID: id, entrypoint: entrypoint, hostSession: host,
                      termProgram: "", bundleID: "", itermSession: "", tty: "")
        self.host = host
        self.home = home
    }

    private static func isUnread(host: String, finished: Date, home: URL) -> Bool {
        guard host.wholeMatch(of: /local_[A-Za-z0-9-]{1,64}/) != nil else { return false }
        // claude-code-sessions/<account>/<organization>/local_….json
        let root = home.appending(path: "Library/Application Support/Claude/claude-code-sessions")
        for account in subfolders(root) {
            for organization in subfolders(account) {
                guard let json = object(organization.appending(path: host + ".json")) else { continue }
                guard json["isArchived"] as? Bool != true, let seen = date(json["lastFocusedAt"]) else { return false }
                return seen < finished
            }
        }
        return false
    }

    /// Codex appends a line every time it names a thread, so the last one counts.
    public static func codexNames(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String: String] {
        guard let text = try? String(contentsOf: home.appending(path: ".codex/session_index.jsonl"), encoding: .utf8) else { return [:] }
        var names: [String: String] = [:]
        for line in text.split(separator: "\n") {
            guard let json = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let id = json["id"] as? String, let name = json["thread_name"] as? String, !name.isEmpty else { continue }
            names[id] = name
        }
        return names
    }

    private static func subfolders(_ folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    private static func object(_ file: URL) -> [String: Any]? {
        (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    }

    private static func date(_ value: Any?) -> Date? {
        (value as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
    }
}
