import Foundation

/// The script both agents run. It leaves one small file for the app and always stays silent:
/// anything on stdout could change what the agent does.
public enum HookScript {
    public static let text = #"""
    #!/bin/sh
    # Knock. Usage: hook.sh <claude|codex> [after]
    # Leaves the hook's JSON in events/ for the menu bar app. Prints nothing, always exits 0.
    d="$HOME/Library/Application Support/Knock"
    skip() { cat >/dev/null 2>&1; exit 0; }

    # App not running: leave nothing behind.
    pid=
    read -r pid 2>/dev/null <"$d/pid"
    case "$pid" in ''|*[!0-9]*) skip ;; esac
    kill -0 "$pid" 2>/dev/null || skip

    # Runs after every tool call, so it only matters while some session is blocked.
    [ "$2" = after ] && [ ! -e "$d/blocked" ] && skip

    # Scripted `claude -p` and SDK runs are not sessions you can go back to.
    if [ "$1" = claude ]; then
      case "$CLAUDE_CODE_ENTRYPOINT" in sdk-*) skip ;; esac
    fi

    tty=
    if [ "$TERM_PROGRAM" = Apple_Terminal ]; then
      p=$PPID
      for _ in 1 2 3 4; do
        set -- "$1" $(ps -o ppid=,tty= -p "$p" 2>/dev/null)
        [ -n "$3" ] && [ "$3" != "??" ] && { tty=$3; break; }
        [ -n "$2" ] || break
        p=$2
      done
    fi

    umask 077
    f="$d/events/$$"
    {
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$CLAUDE_CODE_ENTRYPOINT" "$CLAUDE_CODE_HOST_SESSION_ID" \
        "$TERM_PROGRAM" "$__CFBundleIdentifier" "$ITERM_SESSION_ID" "$tty"
      cat
    } >"$f.tmp" 2>/dev/null && mv -f "$f.tmp" "$f.event" 2>/dev/null
    exit 0

    """#

    /// Silent stand-ins, by command name, for the ways a hook usually shows a notification.
    /// Anything that does more than notify goes through to the real one.
    public static let quiet = [
        "terminal-notifier": "#!/bin/sh\nexit 0\n",
        "osascript": #"""
        #!/bin/sh
        if [ $# = 2 ] && [ "$1" = -e ]; then
          case "$2" in
            *"
        "*) ;;
            "display notification "*) exit 0 ;;
          esac
        fi
        exec /usr/bin/osascript "$@"

        """#,
    ]

    /// Puts hook.sh and the stand-ins in Knock's support folder.
    public static func write(to folder: URL) throws {
        let quietFolder = folder.appending(path: "quiet")
        try FileManager.default.createDirectory(at: quietFolder, withIntermediateDirectories: true)
        for (file, text) in [(folder.appending(path: "hook.sh"), text)] + quiet.map({ (quietFolder.appending(path: $0), $1) }) {
            try Data(text.utf8).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
    }
}
