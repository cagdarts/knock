import Foundation
import JavaScriptCore

/// Adds and removes this app's hooks in ~/.claude/settings.json and ~/.codex/hooks.json.
/// JavaScriptCore does the editing because its JSON keeps the order of the user's keys.
public struct HookSettings {
    public enum Failure: LocalizedError {
        case unreadable(String)
        public var errorDescription: String? {
            switch self {
            case .unreadable(let path): return "\(path) is not valid JSON, so Knock left it alone."
            }
        }
    }

    let agent: Agent
    let home: URL
    public init(agent: Agent, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.agent = agent
        self.home = home
    }

    public var file: URL { home.appending(path: agent == .claude ? ".claude/settings.json" : ".codex/hooks.json") }
    /// Has the agent ever run on this Mac?
    public var isAgentPresent: Bool { FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) }

    static let marker = "/Knock/hook.sh"

    /// Codex asks for trust again whenever a definition changes, so keep these stable.
    var definitions: [(event: String, matcher: String?, isAfter: Bool)] {
        switch agent {
        case .claude:
            return [("PermissionRequest", nil, false), ("PreToolUse", "AskUserQuestion|ExitPlanMode", false),
                    ("Notification", "permission_prompt|elicitation_dialog|elicitation_url_dialog", false),
                    ("PostToolUse", nil, true), ("PostToolUseFailure", nil, true),
                    ("Stop", nil, false), ("StopFailure", nil, false),
                    ("UserPromptSubmit", nil, false), ("SessionEnd", nil, false)]
        case .codex:
            return [("PermissionRequest", nil, false), ("PreToolUse", "request_user_input", false),
                    ("PostToolUse", nil, true), ("Stop", nil, false), ("Interrupt", nil, false),
                    ("UserPromptSubmit", nil, false), ("SessionEnd", nil, false)]
        }
    }

    public var isInstalled: Bool {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return text.replacingOccurrences(of: "\\/", with: "/").contains(Self.marker)
    }

    public func install() throws {
        if !isInstalled, FileManager.default.fileExists(atPath: file.path) {
            let backup = file.appendingPathExtension("knock-backup")
            try? FileManager.default.removeItem(at: backup)
            try FileManager.default.copyItem(at: file.resolvingSymlinksInPath(), to: backup)
        }
        try edit(replacing: true, adding: definitions, quiet: true)
    }

    public func remove() throws { try edit(replacing: true, adding: [], quiet: false) }

    /// Should the user's own notifier hooks stay silent while Knock runs? Claude only: Codex stops running a hook
    /// whose text changed until the user trusts it again.
    public func setNotifiersQuiet(_ quiet: Bool) throws { try edit(replacing: false, adding: [], quiet: quiet) }

    /// Claude Code's own terminal notifications. Returns what the setting was; nil removes it.
    @discardableResult
    public func setChannel(_ channel: String?) throws -> String? {
        guard let old = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let result = JSContext()?.evaluateScript(Self.channelEditor)?.call(withArguments: [old, channel ?? NSNull()])
        guard let result, result.isArray, let text = result.atIndex(0).toString() else { throw Failure.unreadable(file.path) }
        try UserFile.write(text, to: file)
        return result.atIndex(1).isString ? result.atIndex(1).toString() : nil
    }

    private static let channelEditor = #"""
    (function (old, channel) {
      let root;
      try { root = JSON.parse(old); } catch (e) { return null; }
      if (root === null || typeof root !== "object" || Array.isArray(root)) return null;
      const before = root.preferredNotifChannel;
      if (channel === null) delete root.preferredNotifChannel; else root.preferredNotifChannel = channel;
      return [JSON.stringify(root, null, 2) + "\n", before];
    })
    """#

    private func edit(replacing: Bool, adding: [(event: String, matcher: String?, isAfter: Bool)], quiet: Bool) throws {
        let exists = FileManager.default.fileExists(atPath: file.path)
        if !exists && adding.isEmpty { return }
        let old = exists ? try String(contentsOf: file, encoding: .utf8) : "{}"

        let additions: [[String: Any]] = adding.map { definition in
            let command = "\"$HOME/Library/Application Support\(Self.marker)\" \(agent.rawValue)" + (definition.isAfter ? " after" : "")
            var group: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": definition.event == "Interrupt" || definition.event == "SessionEnd" ? 3 : 5]]]
            group["matcher"] = definition.matcher
            return ["event": definition.event, "group": group]
        }
        let added = String(decoding: try JSONSerialization.data(withJSONObject: additions, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)

        let result = JSContext()?.evaluateScript(Self.editor)?
            .call(withArguments: [old, added, replacing ? Self.marker : NSNull(), quiet && agent == .claude ? Self.guardPrefix : "", Self.guardStart])
        guard let result, result.isString, let text = result.toString() else { throw Failure.unreadable(file.path) }
        if text + "\n" != old { try UserFile.write(text + "\n", to: file) }
    }

    /// Put in front of the user's own notifier hooks. While Knock runs they find the silent stand-ins from
    /// `HookScript.quiet` first. The hook itself always runs.
    static let guardPrefix = guardStart + #"PATH="$HOME/Library/Application Support/Knock/quiet:$PATH"; "#
    /// Any version of the prefix starts like this and ends at the first "; ".
    private static let guardStart = #"kill -0 "$(cat "$HOME/Library/Application Support/Knock/pid" 2>/dev/null)" 2>/dev/null && "#

    private static let editor = #"""
    (function (old, added, marker, prefix, start) {
      const isMap = v => v !== null && typeof v === "object" && !Array.isArray(v);
      let root;
      try { root = JSON.parse(old.trim() || "{}"); } catch (e) { return null; }
      if (!isMap(root) || (root.hooks !== undefined && !isMap(root.hooks))) return null;
      const hooks = root.hooks || (root.hooks = {});
      // Only events that report. Hooks on the others can allow or block something, so they are never changed.
      const reports = ["Notification", "Stop", "StopFailure", "SubagentStop", "SessionEnd"];
      for (const event of Object.keys(hooks)) {
        if (!Array.isArray(hooks[event])) continue;
        let touched = false;
        for (const h of hooks[event].flatMap(g => isMap(g) && Array.isArray(g.hooks) ? g.hooks : [])) {
          if (!h || typeof h.command !== "string") continue;
          const own = h.command.startsWith(start) ? h.command.slice(h.command.indexOf("; ") + 2) : h.command;
          h.command = reports.includes(event) && /terminal-notifier|display notification/.test(own) ? prefix + own : own;
        }
        hooks[event] = hooks[event].filter(group => {
          if (!isMap(group) || !Array.isArray(group.hooks)) return true;
          const kept = group.hooks.filter(h => !(h && typeof h.command === "string" && marker !== null && h.command.includes(marker)));
          if (kept.length === group.hooks.length) return true;
          touched = true;
          group.hooks = kept;
          return kept.length > 0;
        });
        if (touched && hooks[event].length === 0) delete hooks[event];
      }
      for (const { event, group } of JSON.parse(added)) {
        if (hooks[event] !== undefined && !Array.isArray(hooks[event])) return null;
        (hooks[event] = hooks[event] || []).push(group);
      }
      return JSON.stringify(root, null, 2);
    })
    """#
}
