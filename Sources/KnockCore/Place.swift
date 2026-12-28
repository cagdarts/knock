import Foundation

/// Where a session lives, and so how to bring it to the front.
public enum Place: Equatable, Sendable {
    case link(URL, label: String)
    case iterm(session: String)
    case terminal(tty: String)
    case app(bundleID: String)
    case unknown

    init(agent: Agent, sessionID: String, entrypoint: String, hostSession: String,
         termProgram: String, bundleID: String, itermSession: String, tty: String) {
        // The desktop app's own id for the session. `claude://resume` takes the hook's id, but it
        // would import the session a second time, and `needs-input` only finds sessions with an open
        // permission prompt: for any other it opens the New session page.
        if agent == .claude, entrypoint == "claude-desktop" {
            if hostSession.wholeMatch(of: /local_[A-Za-z0-9-]{1,64}/) != nil,
               let url = URL(string: "claude://code/continue?session=\(hostSession)") {
                self = .link(url, label: "Claude")
            } else {
                self = .app(bundleID: "com.anthropic.claudefordesktop")
            }
            return
        }
        if termProgram == "iTerm.app", let id = itermSession.split(separator: ":").last.map(String.init), UUID(uuidString: id) != nil {
            self = .iterm(session: id)
        } else if termProgram == "Apple_Terminal", tty.wholeMatch(of: /ttys[0-9]{1,4}/) != nil {
            self = .terminal(tty: "/dev/" + tty)
        } else if !termProgram.isEmpty, !bundleID.isEmpty {
            self = .app(bundleID: bundleID)
        } else if agent == .codex, UUID(uuidString: sessionID) != nil, let url = URL(string: "codex://threads/\(sessionID)") {
            self = .link(url, label: "Codex")
        } else if !bundleID.isEmpty {
            self = .app(bundleID: bundleID)
        } else {
            self = .unknown
        }
    }

    /// The word next to the time: which app you will land in.
    public func label(for agent: Agent) -> String {
        if case .link(_, let label) = self { return label }
        return agent.name + " CLI"
    }
}
