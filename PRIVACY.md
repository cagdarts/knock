# Knock Privacy Policy

*Last updated: 28 December 2026*

Knock is a free, open-source macOS menu bar app that shows which Claude Code and Codex sessions
are waiting for you. In short, **the app doesn't collect, track or share anything.**

## What the app doesn't do

- No accounts, sign-ups or logins.
- No network connections. The app never goes online, not even to check for updates.
- No analytics, telemetry, crash reporting, advertising or tracking of any kind.
- No third-party SDKs. You can check the [source code](https://github.com/cagdarts/knock) yourself.

## What it reads

- **Hook events.** When something happens in a session, Claude Code or Codex hands Knock's script the
  details: the folder, the tool and its input, or the last message. The script saves them in
  `~/Library/Application Support/Knock/events/`, readable only by your user account. Knock reads each file
  right away and deletes it. What you see in the list is kept in memory only.
- **Session records.** Knock reads names and states from `~/.claude/sessions/`,
  `~/Library/Application Support/Claude/claude-code-sessions/` and `~/.codex/session_index.jsonl`. It never changes them.

## What it changes

- When you connect Claude or Codex, Knock adds its hooks to `~/.claude/settings.json` or `~/.codex/hooks.json`
  and keeps the file from before next to it, with the ending `.knock-backup`.
- While it runs, it turns off the terminal notifications in `~/.claude/settings.json` and `~/.codex/config.toml`.
- Your own Claude Code hooks that show a notification get a prefix that silences only that notification while Knock runs.
- Its own settings are in the app's preferences (`com.cagdasagirtas.Knock`).

## Permissions

- **Automation**, only if you use iTerm or Terminal: macOS asks once, so Knock can select the tab of the session you click.
- No Accessibility, no Screen Recording, no Full Disk Access.
- **Open at Login** uses the system's Login Items list, which you can manage in System Settings → General → Login Items.

## Removing everything

Untick **Claude Connected** and **Codex Connected** in Knock's settings, quit, and delete **Knock.app** and
`~/Library/Application Support/Knock/`. To clear the settings too, run `defaults delete com.cagdasagirtas.Knock`.

## Contact

Questions or concerns: open an issue on [GitHub](https://github.com/cagdarts/knock/issues).
