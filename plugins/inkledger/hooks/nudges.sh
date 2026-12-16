#!/bin/sh
# Nudges: one line each, added to Claude's context, that remind it of the issue workflow (skill
# inkledger:inkledger-issues). They ask, never act: every write still waits for the user's card in
# the inkledger app. Sourced by activity.sh (prompt, post) and session-start.sh; needs $input,
# $session and $now. Off with INKLEDGER_NUDGES=0. State: the plugin's data folder
# (CLAUDE_PLUGIN_DATA): <session>.keys (the issue keys seen, one per line), <session>.current (the
# key the session works on), <session>.<key>.closing (the closing was asked), <session>.seen
# (touched at every message: a session's files go only once it was quiet for 2 days). No data
# folder, no nudges.

# The language of tracker comments and notes, unless the user or the project's memory says another.
lang="$(printf '%s' "${INKLEDGER_COMMENT_LANG:-Italian}" | tr -d '"\\')"

# The state folder, or failure (no CLAUDE_PLUGIN_DATA, or it can't be written).
state_dir() {
  d="${CLAUDE_PLUGIN_DATA:-}"
  [ -n "$d" ] || return 1
  case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) command -v cygpath >/dev/null 2>&1 && d="$(cygpath -u "$d")" ;;
  esac
  [ -d "$d" ] || mkdir -p "$d" 2>/dev/null || return 1
  [ -w "$d" ] || return 1
  printf '%s' "$d"
}

# Issue keys in the text on stdin, one per line, first seen first: APP-12 (also in links, pasted
# headers and branch names like APP-12-fix), owner/repo#12 and GitHub issue or pull request links.
# Words shaped like keys that aren't (UTF-8, SHA-256, CVE-2024-1234…) are left out.
keys_in() {
  sed -E 's,github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/(issues|pull)/([0-9]+), \1/\2#\4 ,g' |
    tr -cs 'A-Za-z0-9_./#-' '\n' |
    awk '
      BEGIN {
        n = split("UTF UTF8 UTF16 SHA SHA1 SHA2 SHA3 CVE CWE GHSA ISO RFC AES RSA DES TLS SSL HTTP HTTPS PEP ECMA ES GPT MD UTC GMT CET CEST COVID IEEE ANSI ASCII PKCS HMAC CRC BASE CP WIN IPV X509 P256 HTML CSS", s, " ")
        for (i = 1; i <= n; i++) stop[s[i]] = 1
      }
      function emit(k) { if (!(k in seen)) { seen[k] = 1; print k } }
      {
        if (match($0, /^[A-Za-z0-9_][A-Za-z0-9_.-]*\/[A-Za-z0-9_.-]+#[0-9]+/)) { emit(substr($0, 1, RLENGTH)); next }
        m = split($0, part, /[.\/#]/)
        for (i = 1; i <= m; i++) {
          p = part[i]
          if (!match(p, /^[A-Z][A-Z0-9]*-[0-9]+/)) continue
          k = substr(p, 1, RLENGTH); rest = substr(p, RLENGTH + 1)
          if (rest != "" && rest !~ /^[-_]/) continue
          d = index(k, "-"); pre = substr(k, 1, d - 1); num = substr(k, d + 1)
          if (length(pre) < 2 || length(pre) > 10 || length(num) > 7 || (pre in stop)) continue
          emit(k)
        }
      }'
}

# A key as a file name (owner/repo#12 → owner_repo_12).
safe_key() { printf '%s' "$1" | tr -c 'A-Za-z0-9_.-' '_'; }

# The JSON string after the first "<name>": in $input, with escapes turned into spaces (for its
# words, not its exact text).
json_words() {
  printf '%s' "$input" | tr -d '\n' |
    awk -v re="\"$1\"[ \t]*:[ \t]*\"" 'match($0, re) { print substr($0, RSTART + RLENGTH) }' |
    sed -e 's/\\u[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]/ /g' -e 's/\\./ /g' -e 's/".*//'
}

# The JSON string after the first "command": as the shell got it, near enough: \" is a quote, and
# a newline (\n) separates commands like ";".
json_command() {
  printf '%s' "$input" | tr -d '\n' |
    awk 'match($0, /"command"[ \t]*:[ \t]*"/) { print substr($0, RSTART + RLENGTH) }' |
    sed -e 's/\\\\/ /g' -e 's/\\"/@@Q@@/g' -e 's/".*//' -e 's/@@Q@@/"/g' -e 's/\\[nr]/;/g' -e 's/\\t/ /g'
}

# Which git writes a shell command runs: "commit" and/or "push", one per line. Only git at the start
# of a command (alone, after cd … &&, ;, |, a newline or VAR=value), with its global options
# (-C <path>, -c <k=v>, --no-pager, --git-dir=…).
git_writes() {
  json_command | sed -e 's/&&/;/g' -e 's/||/;/g' | tr ';|()' '\n\n\n\n' |
    sed -E -e 's/^[[:space:]]+//' -e 's/^([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)+//' |
    sed -n -E 's/^git(([[:space:]]+(-C|-c)[[:space:]]+("[^"]*"|'"'"'[^'"'"']*'"'"'|[^[:space:]]+))|([[:space:]]+--[a-z-]+(=[^[:space:]]+)?))*[[:space:]]+(commit|push)([[:space:]].*)?$/\7/p'
}

# Did the git write ($1: commit or push) succeed? Claude Code names the git operations a command
# made (gitOperation); without that (an older Claude Code), the output must show it: "[branch sha]"
# for a commit, "old..new  main -> main" for a push, and nothing saying it failed.
git_ok() {
  resp="${input#*\"tool_response\"}"
  case "$resp" in
    *'"gitOperation"'*)
      gop="${resp#*\"gitOperation\"}"
      case "$gop" in *"\"$1\":"*) return 0 ;; *) return 1 ;; esac ;;
  esac
  case "$resp" in
    *'"interrupted":true'* | *'nothing to commit'* | *'nothing added to commit'* | *'no changes added to commit'* | \
      *'fatal: '* | *'error: failed to push'* | *'! [rejected]'* | *'Everything up-to-date'* | *'Exit code '*) return 1 ;;
  esac
  if [ "$1" = commit ]; then
    printf '%s' "$resp" | grep -Eq '\[[^]" ]+( \([a-z -]+\))? [0-9a-f]{7,40}\]'
  else
    case "$resp" in *' -> '*) return 0 ;; esac
    return 1
  fi
}

