import Foundation

public enum Agent: String, CaseIterable, Sendable {
    case claude, codex

    public var name: String { self == .claude ? "Claude" : "Codex" }
    /// The desktop app. Codex lives in the ChatGPT app.
    public var appName: String { self == .claude ? "Claude" : "ChatGPT" }
    public var appID: String { self == .claude ? "com.anthropic.claudefordesktop" : "com.openai.codex" }
}

/// One event file: a tab separated line about where the agent runs, then the hook's own JSON.
public struct HookEvent {
    public let agent: Agent
    public let name: String
    public let sessionID: String
    public let cwd: String
    public let place: Place
    let json: [String: Any]

    public init?(file data: Data) {
        guard let newline = data.firstIndex(of: UInt8(ascii: "\n")),
              let header = String(data: data[..<newline], encoding: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data[data.index(after: newline)...])) as? [String: Any],
              let name = json["hook_event_name"] as? String,
              let sessionID = json["session_id"] as? String, !sessionID.isEmpty
        else { return nil }
        let fields = header.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 7, let agent = Agent(rawValue: fields[0]) else { return nil }

        self.agent = agent
        self.name = name
        self.sessionID = sessionID
        self.cwd = json["cwd"] as? String ?? ""
        self.json = json
        self.place = Place(agent: agent, sessionID: sessionID, entrypoint: fields[1], hostSession: fields[2],
                           termProgram: fields[3], bundleID: fields[4], itermSession: fields[5], tty: fields[6])
    }

    func string(_ key: String) -> String? { json[key] as? String }
    var toolName: String { string("tool_name") ?? "" }
    var toolInput: [String: Any] { json["tool_input"] as? [String: Any] ?? [:] }
    /// What is still running when a turn ends: commands, subagents, monitors.
    /// What the turn left running. Claude also lists the listener it keeps on an artifact it published:
    /// that only waits for comments, for as long as the session is open, so it is no work.
    var backgroundTasks: [[String: Any]] {
        (json["background_tasks"] as? [[String: Any]] ?? []).filter {
            ($0["description"] as? String)?.hasPrefix("live updates for artifact") != true
        }
    }

    /// The same call has the same key in PermissionRequest and PostToolUse. Answers are added to
    /// a question's input afterwards, so questions and plans go by tool name alone.
    var callKey: String {
        if HookEvent.questionTools.contains(toolName) { return toolName }
        let input = (try? JSONSerialization.data(withJSONObject: toolInput, options: .sortedKeys)) ?? Data()
        return toolName + "\n" + String(decoding: input, as: UTF8.self)
    }

    static let questionTools: Set<String> = ["AskUserQuestion", "ExitPlanMode", "request_user_input"]
}
