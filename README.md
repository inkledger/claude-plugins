# inkledger plugins for Claude Code

The `inkledger` plugin connects Claude Code to your inkledger issues through the inkledger desktop app:

- search issues with inkledger's query language and download them as Markdown;
- write your plans and resolutions on an issue (issue work), when you allow it;
- comment and change status on the tracker, each write approved by you in the inkledger app;
- run your inkledger timer on the issue a session works on, asking you before pausing another one.

## Requirements

- The inkledger desktop app, macOS or Windows, with **Settings › Agent access** (0.3.0 or later for
  tracker writes and time tracking).
  - macOS: in `/Applications`. Elsewhere, set `IKL_APP_BIN` to the path of
    `inkledger.app/Contents/MacOS/inkledger`.
  - Windows: the installer sets the user environment variable `IKL_APP_BIN` to the installed app
    (by default `%LOCALAPPDATA%\inkledger\inkledger.exe`); restart Claude Code after installing.
    Set it by hand only for a portable or custom setup.
- An inkledger server of the same release, reached over HTTPS or on this computer. A server on the
  office network needs its local CA installed in the system first.

## Install

In Claude Code:

```
/plugin marketplace add inkledger/claude-plugins
/plugin install inkledger@inkledger
```

Then link a server: in the inkledger app, open **Settings › Agent access** and choose **Link to
coding agents**. The app asks what agents may do (read; write plans and resolutions; comment and
change status; run your timer). Each linked server is one account for the plugin.

## How it works

- Linking makes a key on the server with the scopes you chose; the app keeps it in the system's
  credential store (macOS Keychain, Windows Credential Manager). Claude Code never sees it.
- The plugin starts the app as `inkledger mcp` (no window): an MCP server whose tools call the
  server with that key. Its skill, `inkledger-issues`, tells Claude how to use them.
- Hooks: at a session's start Claude is told its session id (for time tracking); prompts and tool
  calls keep a tracked session's timer alive. They do nothing else for a session that tracks no issue.
- Workflow reminders (1.6.0): with the app's time tracking set up, the session start reminds Claude
  of the issue workflow (start the timer from the message naming the issue, move it when planning
  starts, close once after the commit: resolution, the "fixed" move with a comment, the time). A
  message naming an issue key (APP-12, owner/repo#12, a tracker link) and a successful `git commit`
  or `git push` add one line each to Claude's context, once per key. They only remind: every write
  still waits for your approval in the app. Your own words and the project's memory come first.
  - `INKLEDGER_NUDGES=0` turns the reminders off.
  - `INKLEDGER_COMMENT_LANG` names the language of comments and notes (default: Italian).
  - They keep a few small files per session in the plugin's data folder, removed after two quiet days.
- Tests: `sh tests/hooks.sh`.
- Unlink in the app, or revoke the key in Settings › Agent access from any browser, and the access
  stops at once. Attachment links already handed out stay valid until they expire (one hour).

## License

MIT
