<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Knock icon">
</p>

<h1 align="center">Knock</h1>

<p align="center">
  See which Claude Code and Codex sessions are waiting for you. One click takes you there.
</p>

<p align="center">
  <a href="https://github.com/cagdarts/knock/releases/latest/download/Knock.zip"><b>⬇ Download Knock for macOS</b></a><br>
  Free · Open source (MIT) · Notarized by Apple · macOS 14.4 or later · Apple silicon and Intel
</p>

<p align="center">
  <img src="docs/list.png" width="480" alt="Knock's list: two sessions waiting for an answer, one that is done and one still working">
</p>

## Why Knock

- **Nothing waits unseen.** Run several sessions at once and Knock tells you which one needs a permission, asks a question or has finished.
- **One click to the right place.** Click a row and that session opens, in the Claude app, the ChatGPT app, iTerm or Terminal.
- **It knocks, it doesn't barge in.** The icon shows that a session needs you, and nothing opens on its own. If you want more, let the list open by itself: it never takes your keyboard and leaves after 8 seconds.
- **One voice instead of many.** While Knock runs, the terminal notifications of Claude Code and Codex are muted. They come back when you quit.
- **Private.** No network connections, no accounts, no analytics.

## Download and install

1. [Download `Knock.zip`](https://github.com/cagdarts/knock/releases/latest/download/Knock.zip) from the latest release.
2. Unzip it and move **Knock.app** to your **Applications** folder.
3. Open it. It's signed and notarized, so macOS opens it without security warnings.
4. In the menu that opens, choose **Connect Claude** and **Connect Codex**.
5. Codex runs new hooks only after you trust them: open `codex` in a terminal, type `/hooks` and trust the ones from Knock.

All versions are on the [Releases page](https://github.com/cagdarts/knock/releases).

## Features

- **Orange dot:** the session is blocked on you: a permission, a question, a plan to review or an error. **Green dot:** it's done. **Yellow spinner:** it's working, or something it started is still running in the background.
- **Point at a finished session** and click the × to take it off the list.
- **The icon** counts the sessions that are waiting for you or done. It turns yellow, with a spinner inside, while something is working, and orange when a session is blocked. It dims when there are none.
- **Click** the icon to open the list. **Right click** it for the settings.
- **Mute in Terminal** turns the muting of the original terminal notifications on and off.
- **Mute Claude App…** and **Mute ChatGPT App…** open the page in System Settings where you turn those off. The apps read their own switches only when they start, so Knock can't do it for you.
- **Open List Automatically** shows the list for 8 seconds when a session needs you or is done. It's off until you turn it on.
- **Open at Login.**

## How it works

Claude Code and Codex can run a command when something happens, called a hook. Knock adds hooks that run a small script. The script leaves the event as a file in `~/Library/Application Support/Knock/events/`, and Knock reads it, deletes it and updates the list. There is no polling. When Knock isn't running, the script writes nothing.

Session names, and the Claude app sessions that were already open when Knock started, come from files the agents keep on your Mac. Knock only reads those.

| Session in | How it opens |
|---|---|
| Claude app | `claude://code/continue?session=…` |
| Codex in the ChatGPT app | `codex://threads/…` |
| iTerm, Terminal | AppleScript selects the tab. macOS asks for permission once. |
| Another terminal or editor | The app comes to the front |

### What it changes in your settings

- `~/.claude/settings.json` and `~/.codex/hooks.json` get Knock's hooks. The file from before is kept next to it, with the ending `.knock-backup`.
- Your own Claude Code hooks on `Notification`, `Stop` and similar events that call `terminal-notifier` or `display notification` get a prefix that makes those two silent while Knock runs. The rest of the hook runs as before. Hooks that can allow or block something are never changed. Your own Codex hooks are left alone too, because Codex stops running a changed hook until you trust it again.
- `preferredNotifChannel` in Claude Code and `tui.notifications` in Codex are off while Knock runs.

Unticking **Claude Connected** or **Codex Connected** takes all of it out again. Do that before you delete the app.

### Known limits

- Knock opens the session, not the message. Neither app has a link to a place in the conversation.
- If you approve a command without clicking the row, the row leaves when that command finishes. No hook says "approved".
- Codex sessions, and Claude sessions in a terminal, appear with their next event, not when Knock starts.
- If Knock is force quit, the terminal notifications stay off until it runs and quits once more.
- The Claude app's link and the session files are undocumented, so an update to Claude or Codex could break them. Codex support has had less real use so far. [Open an issue](https://github.com/cagdarts/knock/issues) if something stops working.

## Privacy

Knock collects nothing, sends nothing and tracks nothing. Read the full [privacy policy](PRIVACY.md).

## Build from source

Requires macOS 14.4 and Swift 5.9 with the macOS 26 SDK (Xcode 26).

```bash
git clone https://github.com/cagdarts/knock.git
cd knock
./scripts/bundle.sh   # builds, installs ~/Applications/Knock.app and starts it (ad-hoc signed)
swift test
```

### Project structure

- `Sources/KnockCore/`: hooks, settings files and the session list, without UI
- `Sources/Knock/`: the menu bar app (AppKit, with SwiftUI rows in a non-activating panel)
- `Tests/KnockCoreTests/`: runs the real hook script in a throwaway home folder
- `scripts/`: `make-app.sh` builds the app, `bundle.sh` installs it, `release.sh` signs and notarizes it, `screenshots.sh` retakes the image above

## License

[MIT](LICENSE) © 2026 Çağdaş Ağırtaş

Knock is an independent project. It is not affiliated with Anthropic or OpenAI.
