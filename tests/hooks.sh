#!/bin/sh
# Tests of the inkledger plugin's hooks: sh tests/hooks.sh (also run under bash, dash and zsh when
# present). Temporary HOME, activity folder and plugin data folder; fixture JSON shaped like Claude
# Code's hook input. Prints one line per failure and a total; exits 1 on any failure.
root="$(cd "$(dirname "$0")/.." && pwd)"
hooks="$root/plugins/inkledger/hooks"
shells="sh"
[ -x /bin/bash ] && shells="$shells /bin/bash"
command -v dash >/dev/null 2>&1 && shells="$shells dash"
pass=0; fail=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL [$SH] $*"; }
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
expect_has() { if has "$2" "$3"; then ok; else bad "$1: expected <$3> in <$2>"; fi; }
expect_not() { if has "$2" "$3"; then bad "$1: unexpected <$3> in <$2>"; else ok; fi; }
expect_empty() { if [ -z "$2" ]; then ok; else bad "$1: expected no output, got <$2>"; fi; }
count() { printf '%s\n' "$1" | grep -c "$2"; }

setup() {
  tmp="$(mktemp -d)"
  export HOME="$tmp/home" XDG_CACHE_HOME="$tmp/home/.cache" LOCALAPPDATA="$tmp/home/AppData/Local"
  export CLAUDE_PLUGIN_DATA="$tmp/data" CLAUDE_PROJECT_DIR="$tmp/proj" IKL_APP_BIN="$tmp/none"
  unset INKLEDGER_NUDGES INKLEDGER_COMMENT_LANG
  case "$(uname -s)" in
    Darwin) adir="$HOME/Library/Caches/inkledger/sessions" ;;
    MINGW* | MSYS* | CYGWIN*) adir="$LOCALAPPDATA/inkledger/sessions" ;;
    *) adir="$XDG_CACHE_HOME/inkledger/sessions" ;;
  esac
  mkdir -p "$adir" "$CLAUDE_PROJECT_DIR"
}
teardown() { rm -rf "$tmp"; }

# The hook's input as Claude Code sends it.
prompt_json() { printf '{"session_id":"%s","transcript_path":"/t/x.jsonl","cwd":"%s","permission_mode":"auto","hook_event_name":"UserPromptSubmit","prompt":"%s"}' "$1" "${3:-/work/proj}" "$2"; }
bash_json() { printf '{"session_id":"%s","cwd":"/work/proj","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"%s"},"tool_response":%s,"tool_use_id":"toolu_1"}' "$1" "$2" "$3"; }
committed='{"stdout":"[main 1a2b3c4] fix\n 1 file changed","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false,"gitOperation":{"commit":{"sha":"1a2b3c4","kind":"committed","branch":"main"}}}'
pushed='{"stdout":"To example.org:acme/app.git\n   1a2b3c4..5d6e7f8  main -> main","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false,"gitOperation":{"push":{"branch":"main"}}}'
committed_old='{"stdout":"[main 1a2b3c4] fix\n 1 file changed\nexit: 0","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false}'
nothing='{"stdout":"On branch main\nnothing to commit, working tree clean\nexit: 1","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false}'
mcp_json() { printf '{"session_id":"%s","cwd":"/work/proj","hook_event_name":"PostToolUse","tool_name":"mcp__plugin_inkledger_inkledger__%s","tool_input":%s,"tool_response":[{"type":"text","text":"%s"}],"tool_use_id":"toolu_2","mcp_server":{"name":"plugin:inkledger:inkledger","source":"plugin"}}' "$1" "$2" "$3" "$4"; }

run() { printf '%s' "$2" | "$SH" "$hooks/activity.sh" "$1"; }
start() { printf '{"session_id":"%s","hook_event_name":"SessionStart","source":"%s"}' "$1" "$2" | "$SH" "$hooks/session-start.sh"; }

