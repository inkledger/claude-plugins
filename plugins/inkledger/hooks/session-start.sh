#!/bin/sh
# At a session's start: Claude is told its session id (the inkledger MCP server has no other way to
# know it), when the session started (start_tracking proposes it when no message says better: kept
# in <session>.start beside the activity files, once the app made that folder), and, on a resume,
# /clear, compaction or fork, which issue timers this session (or another of this project gone quiet)
# left running, so it can take them back with start_tracking. Then the issue workflow (nudges.sh).
input="$(cat 2>/dev/null)" || exit 0
# The activity directory, the same as the inkledger app's (inkledger timer activity-dir).
activity_dir() {
  case "$(uname -s)" in
    Darwin) printf '%s' "$HOME/Library/Caches/inkledger/sessions" ;;
    MINGW* | MSYS* | CYGWIN*)
      base="${LOCALAPPDATA:-${USERPROFILE:-$HOME}/AppData/Local}"
      command -v cygpath >/dev/null 2>&1 && base="$(cygpath -u "$base")"
      printf '%s' "$base/inkledger/sessions" ;;
    *) printf '%s' "${XDG_CACHE_HOME:-$HOME/.cache}/inkledger/sessions" ;;
  esac
}

# A field of the hook's JSON input (a string, on one line), or nothing.
field() {
  printf '%s' "$input" | tr -d '\n' | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p"
}

session="$(field session_id)"
source="$(field source)"
case "$session" in *[!A-Za-z0-9_-]*| "") exit 0 ;; esac
dir="$(activity_dir)"
# Activity files of sessions gone for a day.
# (Git Bash: /usr/bin/find, never Windows' own find.exe.)
finder=find; [ -x /usr/bin/find ] && finder=/usr/bin/find
[ -d "$dir" ] && "$finder" "$dir" -type f -mtime +1 -delete 2>/dev/null
# The folder's name, as the app takes it (a Windows path may use backslashes).
p="${CLAUDE_PROJECT_DIR:-$(pwd)}"; p="${p%[/\\]}"; project="${p##*[/\\]}"
echo "inkledger: this Claude Code session's id is $session. Pass it as \"session\" to the inkledger start_tracking, stop_tracking and tracking_status tools."
# A new id starts now (startup, /clear, a fork); a resumed or compacted one started when it was saved.
case "$source" in
  resume | compact) started="$(cat "$dir/$session.start" 2>/dev/null)" ;;
  *)
    started="$(date +%Y-%m-%dT%H:%M:%S%z | sed 's/\([0-9][0-9]\)$/:\1/')"
    [ -d "$dir" ] && printf '%s\n' "$started" >"$dir/$session.start" 2>/dev/null
    ;;
esac
[ -n "$started" ] && echo "inkledger: session started at $started."
# The issue workflow in short, for every session of a computer with the app's activity folder,
# unless INKLEDGER_NUDGES=0; after a resume or a compaction, the issues this session works on
# (nudges.sh keeps them in the plugin's data folder, where sessions quiet for 2 days are cleaned).
case "$0" in */*) here="${0%/*}" ;; *) here=. ;; esac
if [ "${INKLEDGER_NUDGES:-1}" != 0 ] && [ -d "$dir" ] && [ -r "$here/nudges.sh" ] && . "$here/nudges.sh"; then
  echo "inkledger workflow, for a session that works on an issue (skill inkledger:inkledger-issues; the user's message and the project memory win over it):"
  echo "- Start, at the first message naming the issue: get_issue and get_work_issue, start_tracking from that message's time (another timer running: Parallel or ask, never Switch on your own); when planning starts, preview_advance started, then advance_issue."
  echo "- While working: comment on the tracker only when blocked (advance_issue needsInfo with the comment). A plan is saved once (a plan hook may already have saved it)."
  echo "- Close, after the commit the user asked for: the resolution with the commits, one advance_issue fixCommitted with the comment (in $lang), then report the time and stop_tracking. Every write waits for its card in the inkledger app: say so once, never ask in chat, never re-send."
  if st="$(state_dir)"; then
    touch "$st/$session.seen" 2>/dev/null
    "$finder" "$st" -name '*.seen' -type f -mtime +2 2>/dev/null | while IFS= read -r old; do
      sid="${old##*/}"; sid="${sid%.seen}"
      case "$sid" in "" | *[!A-Za-z0-9_-]*) continue ;; esac
      rm -f "$st/$sid".* 2>/dev/null
    done
    case "$source" in
      resume | compact)
        keys="$(tr '\n' ' ' <"$st/$session.keys" 2>/dev/null)"
        current="$(sed -n 1p "$st/$session.current" 2>/dev/null)"
        [ -n "$keys" ] && echo "inkledger: issues this session named: $keys(working on: ${current:-none})."
        ;;
    esac
  fi
fi
case "$source" in
  resume | clear | compact | fork)
    app="${IKL_APP_BIN:-/Applications/inkledger.app/Contents/MacOS/inkledger}"
    # Only an app with time tracking makes the activity folder (its start_tracking does): an older app
    # would open its window for an unknown argument, so without the folder it is never run.
    [ -d "$dir" ] && [ -x "$app" ] || exit 0
    status="$("$app" timer status --session "$session" --project "$project" 2>/dev/null)"
    if [ -n "$status" ]; then
      echo "inkledger timers left by this session or by a quiet session of this project (take one back with start_tracking only if you are still working on that issue; never resume a paused one):"
      printf '%s\n' "$status"
    fi
    ;;
esac
exit 0
