#!/bin/sh
# At a session's start: Claude is told its session id (the inkledger MCP server has no other way to
# know it) and, on a resume, /clear, compaction or fork, which issue timers this session (or another
# of this project gone quiet) left running, so it can take them back with start_tracking.
input="$(cat 2>/dev/null)" || exit 0
# The activity directory, the same as the inkledger app's (inkledger timer activity-dir).
activity_dir() {
  case "$(uname -s)" in
    Darwin) printf '%s' "$HOME/Library/Caches/inkledger/sessions" ;;
    MINGW* | MSYS* | CYGWIN*)
      base="${LOCALAPPDATA:-$HOME/AppData/Local}"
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
[ -d "$dir" ] && find "$dir" -type f -mtime +1 -delete 2>/dev/null
project="$(basename "${CLAUDE_PROJECT_DIR:-$(pwd)}")"
echo "inkledger: this Claude Code session's id is $session. Pass it as \"session\" to the inkledger start_tracking, stop_tracking and tracking_status tools."
case "$source" in
  resume | clear | compact | fork)
    app="${IKL_APP_BIN:-/Applications/inkledger.app/Contents/MacOS/inkledger}"
    # An app without time tracking (older build) or none at all: nothing more to say.
    [ -x "$app" ] && "$app" timer activity-dir >/dev/null 2>&1 || exit 0
    status="$("$app" timer status --session "$session" --project "$project" 2>/dev/null)"
    if [ -n "$status" ]; then
      echo "inkledger timers left by this session or by a quiet session of this project (take one back with start_tracking only if you are still working on that issue; never resume a paused one):"
      printf '%s\n' "$status"
    fi
    ;;
esac
exit 0