suite() {
  S1=sess-aaaa-1111
  setup
  out="$(start $S1 startup)"
  expect_has "start: session id" "$out" "session's id is $S1"
  expect_has "start: preamble" "$out" "inkledger workflow"
  expect_has "start: default language" "$out" "(in Italian)"
  out="$(INKLEDGER_COMMENT_LANG=English start $S1 startup)"
  expect_has "start: language from env" "$out" "(in English)"
  out="$(INKLEDGER_NUDGES=0 start $S1 startup)"
  expect_not "start: NUDGES=0 no preamble" "$out" "inkledger workflow"
  expect_has "start: NUDGES=0 keeps the id" "$out" "session's id is"

  # Prompts.
  out="$(run prompt "$(prompt_json $S1 '# APP-12: Login fails\n\nSteps...')")"
  expect_has "prompt: message time" "$out" "inkledger: message at "
  expect_has "prompt: pasted header" "$out" "work on APP-12:"
  expect_has "prompt: from the message time" "$out" "from=20"
  out="$(run prompt "$(prompt_json $S1 'again APP-12 please')")"
  expect_not "prompt: same key twice" "$out" "APP-12"
  out="$(run prompt "$(prompt_json $S1 'see https://jira.example.com/browse/APP-13?x=1 and https://github.com/acme/app/issues/7.')")"
  expect_has "prompt: tracker link" "$out" "work on APP-13:"
  expect_has "prompt: GitHub link" "$out" "work on acme/app#7:"
  out="$(run prompt "$(prompt_json $S1 'fix acme/web#12 first')")"
  expect_has "prompt: owner/repo#12" "$out" "work on acme/web#12:"
  out="$(run prompt "$(prompt_json $S1 'the title is \"APP-14\" and\nAPP-15\tthen \\\"APP-16\\\".')")"
  expect_has "prompt: escaped quotes" "$out" "work on APP-14:"
  expect_has "prompt: after a newline" "$out" "work on APP-15:"
  expect_has "prompt: after escaped backslash" "$out" "work on APP-16:"
  out="$(run prompt "$(prompt_json $S1 'batch: OPS-1, OPS-2, OPS-3, OPS-4 and OPS-1')")"
  n="$(count "$out" 'if this session will work on')"
  [ "$n" = 3 ] && ok || bad "prompt: several keys, at most 3 (got $n)"
  out="$(run prompt "$(prompt_json $S1 'Use UTF-8, SHA-256, sha-1, CVE-2024-12345, ISO-8601, RFC-3339 and x86-64.')")"
  expect_not "prompt: no false positives" "$out" "will work on"
  out="$(run prompt "$(prompt_json $S1 'nothing here' '/work/APP-99-branch')")"
  expect_not "prompt: key in cwd ignored" "$out" "will work on"
  out="$(run prompt "$(prompt_json $S1 'branch APP-17-fix-login, mixedAPP-18, APP-19x')")"
  expect_has "prompt: branch name" "$out" "work on APP-17:"
  expect_not "prompt: glued word" "$out" "APP-18"
  expect_not "prompt: glued suffix" "$out" "APP-19"

  # Commits and pushes.
  S2=sess-bbbb-2222
  run prompt "$(prompt_json $S2 'work on APP-20')" >/dev/null
  out="$(run post "$(bash_json $S2 'git -C /work/proj commit -m \"APP-20: fix the \\\"login\\\" form\"' "$committed")")"
  expect_has "commit: git -C" "$out" "commit for APP-20."
  expect_has "commit: PostToolUse JSON" "$out" '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"inkledger: commit for APP-20.'
  expect_has "commit: fixCommitted" "$out" "advance_issue fixCommitted"
  out="$(run post "$(bash_json $S2 'git push origin main' "$pushed")")"
  expect_empty "push after commit: one closing" "$out"
  out="$(run post "$(bash_json $S2 'git commit --amend --no-edit' "$committed")")"
  expect_empty "second commit, same key: nothing" "$out"

  S3=sess-cccc-3333
  out="$(run post "$(mcp_json $S3 start_tracking '{"issue_key":"APP-30","session":"sess-cccc-3333","from":"2026-12-16T10:00:00+01:00"}' '{\n  \"account\": \"http://localhost:3000\",\n  \"result\": {\n    \"issueKey\": \"APP-30\",\n    \"status\": \"started\"\n  },\n  \"session\": \"sess-cccc-3333\"\n}')")"
  expect_empty "start_tracking: no output" "$out"
  out="$(run post "$(bash_json $S3 "cd '/work/proj' && git add -A && git commit -m \\\"tidy\\\"" "$committed")")"
  expect_has "commit: cd && git commit, current key" "$out" "commit for APP-30."
  out="$(run post "$(bash_json $S3 'git push' "$pushed")")"
  expect_empty "push after cd commit" "$out"

  S4=sess-dddd-4444
  run prompt "$(prompt_json $S4 'APP-40')" >/dev/null
  out="$(run post "$(bash_json $S4 'git commit -m \"x\"; echo \"exit: $?\"' "$nothing")")"
  expect_empty "failed commit: no nudge" "$out"
  [ -e "$CLAUDE_PLUGIN_DATA/$S4.APP-40.closing" ] && bad "failed commit: no marker" || ok
  out="$(run post "$(bash_json $S4 'git commit -m \"x\"; echo \"exit: $?\"' "$committed_old")")"
  expect_has "commit without gitOperation (older Claude Code)" "$out" "commit for APP-40."
  out="$(run post "$(bash_json $S4 'echo \"git commit\" && git log --grep commit' "$committed_old")")"
  expect_empty "echo git commit, git log --grep: nothing" "$out"

  S5=sess-eeee-5555
  out="$(run post "$(bash_json $S5 'git push -u origin main' "$pushed")")"
  expect_empty "push with no key: nothing" "$out"
  out="$(run post "$(bash_json $S5 'git commit -m \"no key\"' "$committed")")"
  expect_empty "commit with no key: nothing" "$out"
  out="$(run post "$(bash_json $S5 'git commit -m \"fix acme/app#12\"' "$committed")")"
  expect_has "commit: owner/repo#12 key" "$out" "commit for acme/app#12."
  [ -e "$CLAUDE_PLUGIN_DATA/$S5.acme_app_12.closing" ] && ok || bad "owner/repo#12: safe marker name"
  out="$(printf '{"session_id":"%s","hook_event_name":"PostToolUse","tool_name":"REPL","tool_input":{"code":"await $(\"git commit -m APP-50\")"},"tool_response":{"result":"[main 1a2b3c4] APP-50"}}' $S5 | "$SH" "$hooks/activity.sh" post)"
  expect_empty "REPL code: never read" "$out"

  S6=sess-ffff-6666
  run post "$(mcp_json $S6 start_tracking '{"issue_key":"APP-60"}' '{\n  \"account\": \"http://localhost:3000\",\n  \"result\": {\n    \"requestId\": \"r0\",\n    \"status\": \"rejected\"\n  },\n  \"session\": \"sess-ffff-6666\"\n}')" >/dev/null
  run post "$(mcp_json $S6 start_tracking '{"issue_key":"APP-62"}' '{\n  \"account\": \"http://localhost:3000\",\n  \"result\": {\n    \"error\": \"no timer scope\",\n    \"status\": \"failed\"\n  }\n}')" >/dev/null
  out="$(run post "$(bash_json $S6 'git commit -m wip' "$committed")")"
  expect_empty "start_tracking rejected: no current key" "$out"
  run post "$(mcp_json $S6 create_issue '{"project":"APP","summary":"x"}' '{\n  \"account\": \"http://localhost:3000\",\n  \"result\": {\"status\": \"pending\", \"requestId\": \"r1\"}\n}')" >/dev/null
  out="$(run post "$(bash_json $S6 'git commit -m wip2' "$committed")")"
  expect_empty "create_issue pending: no key" "$out"
  run post "$(mcp_json $S6 create_issue '{"project":"APP","summary":"x"}' '{\n  \"account\": \"http://localhost:3000\",\n  \"result\": {\"edited\": false, \"issueKey\": \"APP\", \"requestId\": \"r2\", \"result\": {\"connectionId\": 1, \"key\": \"APP-61\", \"url\": \"https://jira.example.com/browse/APP-61\"}, \"status\": \"done\", \"write\": \"create\"}\n}')" >/dev/null
  out="$(run post "$(bash_json $S6 'git commit -m wip3' "$committed")")"
  expect_has "create_issue done: current key" "$out" "commit for APP-61."
  S7=sess-gggg-7777
  run prompt "$(prompt_json $S7 'APP-70')" >/dev/null
  out="$(run post "$(bash_json $S7 'git push' "$pushed")")"
  expect_has "push without a closing: fixPushed" "$out" "advance_issue fixPushed"
  out="$(run post "$(bash_json $S7 'git push' '{"stdout":"Everything up-to-date","stderr":"","interrupted":false}')")"
  expect_empty "push up to date: nothing" "$out"

  # More command shapes.
  S9=sess-jjjj-9999
  run prompt "$(prompt_json $S9 'Correggi APP-90: la città non è salvata, più veloce')" >/dev/null
  [ "$(cat "$CLAUDE_PLUGIN_DATA/$S9.keys")" = APP-90 ] && ok || bad "prompt: accented text"
  out="$(run post "$(bash_json $S9 'cat > README.md <<'"'"'EOF'"'"'\nRun:\ngit commit -m \"APP-90\"\ngit push origin main\nEOF' '{"stdout":"","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":true}')")"
  expect_empty "git lines in a heredoc text: nothing" "$out"
  out="$(run post "$(bash_json $S9 'git commit -m \"APP-90: x\" 2>&1 | tail -3' '{"stdout":"lint failed\nhusky - pre-commit script failed (code 1)","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false}')")"
  expect_empty "commit failed behind a pipe: nothing" "$out"
  out="$(run post "$(bash_json $S9 'git commit -q -m \"APP-90: x\"' '{"stdout":"","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false}')")"
  expect_empty "quiet commit, older Claude Code (no evidence): nothing" "$out"
  out="$(printf '{"session_id":"%s","hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_input":{"command":"git commit -m \\"APP-90: add b\\""},"tool_use_id":"t","error":"Exit code 1\\nnothing to commit, working tree clean","is_interrupt":false}' $S9 | "$SH" "$hooks/activity.sh" fail)"
  expect_empty "fail event: silent" "$out"
  [ -e "$CLAUDE_PLUGIN_DATA/$S9.APP-90.closing" ] && bad "fail event: no marker" || ok
  out="$(run post "$(bash_json $S9 'git commit -F - <<'"'"'EOF'"'"'\nfix(login): keep the session\n\nUpgrades to JDK-17.\nEOF\n && git push' '{"stdout":"[feat/x 9f8e7d6] fix(login)\n To example.org:a/b.git\n   1..2  feat/x -> feat/x","stderr":"","interrupted":false,"isImage":false,"noOutputExpected":false,"gitOperation":{"commit":{"sha":"9f8e7d6","kind":"committed","branch":"feat/x"},"push":{"branch":"feat/x"}}}')")"
  expect_has "heredoc commit && push: one closing, current key over JDK-17" "$out" "commit for APP-90."
  n="$(count "$out" 'additionalContext')"
  [ "$n" = 1 ] && ok || bad "commit && push: one closing (got $n)"
  S10=sess-kkkk-1010
  out="$(run post "$(bash_json $S10 'git commit -m \"$(cat <<'"'"'EOF'"'"'\nfix: the form\n\nRefs APP-91\nEOF\n)\"' "$committed")")"
  expect_has "commit message from a heredoc, key in the body" "$out" "commit for APP-91."

  # Switches.
  S8=sess-hhhh-8888
  : >"$adir/$S8"
  out="$(INKLEDGER_NUDGES=0 run prompt "$(prompt_json $S8 'APP-80')")"
  expect_has "NUDGES=0: message time stays" "$out" "message at"
  expect_not "NUDGES=0: no nudge" "$out" "APP-80"
  out="$(INKLEDGER_NUDGES=0 run post "$(bash_json $S8 'git commit -m APP-80' "$committed")")"
  expect_empty "NUDGES=0: no closing" "$out"
  n="$(grep -c 'prompt\|post' "$adir/$S8.ev" 2>/dev/null)"
  [ "$n" = 2 ] && ok || bad "NUDGES=0: .ev still appended (got $n)"
  out="$(CLAUDE_PLUGIN_DATA= run prompt "$(prompt_json $S8 'APP-81')"; echo "rc=$?")"
  expect_has "no CLAUDE_PLUGIN_DATA: message time" "$out" "message at"
  expect_not "no CLAUDE_PLUGIN_DATA: no nudge" "$out" "APP-81"
  expect_has "no CLAUDE_PLUGIN_DATA: exit 0" "$out" "rc=0"
  out="$(CLAUDE_PLUGIN_DATA= run post "$(bash_json $S8 'git commit -m APP-81' "$committed")"; echo "rc=$?")"
  [ "$out" = "rc=0" ] && ok || bad "no CLAUDE_PLUGIN_DATA: post silent, got <$out>"
  out="$(CLAUDE_PLUGIN_DATA= start $S8 startup)"
  expect_has "no CLAUDE_PLUGIN_DATA: preamble still" "$out" "inkledger workflow"
  rm -rf "$adir"
  out="$(run prompt "$(prompt_json $S8 'APP-82')")"
  expect_not "no activity folder: no nudge" "$out" "APP-82"
  mkdir -p "$adir"
  out="$(run pre '{"session_id":"sess-iiii-9999","tool_name":"Bash","tool_input":{"command":"git commit -m APP-90"}}')"
  expect_empty "pre: silent" "$out"

  # Compaction and cleanup.
  out="$(start $S2 compact)"
  expect_has "compact: keys listed" "$out" "issues this session named: APP-20 (working on: APP-20)"
  touch "$CLAUDE_PLUGIN_DATA/old-sess-1.keys" "$CLAUDE_PLUGIN_DATA/old-sess-1.APP-1.closing"
  touch -t 202001010000 "$CLAUDE_PLUGIN_DATA/old-sess-1.seen"
  start sess-new-0000 startup >/dev/null
  [ -e "$CLAUDE_PLUGIN_DATA/old-sess-1.keys" ] && bad "cleanup: old session removed" || ok
  [ -e "$CLAUDE_PLUGIN_DATA/old-sess-1.APP-1.closing" ] && bad "cleanup: old markers removed" || ok
  [ -e "$CLAUDE_PLUGIN_DATA/$S2.keys" ] && ok || bad "cleanup: recent session kept"

  # Timing: a prompt with a key and a commit, 10 times each.
  t0="$(date +%s)"
  i=0
  while [ $i -lt 10 ]; do
    run prompt "$(prompt_json sess-time-$i "go on APP-$i")" >/dev/null
    run post "$(bash_json sess-time-$i 'git commit -m fix' "$committed")" >/dev/null
    i=$((i + 1))
  done
  t1="$(date +%s)"
  echo "timing [$SH]: 20 hook runs in $((t1 - t0)) s"
  [ $((t1 - t0)) -le 4 ] && ok || bad "timing: 20 runs took $((t1 - t0)) s"
  teardown
}

for SH in $shells; do suite; done
echo "hooks: $pass passed, $fail failed ($shells)"
[ "$fail" = 0 ]
