import Foundation

/// The text of a row, short enough for one line.
public enum Phrase {
    static let limit = 46

    static func ask(_ event: HookEvent) -> String {
        let input = event.toolInput
        switch event.toolName {
        case "AskUserQuestion", "request_user_input":
            let question = ((input["questions"] as? [[String: Any]])?.first?["question"] as? String) ?? "Waiting for your choice"
            return "Asking · " + clip(question)
        case "ExitPlanMode":
            return "Plan ready for review"
        default:
            return "Needs permission · " + clip(subject(tool: event.toolName, input: input))
        }
    }

    private static func subject(tool: String, input: [String: Any]) -> String {
        if tool == "apply_patch" { return "edit files" }
        if let command = input["command"] as? String ?? (input["command"] as? [String])?.joined(separator: " ") {
            return firstLine(command)
        }
        if let path = (input["file_path"] ?? input["notebook_path"] ?? input["path"]) as? String {
            return (path as NSString).lastPathComponent
        }
        if let url = input["url"] as? String, let host = URL(string: url)?.host { return host }
        // mcp__server__tool
        let parts = tool.components(separatedBy: "__")
        return parts.count > 2 ? parts[2...].joined(separator: " ").replacingOccurrences(of: "_", with: " ") : tool
    }

    static func notice(_ event: HookEvent) -> String {
        event.string("notification_type") == "permission_prompt" ? "Needs permission" : "Asking · " + clip(event.string("message") ?? "")
    }

    static func waiting(_ reason: String?) -> String {
        reason.map { "Waiting · " + clip($0) } ?? "Waiting for you"
    }

    /// A turn that ends with a question is still waiting for you.
    static func end(_ event: HookEvent) -> (detail: String, isBlocked: Bool) {
        let lines = (event.string("last_assistant_message") ?? "").components(separatedBy: .newlines)
            .map(plain).filter { !$0.isEmpty }
        if let last = lines.last, last.hasSuffix("?") { return ("Asking · " + clip(lastSentence(last)), true) }
        return (lines.first.map { "Done · " + clip($0) } ?? "Done", false)
    }

    /// Nil when the turn left nothing running.
    static func background(_ event: HookEvent) -> String? {
        let tasks = event.backgroundTasks
        guard let first = tasks.first else { return nil }
        if tasks.count > 1 { return "In background · \(tasks.count) tasks" }
        let text = [first["description"], first["command"], first["name"]].lazy.compactMap { $0 as? String }.map(clip).first { !$0.isEmpty }
        return text.map { "In background · " + $0 } ?? "In background"
    }

    static func failure(_ event: HookEvent) -> String {
        "Failed · " + clip(firstLine(event.string("last_assistant_message") ?? event.string("error") ?? ""))
    }

    /// The folder name. A Claude worktree shows its repository.
    static func project(_ cwd: String) -> String {
        let repo = cwd.components(separatedBy: "/.claude/worktrees/")[0]
        let name = (repo as NSString).lastPathComponent
        return name.isEmpty ? "No folder" : name
    }

    public static func age(since: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(since) / 60)
        if minutes < 1 { return "now" }
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
    }

    private static func firstLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
    }

    private static func lastSentence(_ line: String) -> String {
        let body = line.dropLast()
        guard let end = body.lastIndex(where: { ".!?:".contains($0) }),
              body[body.index(after: end)...].first == " " else { return line }
        return String(line[line.index(after: end)...])
    }

    private static func plain(_ line: String) -> String {
        line.replacing(/\[([^\]]+)\]\([^)]*\)/) { String($0.1) }
            .replacing(/^\s*(#+|[-*>]|\d+\.)\s+/, with: "")
            .replacing(/[*`]/, with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    static func clip(_ text: String) -> String {
        let line = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return line.count <= limit ? line : line.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }
}
