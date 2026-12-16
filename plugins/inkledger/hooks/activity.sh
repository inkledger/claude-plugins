#!/bin/sh
# A Claude Code session's events, for the inkledger app. Never an error. A user's message (prompt)
# prints its time, for every session: "inkledger: message at <ISO time>" goes into Claude's context,
# so start_tracking can propose when the work on a topic began. A message and a tool call that
# succeeded (post) may also print a nudge (nudges.sh). The rest only for a session that
# tracks an issue (the app made its activity file when it started tracking), without output; anything
# else exits at once. $1 names the event:
# - prompt, pre, post, fail: the session is active, its activity file is touched (the app keeps its
#   timer running while it is younger than 15 minutes); no name (an older hooks.json) does the same;
# - every named event is also appended to "<session>.ev" as "<epoch seconds> <event>": whose turn it
#   is, for the split of the time between the user and Claude (docs/work/agent-activity.md in the
#   app's repository). stop, interrupt, permission, idle, elicitation, denied and end append only:
#   they never count as activity.
event="${1:-}"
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
case "$session" in *[!A-Za-z0-9_-]*| "") exit 0 ;; esac
[ ${#session} -ge 8 ] && [ ${#session} -le 64 ] || exit 0
# The offset with its colon (+01:00), which macOS's date can't print.
if [ "$event" = prompt ]; then
  now="$(date +%Y-%m-%dT%H:%M:%S%z | sed 's/\([0-9][0-9]\)$/:\1/')"
  echo "inkledger: message at $now"
fi
# The workflow's nudges (nudges.sh): an issue key in a message, a commit or push, the issue a
# tracking call names. Only with the app's activity folder (an app with time tracking) and the
# plugin's data folder, unless INKLEDGER_NUDGES=0.
adir="$(activity_dir)"
case "$event" in
  prompt | post)
    [ -d "$adir" ] || exit 0
    skip=""
    # A tool call matters only when it is a shell command or an inkledger tracking/create call.
    [ "$event" = post ] && case "$input" in
      *'"tool_name":"Bash"'* | *'"tool_name": "Bash"'* | *'inkledger__start_tracking"'* | *'inkledger__create_issue"'*) ;;
      *) skip=1 ;;
    esac
    case "$0" in */*) here="${0%/*}" ;; *) here=. ;; esac
    if [ -z "${skip:-}" ] && [ "${INKLEDGER_NUDGES:-1}" != 0 ] && [ -r "$here/nudges.sh" ] && . "$here/nudges.sh" && st="$(state_dir)"; then
      if [ "$event" = prompt ]; then nudge_prompt; else nudge_post; fi
    fi
    ;;
esac
file="$adir/$session"
[ -e "$file" ] || exit 0
case "$event" in
  "" | prompt | pre | post | fail) touch "$file" 2>/dev/null ;;
esac
case "$event" in
  prompt | pre | post | fail | denied | stop | interrupt | permission | idle | elicitation | end)
    printf '%s %s\n' "$(date +%s)" "$event" >>"$file.ev" 2>/dev/null ;;
esac
exit 0
