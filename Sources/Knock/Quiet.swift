import Foundation
import KnockCore

/// While Knock runs it does the calling, so the agents' own terminal notifications are off
/// unless you turn them on. Quitting puts back what was there.
/// The desktop apps read their own switches only when they start, so Knock leaves those alone.
enum Quiet {
    private static let off = "notifications_disabled"
    private static let before = "claudeChannelBefore"

    /// On unless you turned it off.
    static var isOn: Bool {
        get { !UserDefaults.standard.bool(forKey: "showsOriginals") }
        set {
            UserDefaults.standard.set(!newValue, forKey: "showsOriginals")
            Agent.allCases.forEach(end)
            Agent.allCases.forEach(begin)
        }
    }

    static func begin(_ agent: Agent) {
        let settings = HookSettings(agent: agent)
        guard settings.isInstalled else { return }
        try? settings.setNotifiersQuiet(isOn)
        guard isOn else { return }
        switch agent {
        case .claude:
            if let channel = try? settings.setChannel(off) ?? "", channel != off {
                UserDefaults.standard.set(channel, forKey: before)
            }
        case .codex:
            try? CodexConfig.setMuted(true)
        }
    }

    static func end(_ agent: Agent) {
        switch agent {
        case .claude:
            guard let channel = UserDefaults.standard.string(forKey: before) else { return }
            _ = try? HookSettings(agent: agent).setChannel(channel.isEmpty ? nil : channel)
            UserDefaults.standard.removeObject(forKey: before)
        case .codex:
            try? CodexConfig.setMuted(false)
        }
    }
}
