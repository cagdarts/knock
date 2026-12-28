import AppKit
import KnockCore

/// Brings a session's window, tab or thread to the front.
enum Opener {
    static func open(_ place: Place) {
        switch place {
        case .link(let url, _):
            NSWorkspace.shared.open(url)
        case .iterm(let session):
            run("""
            tell application id "com.googlecode.iterm2"
              repeat with w in windows
                repeat with t in tabs of w
                  repeat with s in sessions of t
                    if id of s is "\(session)" then
                      select w
                      select t
                      select s
                    end if
                  end repeat
                end repeat
              end repeat
              activate
            end tell
            """, fallback: "com.googlecode.iterm2")
        case .terminal(let tty):
            run("""
            tell application id "com.apple.Terminal"
              repeat with w in windows
                repeat with t in tabs of w
                  if tty of t is "\(tty)" then
                    set selected of t to true
                    set index of w to 1
                  end if
                end repeat
              end repeat
              activate
            end tell
            """, fallback: "com.apple.Terminal")
        case .app(let bundleID):
            activate(bundleID)
        case .unknown:
            NSSound.beep()
        }
    }

    /// Without the Automation permission the app still comes forward, just not at the right tab.
    private static func run(_ source: String, fallback bundleID: String) {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error != nil { activate(bundleID) }
    }

    private static func activate(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return NSSound.beep() }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
