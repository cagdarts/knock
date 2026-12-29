import Foundation

/// A line in the list.
public struct Row: Equatable, Sendable {
    /// In the order they are listed.
    public enum State: Int, Sendable { case blocked, done, working }

    public let id: String
    public let title: String
    public let project: String
    public let detail: String
    public let source: String
    public let state: State
    public let since: Date
    public let place: Place
}

/// Turns hook events, and what the agents record themselves, into the list. Pure: no files, no UI.
public struct SessionStore {
    private struct Ask {
        let key: String
        let detail: String
        let since: Date
    }

    /// Blocked while there are asks, over once it ended, and otherwise working.
    private struct Session {
        var agent: Agent
        var cwd: String
        var place: Place
        var started: Date
        var asks: [Ask] = []
        var ended: (detail: String, isBlocked: Bool, since: Date)?
        /// The turn is over, but work it left running goes on.
        var background: (detail: String, since: Date)?
    }

    static let noticeKey = "notice"
    /// A finished session nobody opened stops being news.
    static let finishedLifetime: TimeInterval = 12 * 3600

    private var sessions: [String: Session] = [:]
    private var names: [String: String] = [:]
    /// Finished sessions you waved away, by when they had finished. Kept, so a restart does not bring them back.
    public private(set) var dismissed: [String: Date] = [:]

    public init(dismissed: [String: Date] = [:]) { self.dismissed = dismissed }

    private static func id(_ agent: Agent, _ sessionID: String) -> String { agent.rawValue + ":" + sessionID }

    // MARK: Hooks

    public mutating func apply(_ event: HookEvent, at date: Date) {
        let id = Self.id(event.agent, event.sessionID)
        var session = sessions[id] ?? Session(agent: event.agent, cwd: event.cwd, place: event.place, started: date)
        if !event.cwd.isEmpty { session.cwd = event.cwd }
        session.place = event.place

        switch event.name {
        case "UserPromptSubmit":
            session.started = date
            session.asks = []
            session.ended = nil
            session.background = nil
        case "PermissionRequest", "PreToolUse":
            // PreToolUse is only registered for the tools that ask you something.
            guard event.name == "PermissionRequest" || HookEvent.questionTools.contains(event.toolName) else { return }
            session.ended = nil
            session.asks.removeAll { $0.key == Self.noticeKey }
            if !session.asks.contains(where: { $0.key == event.callKey }) {
                session.asks.append(Ask(key: event.callKey, detail: Phrase.ask(event), since: date))
            }
        case "Notification":
            // Arrives seconds after PermissionRequest. Alone, it is a prompt that has no other hook.
            guard session.asks.isEmpty else { return }
            session.ended = nil
            session.asks.append(Ask(key: Self.noticeKey, detail: Phrase.notice(event), since: date))
        case "PostToolUse", "PostToolUseFailure":
            guard sessions[id] != nil else { return }
            session.asks.removeAll { $0.key == event.callKey || $0.key == Self.noticeKey }
        case "Stop":
            session.asks = []
            // With background work left, the session goes on by itself. A question still needs you.
            let end = Phrase.end(event)
            session.background = Phrase.background(event).map { ($0, date) }
            session.ended = session.background == nil || end.isBlocked ? (end.detail, end.isBlocked, date) : nil
        case "StopFailure":
            session.asks = []
            session.ended = (Phrase.failure(event), true, date)
        case "SessionEnd", "Interrupt":
            sessions[id] = nil
            return
        default:
            return
        }
        sessions[id] = session
    }

    // MARK: The agents' own records

    /// - isLaunch: also bring in what finished before Knock was there to hear it.
    public mutating func sync(claude live: [LiveSession], codexNames: [String: String] = [:], isLaunch: Bool = false) {
        for (id, name) in codexNames { names[Self.id(.codex, id)] = name }
        for record in live {
            let id = Self.id(.claude, record.sessionID)
            names[id] = record.name ?? names[id]

            if var session = sessions[id] {
                if let ended = session.ended {
                    // Went on without a new prompt, for example when background work came back.
                    guard record.status == .busy, record.changed > ended.since + 1 else { continue }
                    session.ended = nil
                    session.background = nil
                    session.started = record.changed
                    sessions[id] = session
                } else if let background = session.background {
                    // Idle is normal here. Busy again: the work came back and a new turn started.
                    guard record.status == .busy, record.changed > background.since + 1 else { continue }
                    session.background = nil
                    session.started = record.changed
                    sessions[id] = session
                } else if session.asks.isEmpty, record.status == .idle, record.changed > session.started + 1 {
                    // You interrupted it.
                    sessions[id] = nil
                }
                continue
            }

            // A terminal's tab is only known once a hook reports it.
            guard case .link = record.place else { continue }
            var session = Session(agent: .claude, cwd: record.cwd, place: record.place, started: record.prompted ?? record.changed)
            switch record.status {
            case .busy: break
            case .waiting: session.asks = [Ask(key: Self.noticeKey, detail: Phrase.waiting(record.waitingFor), since: record.changed)]
            case .idle:
                guard isLaunch, record.isUnread, dismissed[id].map({ record.changed > $0 + 60 }) ?? true else { continue }
                session.ended = ("Done", false, record.changed)
            }
            sessions[id] = session
        }

        let alive = Set(live.map { Self.id(.claude, $0.sessionID) })
        sessions = sessions.filter { id, session in
            session.agent != .claude || session.ended != nil || !session.asks.isEmpty || alive.contains(id)
        }
    }

    // MARK: List

    /// You are on your way to this session, so it no longer needs to call you.
    /// One that is still running moves down to the working ones.
    public mutating func open(_ id: String) {
        guard let session = sessions[id] else { return }
        if session.ended != nil, session.background == nil { return sessions[id] = nil }
        sessions[id]?.ended = nil
        sessions[id]?.asks = []
    }

    /// You do not need to see that this one is done.
    public mutating func dismiss(_ id: String, now: Date) {
        guard let ended = sessions[id]?.ended, !ended.isBlocked else { return }
        sessions[id] = nil
        dismissed = dismissed.filter { now.timeIntervalSince($0.value) < Self.finishedLifetime }
        dismissed[id] = ended.since
    }

    public func rows(now: Date) -> [Row] {
        sessions.compactMap { id, session -> Row? in
            let project = Phrase.project(session.cwd)
            let name = names[id]
            let line: (state: Row.State, detail: String, since: Date)
            if let ask = session.asks.last {
                line = (.blocked, ask.detail, ask.since)
            } else if let ended = session.ended {
                guard ended.isBlocked || now.timeIntervalSince(ended.since) < Self.finishedLifetime else { return nil }
                line = (ended.isBlocked ? .blocked : .done, ended.detail, ended.since)
            } else if let background = session.background {
                line = (.working, background.detail, session.started)
            } else {
                line = (.working, name == nil ? "Working" : "Working · " + project, session.started)
            }
            return Row(id: id, title: name ?? project, project: project, detail: line.detail,
                       source: session.place.label(for: session.agent), state: line.state, since: line.since, place: session.place)
        }
        .sorted { ($1.state.rawValue, $0.since, $0.id) > ($0.state.rawValue, $1.since, $1.id) }
    }
}
