# Knock: agent guide

macOS menu bar app that lists the Claude Code and Codex sessions waiting for the user. AppKit plus SwiftUI rows, no dependencies, no Dock icon.

## Build, run, install

```bash
swift test                 # all tests, a few seconds
./scripts/make-app.sh      # → build/Knock.app (ad-hoc, this Mac's arch)
./scripts/bundle.sh        # build, install ~/Applications/Knock.app, start it
./scripts/release.sh       # universal, Developer ID signed, notarized → build/Knock.zip
./scripts/screenshots.sh   # retake docs/list.png with made-up sessions
swift scripts/make-icon.swift   # redraw Resources/AppIcon.icns and docs/icon.png
```

- One copy runs at a time (bundle ID check in `main.swift`). `open` on a running app does not start the new build: quit the old one first, or use `bundle.sh`.
- To try the app without touching real settings, run the debug binary with `HOME` and `CFFIXED_USER_HOME` set to a throwaway folder.
- `--demo`, `--show` and `--backdrop <image>` are for screenshots (`Demo.swift`). `scripts/capture.m` makes the app photograph its own windows, because `screencapture` needs a permission this Mac's terminal doesn't have.
- In the Claude Code sandbox these fail: SwiftPM, `iconutil`, `open`, `git init`, `gh`, `release.sh`.

## Releasing

Repo `cagdarts/knock`, MIT. The README links to `releases/latest/download/Knock.zip`, so the asset must be named exactly **`Knock.zip`**. Publishing is public: confirm with the user first.

1. Bump `VERSION` and `BUILD_NUMBER` in `scripts/make-app.sh`, commit.
2. `./scripts/release.sh` must print `Architectures: x86_64 arm64` and `source=Notarized Developer ID`. It uses the notary profile `prog-player-notary`. Never ask for, type or store its password.
3. `gh release create vX.Y.Z build/Knock.zip -R cagdarts/knock --target "$(git rev-parse HEAD)" --title "Knock X.Y.Z" --notes-file <notes.md>`
4. Install it: quit Knock, `rm -rf ~/Applications/Knock.app && ditto -x -k build/Knock.zip ~/Applications/`, open it. Unzipping over the old copy fails: macOS protects installed apps.
5. cagdasagirtas.com lists the size and the minimum macOS (`app/Components/projects.js` in its repo). Update them when they change.

## Code

| File | Role |
|---|---|
| `KnockCore/HookScript.swift` | The shell script both agents run. Written to disk at every launch |
| `KnockCore/HookSettings.swift` | Adds and removes the hooks, and quiets the user's own notifier hooks |
| `KnockCore/CodexConfig.swift` | Mutes the Codex CLI with one marked line in `config.toml` |
| `KnockCore/HookEvent.swift`, `Phrase.swift` | Parses an event, and words it for a row |
| `KnockCore/LiveSession.swift` | Reads the agents' own records: names, states, sessions open before Knock |
| `KnockCore/SessionStore.swift` | Events and records in, rows out. Pure |
| `KnockCore/Place.swift`, `Knock/Opener.swift` | Where a session lives, and how to open it |
| `Knock/Inbox.swift` | Watches the events folder |
| `Knock/Records.swift` | Watches Claude's session records while something works |
| `Knock/Quiet.swift` | Mutes the original notifications while Knock runs |
| `Knock/Panel.swift`, `AppDelegate.swift` | The list, the icon and the settings menu |

## Behaviour that must not regress

- **The hook script prints nothing and always exits 0.** Output could change what the agent does.
- **The user's own hooks always run.** Only the notification inside them is silenced, through the stand-ins in `quiet/`. Hooks on events that can allow or block something (`PreToolUse`, `PermissionRequest`, `UserPromptSubmit`…) are never edited.
- **Codex hook definitions stay as they are.** Any change makes every user trust the hooks again. For the same reason, never edit the user's own Codex hooks: a changed hook silently stops running.
- **Settings files:** key order, permissions and symlinks are kept, and disconnecting puts back what was there. A file that isn't valid JSON is left alone.
- **Claude app link:** use `claude://code/continue?session=local_…`. `needs-input` only finds sessions with an open permission prompt and otherwise opens the New session page. `claude://resume` imports the session a second time.
- **The list never takes the keyboard** when it opens by itself. That is why it's a panel: a menu would swallow typing.
- **A hidden icon still gets its list in the top right corner.** Menu bar managers hide an icon by pushing it far off to the left, and the list must not follow it there.
- **Idle cost is about zero:** no polling, no timers while the list is closed. The session records are watched only while a session works (`Records.swift`), or an interrupted turn would leave the icon yellow.
- **The working mark turns in steps, not smoothly.** Every frame it moves, macOS redraws the glass, and that cost shows up in WindowServer, not in Knock.
- **Background work keeps a session in the list.** When a turn ends with `background_tasks`, the agent's own record says idle. That is not an interruption: the row stays yellow until the work comes back, unless the turn ended with a question. Claude's listener on a published artifact ("live updates for artifact …") is in that list too, but it isn't work and doesn't count.
- **Glass:** the window is larger than the glass and `hasShadow` is off. A tight window shows a square edge around the corners. The top margin stops at the menu bar, so other icons stay clickable.
- **The desktop apps' own notification files are not touched.** Both apps read them only at launch, and Claude writes its copy back.

## Product decisions (from the user)

- UI, README and site copy are English. The user chats in Turkish.
- Very simple: one list, one settings menu, no windows, no empty state.
- The list doesn't open by itself unless **Open List Automatically** is on in the menu (off by default). When it's on, working sessions are listed too, but don't open it.
- The original notifications are muted by default while Knock runs, with a switch in the menu.
- Orange: blocked on the user. Green: done. Yellow, turning: working. The menu bar icon has the spinner inside the bubble while something works. The bubble is then yellow, or orange when a session is blocked.

## Conventions

- Commit only when the user asks. Branch: `main`.
- Keep `README.md`, `PRIVACY.md` and this file in step with behaviour.
