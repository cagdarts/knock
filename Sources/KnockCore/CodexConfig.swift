import Foundation

/// Turns the Codex CLI's own notifications off and back on in ~/.codex/config.toml.
/// Edits one marked line and leaves the rest of the file as it is.
public enum CodexConfig {
    static let mark = "# muted by Knock"
    private static let was = ", was: "

    public static func setMuted(_ muted: Bool, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
        let file = home.appending(path: ".codex/config.toml")
        guard let old = try? String(contentsOf: file, encoding: .utf8) else { return }
        let new = muted ? mute(old) : unmute(old)
        if new != old { try UserFile.write(new, to: file) }
    }

    static func mute(_ text: String) -> String {
        if text.contains(mark) { return text }
        var lines = text.components(separatedBy: "\n")
        guard let table = lines.firstIndex(where: { $0.wholeMatch(of: /\s*\[tui\]\s*(#.*)?/) != nil }) else {
            let root = lines.prefix { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("[") }
            // Already set some other way: leave it to the user.
            if root.contains(where: { $0.firstMatch(of: /^\s*tui(\.notifications)?\s*=/) != nil }) { return text }
            lines.insert("tui.notifications = false \(mark)", at: 0)
            return lines.joined(separator: "\n")
        }
        let end = lines[(table + 1)...].firstIndex { $0.firstMatch(of: /^\s*\[/) != nil } ?? lines.endIndex
        if let key = lines[(table + 1)..<end].firstIndex(where: { $0.firstMatch(of: /^\s*notifications\s*=/) != nil }) {
            // A list spread over several lines cannot be swapped line by line.
            if lines[key].contains("["), !lines[key].contains("]") { return text }
            lines[key] = "notifications = false \(mark)\(was)\(lines[key])"
        } else {
            lines.insert("notifications = false \(mark)", at: table + 1)
        }
        return lines.joined(separator: "\n")
    }

    static func unmute(_ text: String) -> String {
        text.components(separatedBy: "\n").compactMap { line -> String? in
            guard let range = line.range(of: mark) else { return line }
            let rest = line[range.upperBound...]
            return rest.hasPrefix(was) ? String(rest.dropFirst(was.count)) : nil
        }.joined(separator: "\n")
    }
}