# A key this session works on: in .keys (once) and .current ($2 = force: it becomes the current one).
remember() {
  grep -qxF "$1" "$st/$session.keys" 2>/dev/null || printf '%s\n' "$1" >>"$st/$session.keys"
  if [ "$2" = force ] || [ ! -s "$st/$session.current" ]; then printf '%s\n' "$1" >"$st/$session.current"; fi
}

# PostToolUse context, as JSON (the text has no quotes or backslashes).
post_context() {
  printf '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"%s"}}\n' "$1"
}

# A user's message: each new key it names (at most 3) gets one line.
nudge_prompt() {
  touch "$st/$session.seen" 2>/dev/null
  n=0
  for k in $(json_words prompt | keys_in); do
    grep -qxF "$k" "$st/$session.keys" 2>/dev/null && continue
    n=$((n + 1)); [ "$n" -gt 3 ] && break
    remember "$k"
    echo "inkledger: if this session will work on $k: get_issue and get_work_issue, start_tracking(issue_key=$k, from=$now) (never Switch another timer on your own: Parallel or ask), and when planning starts preview_advance started, then advance_issue (skill inkledger:inkledger-issues)."
  done
}

# A tool call that succeeded: a git commit or push asks the closing once per key; the inkledger
# start_tracking and create_issue name the key the session works on.
nudge_post() {
  tool="${input#*\"tool_name\"}"; tool="${tool#*\"}"; tool="${tool%%\"*}"
  case "$tool" in
    Bash)
      case "$input" in *git*) ;; *) return 0 ;; esac
      ops="$(git_writes)"
      [ -n "$ops" ] || return 0
      op=""
      for o in commit push; do
        case "$ops" in *"$o"*) git_ok "$o" && { op="$o"; break; } ;; esac
      done
      [ -n "$op" ] || return 0
      # The commit's issue: a key of this session named in the command, else the current one, else
      # the first key the command names (a word like JDK-17 never beats the session's own key).
      key=""
      cmdkeys="$(json_command | keys_in)"
      for k in $cmdkeys; do
        grep -qxF "$k" "$st/$session.keys" 2>/dev/null && { key="$k"; break; }
      done
      [ -n "$key" ] || key="$(sed -n 1p "$st/$session.current" 2>/dev/null)"
      [ -n "$key" ] || key="$(printf '%s\n' "$cmdkeys" | sed -n 1p)"
      [ -n "$key" ] || return 0
      marker="$st/$session.$(safe_key "$key").closing"
      [ -e "$marker" ] && return 0
      : >"$marker" 2>/dev/null || return 0
      remember "$key"
      if [ "$op" = commit ]; then
        post_context "inkledger: commit for $key. Close it once: the resolution with the commits (issue-plans saves it when installed, else save_resolution), one advance_issue fixCommitted with the comment (what changed, where, which version; in $lang unless the user or the project memory says otherwise), then report the time spent and stop_tracking. Each write waits for its card in the inkledger app: say so once, never re-send."
      else
        post_context "inkledger: push for $key, with no closing asked in this session yet. Close it once: the resolution with the commits (issue-plans saves it when installed, else save_resolution), one advance_issue fixPushed with the comment (in $lang unless the user or the project memory says otherwise), then report the time spent and stop_tracking. Skip what was already done for these commits."
      fi
      ;;
    mcp__*inkledger*__start_tracking)
      # Only a timer that runs, follows or waits for its card (not rejected, failed, expired…).
      case "$input" in
        *'\"status\": \"rejected\"'* | *'\"status\": \"failed\"'* | *'\"status\": \"expired\"'* | *'\"status\": \"revoked\"'*) return 0 ;;
        *'\"status\": \"started\"'* | *'\"status\": \"running\"'* | *'\"status\": \"following\"'* | *'\"status\": \"pending\"'* | *'\"status\": \"done\"'*) ;;
        *) return 0 ;;
      esac
      k="$(printf '%s' "$input" | tr -d '\n' | sed -n 's/.*"issue_key"[[:space:]]*:[[:space:]]*"\([^"\\]*\)".*/\1/p')"
      case "$k" in "" | *[!A-Za-z0-9_./#-]*) return 0 ;; esac
      remember "$k" force
      ;;
    mcp__*inkledger*__create_issue)
      case "$input" in *'\"status\": \"done\"'* | *'\"status\":\"done\"'*) ;; *) return 0 ;; esac
      resp="${input#*\"tool_response\"}"
      case "$resp" in *'\"key\"'*) ;; *) return 0 ;; esac
      k="$(printf '%s' "$resp" | tr -d '\n' | sed -e 's/\\"key\\":[[:space:]]*\\"/@@K@@/' -e 's/^.*@@K@@//' -e 's/\\".*//')"
      case "$k" in "" | *[!A-Za-z0-9_./#-]*) return 0 ;; esac
      remember "$k" force
      ;;
  esac
  return 0
}
