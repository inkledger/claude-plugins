#!/bin/sh
# A Claude Code session is active (a prompt, a tool): its activity file is touched, so the inkledger
# app keeps its timer running. Only for a session that tracks an issue (the app made the file when
# it started tracking); anything else exits at once. No output, never an error.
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
file="$(activity_dir)/$session"
[ -e "$file" ] && touch "$file" 2>/dev/null
exit 0
