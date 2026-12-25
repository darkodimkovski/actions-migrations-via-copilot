#!/usr/bin/env bash
# =============================================================================
# hooks.test.sh — regression tests for plugin/hooks.json
#
# Verifies every hook behaves correctly against BOTH payload schemas:
#   - Copilot CLI / Cloud agent:  { "toolName": "...", "toolArgs": "<json string>", "sessionId": ... }
#   - VS Code Agent Plugins:      { "tool_name": "...", "tool_input": { ... }, "session_id": ... }
#
# Why this exists: the two surfaces send different field names, different arg
# encodings (string vs object), different tool names, and expect different
# output shapes. A change that silently breaks one surface would otherwise go
# unnoticed. This test pins the contract.
#
# Run:   ./plugin/hooks.test.sh
# Exit:  0 = all pass, 1 = one or more failures
#
# Requires: jq, bash
# =============================================================================

set -uo pipefail

HOOKS_JSON="$(cd "$(dirname "$0")" && pwd)/hooks.json"
PASS=0
FAIL=0

if ! command -v jq >/dev/null 2>&1; then
  echo "FATAL: jq is required to run these tests" >&2
  exit 1
fi
if [ ! -f "$HOOKS_JSON" ]; then
  echo "FATAL: hooks.json not found at $HOOKS_JSON" >&2
  exit 1
fi

# get_hook <event> <index>  -> prints the bash body
get_hook() { jq -r ".hooks.\"$1\"[$2].bash" "$HOOKS_JSON"; }

# run_case <label> <payload-json> <hook-bash> <expect: deny|allow|context|block>
run_case() {
  local label="$1" payload="$2" hook="$3" expect="$4"
  local out decision
  out=$(printf '%s' "$payload" | bash -c "$hook" 2>/dev/null)
  case "$expect" in
    deny)
      decision=$(printf '%s' "$out" | jq -r '.permissionDecision // .hookSpecificOutput.permissionDecision // "none"' 2>/dev/null)
      [ "$decision" = "deny" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    allow)
      decision=$(printf '%s' "$out" | jq -r '.permissionDecision // .hookSpecificOutput.permissionDecision // "none"' 2>/dev/null)
      [ "$decision" = "none" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    context)
      decision=$(printf '%s' "$out" | jq -r '.additionalContext // .hookSpecificOutput.additionalContext // "none"' 2>/dev/null)
      [ "$decision" != "none" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    block)
      decision=$(printf '%s' "$out" | jq -r '.decision // .hookSpecificOutput.decision // "none"' 2>/dev/null)
      [ "$decision" = "block" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    nocontext)
      decision=$(printf '%s' "$out" | jq -r '.additionalContext // .hookSpecificOutput.additionalContext // "none"' 2>/dev/null)
      [ "$decision" = "none" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    noblock)
      decision=$(printf '%s' "$out" | jq -r '.decision // .hookSpecificOutput.decision // "none"' 2>/dev/null)
      [ -n "$out" ] && [ "$decision" != "block" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
  esac
  FAIL=$((FAIL+1))
  echo "  FAIL $label"
  echo "       expected=$expect got=>>>$out<<<"
}

SECRET=$(get_hook preToolUse 0)
DESTRUCTIVE=$(get_hook preToolUse 1)
QUALITY=$(get_hook postToolUse 0)

echo "== hook bodies =="
# The Copilot CLI on Windows collapses "\\" to "\" when it hands a hook body to
# Git Bash, which silently breaks jq/grep patterns that rely on doubled
# backslashes. Bodies must use single backslashes or character classes instead.
DOUBLED=$(jq -r '.hooks | to_entries[] | .key as $k | .value | to_entries[] | select(.value.bash | contains("\\\\")) | "\($k)[\(.key)]"' "$HOOKS_JSON")
if [ -z "$DOUBLED" ]; then
  PASS=$((PASS+1)); echo "  ok   no hook body contains a doubled backslash"
else
  FAIL=$((FAIL+1)); echo "  FAIL doubled backslash in: $DOUBLED"
fi

echo "== preToolUse: secret detection =="
# CLI schema (toolArgs is a JSON string)
run_case "CLI  deny hardcoded password"      '{"toolName":"create","toolArgs":"{\"path\":\"c.yml\",\"content\":\"password: SuperSecret12345\"}"}' "$SECRET" deny
run_case "CLI  allow secrets-ref"            '{"toolName":"create","toolArgs":"{\"path\":\"w.yml\",\"content\":\"password: ${{ secrets.DB }}\"}"}' "$SECRET" allow
run_case "CLI  deny bash heredoc secret"     '{"toolName":"bash","toolArgs":"{\"command\":\"cat <<EOF > w.yml\\npassword: SuperSecret12345\\nEOF\"}"}' "$SECRET" deny
# VS Code schema (tool_input is an object)
run_case "VSC  deny hardcoded password"      '{"tool_name":"create_file","tool_input":{"filePath":"c.yml","content":"password: SuperSecret12345"}}' "$SECRET" deny
run_case "VSC  allow secrets-ref"            '{"tool_name":"create_file","tool_input":{"filePath":"w.yml","content":"password: ${{ secrets.DB }}"}}' "$SECRET" allow
run_case "VSC  allow no-content"             '{"tool_name":"create_file","tool_input":{"filePath":"x.txt"}}' "$SECRET" allow
run_case "VSC  deny shell redirect secret"   '{"tool_name":"run_in_terminal","tool_input":{"command":"printf \"token: hardcoded-secret-123\" > .github/workflows/x.yml","mode":"sync"}}' "$SECRET" deny

# --- regression: heredoc with secret + unrelated ${} elsewhere must still be blocked ---
run_case "CLI  deny heredoc secret w/ \${} nearby" \
  '{"toolName":"bash","toolArgs":"{\"command\":\"cat <<EOF > .env\\npassword: SuperSecret12345\\nblob: ${{ github.ref }}\\nEOF\"}"}' "$SECRET" deny
run_case "VSC  deny heredoc secret w/ \${} nearby" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"cat <<EOF > .env\npassword: SuperSecret12345\nblob: ${{ github.ref }}\nEOF","mode":"sync"}}' "$SECRET" deny

# --- regression: without jq, preToolUse must fail closed (deny), not silently allow ---
run_no_jq_case() {
  local label="$1" hook="$2" expect="$3" payload='{"toolName":"create","toolArgs":"{}"}'
  [ $# -ge 4 ] && payload="$4"
  local TMPBIN p dll
  TMPBIN=$(mktemp -d)
  for cmd in cat grep sed awk tr basename dirname ls mktemp head tail wc rm mkdir sort uniq date find cksum cut mv cp touch; do
    p=$(command -v "$cmd" 2>/dev/null)
    case "$p" in /*) ln -sf "$p" "$TMPBIN/$cmd" ;; esac
  done
  # Git Bash copies instead of linking; the copied tools need the MSYS runtime next to them.
  for dll in /usr/bin/msys-*.dll; do [ -f "$dll" ] && cp "$dll" "$TMPBIN/"; done
  local out; out=$(printf '%s' "$payload" | PATH="$TMPBIN" "$BASH" -c "$hook" 2>/dev/null)
  rm -rf "$TMPBIN"
  local decision
  case "$expect" in
    deny)
      decision=$(printf '%s' "$out" | jq -r '.permissionDecision // .hookSpecificOutput.permissionDecision // "none"' 2>/dev/null)
      [ "$decision" = "deny" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    block)
      decision=$(printf '%s' "$out" | jq -r '.decision // .hookSpecificOutput.decision // "none"' 2>/dev/null)
      [ "$decision" = "block" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    context)
      decision=$(printf '%s' "$out" | jq -r '.additionalContext // .hookSpecificOutput.additionalContext // "none"' 2>/dev/null)
      [ "$decision" != "none" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
    none)
      [ "$(printf '%s' "$out" | jq -c . 2>/dev/null)" = "{}" ] && { PASS=$((PASS+1)); echo "  ok   $label"; return; }
      ;;
  esac
  FAIL=$((FAIL+1))
  echo "  FAIL $label"
  echo "       expected=$expect got=>>>$out<<<"
}
run_no_jq_case "no-jq secret hook fails closed (deny)"      "$SECRET"      deny
run_no_jq_case "no-jq destructive hook fails closed (deny)" "$DESTRUCTIVE" deny

# --- regression: same-line ${...} anywhere on line must NOT exempt a hardcoded value ---
run_case "CLI  deny same-line hardcoded value w/ trailing comment expr" \
  '{"toolName":"create","toolArgs":"{\"path\":\"c.yml\",\"content\":\"token: hardcoded-secret-123 # ${{ github.ref }}\"}"}' "$SECRET" deny
run_case "VSC  deny same-line hardcoded value w/ trailing comment expr" \
  '{"tool_name":"create_file","tool_input":{"filePath":"c.yml","content":"token: hardcoded-secret-123 # ${{ github.ref }}"}}' "$SECRET" deny

run_case "CLI  deny secret before comment delimiter and reference" \
  '{"toolName":"create","toolArgs":{"path":"c.yml","file_text":"token: SuperSecret12345 # reference: ${{ secrets.SERVICE_TOKEN }}"}}' "$SECRET" deny
run_case "VSC  deny secret before comment delimiter and reference" \
  '{"tool_name":"create_file","tool_input":{"filePath":"c.yml","content":"token: SuperSecret12345 # reference: ${{ secrets.SERVICE_TOKEN }}"}}' "$SECRET" deny
run_case "CLI  deny heredoc secret before comment delimiter and reference" \
  '{"toolName":"bash","toolArgs":{"command":"cat <<EOF > c.yml\ntoken: SuperSecret12345 # reference: ${{ secrets.SERVICE_TOKEN }}\nEOF"}}' "$SECRET" deny
run_case "VSC  deny heredoc secret before comment delimiter and reference" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"cat <<EOF > c.yml\ntoken: SuperSecret12345 # reference: ${{ secrets.SERVICE_TOKEN }}\nEOF","mode":"sync"}}' "$SECRET" deny
run_case "CLI  deny assignment after unrelated delimiter" \
  '{"toolName":"create","toolArgs":{"path":"c.yml","file_text":"note: value; API_KEY=SuperSecret12345 # reference: ${{ secrets.SERVICE_TOKEN }}"}}' "$SECRET" deny
run_case "VSC  allow reference before a comment delimiter" \
  '{"tool_name":"create_file","tool_input":{"filePath":"c.yml","content":"token: ${{ secrets.SERVICE_TOKEN }} # reference: stored safely"}}' "$SECRET" allow
run_case "CLI  allow shell reference before a comment delimiter" \
  '{"toolName":"bash","toolArgs":{"command":"cat <<EOF > c.yml\ntoken: ${{ secrets.SERVICE_TOKEN }} # reference: stored safely\nEOF"}}' "$SECRET" allow

# --- regression: quoted JSON/YAML key with hardcoded value must be blocked ---
run_case "CLI  deny quoted JSON key \"password\":secret" \
  '{"toolName":"create","toolArgs":"{\"path\":\"c.yml\",\"content\":\"{\\\"password\\\":\\\"SuperSecret12345\\\"}\"}"}' "$SECRET" deny
run_case "VSC  deny quoted JSON key \"password\":secret" \
  '{"tool_name":"create_file","tool_input":{"filePath":"c.yml","content":"{\"password\":\"SuperSecret12345\"}"}}' "$SECRET" deny

echo "== preToolUse: report and PR secret protection =="
REPORT_TOKEN="ghp_$(printf '%036d' 0)"
REPORT_TEXT="| SERVICE_TOKEN | $REPORT_TOKEN |"
payload=$(jq -cn --arg text "$REPORT_TEXT" '{toolName:"create",toolArgs:{path:"report.md",file_text:$text}}')
run_case "CLI file_text report is scanned" "$payload" "$SECRET" deny
payload=$(jq -cn --arg text "$REPORT_TEXT" '{tool_name:"create_file",tool_input:{filePath:"report.md",content:$text}}')
run_case "VSC create_file content report is scanned" "$payload" "$SECRET" deny
payload=$(jq -cn --arg text "$REPORT_TEXT" '{tool_name:"apply_patch",tool_input:{input:("*** Begin Patch\n*** Add File: report.md\n+" + $text + "\n*** End Patch\n")}}')
run_case "VSC apply_patch input report is scanned" "$payload" "$SECRET" deny
payload=$(jq -cn --arg text "$REPORT_TEXT" '{tool_name:"github-mcp-server-pull_request_write",tool_input:{method:"create",owner:"example",repo:"migration-test",head:"migration",base:"main",title:"Migration report",body:$text}}')
run_case "MCP pull_request_write body report is scanned" "$payload" "$SECRET" deny
run_case "report blocks generic Markdown secret value" \
  '{"toolName":"create","toolArgs":{"path":".github/ci-archive/MIGRATION-README.md","content":"| SERVICE_TOKEN | example-secret-12345 |"}}' "$SECRET" deny
# Regression: the value is not always the cell right after the name (name | scope | value layout).
run_case "report blocks secret in a later table column" \
  '{"toolName":"create","toolArgs":{"path":".github/ci-archive/MIGRATION-README.md","content":"| SERVICE_TOKEN | Repository | example-secret-12345 |"}}' "$SECRET" deny
run_case "VSC report blocks secret in a later table column" \
  '{"tool_name":"create_file","tool_input":{"filePath":"MIGRATION-README.md","content":"| SERVICE_TOKEN | Repository | example-secret-12345 |"}}' "$SECRET" deny
run_case "patch report blocks secret in a later table column" \
  '{"toolName":"apply_patch","toolArgs":"*** Begin Patch\n*** Add File: report.md\n+| SERVICE_TOKEN | Repository | example-secret-12345 |\n*** End Patch\n"}' "$SECRET" deny
run_case "report blocks secret after a reference cell" \
  '{"toolName":"create","toolArgs":{"content":"| SERVICE_TOKEN | ${{ secrets.SERVICE_TOKEN }} | example-secret-12345 |"}}' "$SECRET" deny
run_case "report permits names scopes and references" \
  '{"toolName":"create","toolArgs":{"content":"| SERVICE_TOKEN | Repository | ${{ secrets.SERVICE_TOKEN }} |\n| ENVIRONMENT | Organization | ${{ vars.ENVIRONMENT }} |"}}' "$SECRET" allow
payload=$(jq -cn --arg token "$REPORT_TOKEN" '{toolName:"bash",toolArgs:{command:("gh pr create --body " + $token)}}')
run_case "report blocks secret in shell PR body" "$payload" "$SECRET" deny
payload=$(jq -cn --arg token "$REPORT_TOKEN" '{tool_name:"replace_string_in_file",tool_input:{oldString:$token,newString:"${{ secrets.SERVICE_TOKEN }}"}}')
run_case "report permits removing existing secret" "$payload" "$SECRET" allow
payload=$(jq -cn --arg token "$REPORT_TOKEN" '{tool_name:"apply_patch",tool_input:{input:("*** Update File: report.md\n+" + $token)}}')
run_case "report blocks added patch content" "$payload" "$SECRET" deny
payload=$(jq -cn --arg token "$REPORT_TOKEN" '{tool_name:"apply_patch",tool_input:{input:("*** Update File: report.md\n-" + $token + "\n+[REDACTED]")}}')
run_case "report permits patch removing existing secret" "$payload" "$SECRET" allow
payload=$(jq -cn --arg token "$REPORT_TOKEN" '{toolName:"apply_patch",toolArgs:("*** Begin Patch\n*** Add File: unsafe-report.md\n+" + $token + "\n*** End Patch\n")}')
run_case "cloud raw patch addition is scanned" "$payload" "$SECRET" deny
payload=$(jq -cn '{toolName:"apply_patch",toolArgs:"*** Begin Patch\n*** Add File: safe-report.md\n+${{ secrets.SERVICE_TOKEN }}\n*** End Patch\n"}')
run_case "cloud raw patch permits safe reference" "$payload" "$SECRET" allow
payload=$(jq -cn --arg token "$REPORT_TOKEN" '{toolName:"apply_patch",toolArgs:("*** Begin Patch\n*** Update File: report.md\n-" + $token + "\n+[REDACTED]\n*** End Patch\n")}')
run_case "cloud raw patch permits credential removal" "$payload" "$SECRET" allow
payload=$(jq -cn --arg token "$REPORT_TOKEN" '{tool_name:"github-mcp-server-push_files",tool_input:{files:[{path:"report.md",content:$token}]}}')
run_case "report blocks nested file content" "$payload" "$SECRET" deny
output=$(printf '%s' "$payload" | bash -c "$SECRET")
if printf '%s' "$output" | grep -qF "$REPORT_TOKEN"; then
  FAIL=$((FAIL+1)); echo "  FAIL denial echoed credential value"
else
  PASS=$((PASS+1)); echo "  ok   denial does not echo credential value"
fi

echo "== preToolUse: destructive op guard =="
run_case "CLI  deny rm README.md"            '{"toolName":"bash","toolArgs":"{\"command\":\"rm README.md\"}"}' "$DESTRUCTIVE" deny
run_case "CLI  deny rm Jenkinsfile"          '{"toolName":"bash","toolArgs":"{\"command\":\"rm Jenkinsfile\"}"}' "$DESTRUCTIVE" deny
run_case "VSC  deny rm README.md"            '{"tool_name":"run_in_terminal","tool_input":{"command":"rm README.md","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  allow git mv to ci-archive"   '{"tool_name":"run_in_terminal","tool_input":{"command":"git mv Jenkinsfile .github/ci-archive/Jenkinsfile","mode":"sync"}}' "$DESTRUCTIVE" allow
run_case "VSC  deny rm Jenkinsfile w/redir"  '{"tool_name":"run_in_terminal","tool_input":{"command":"rm Jenkinsfile 2>&1","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  deny git mv README.md"        '{"tool_name":"run_in_terminal","tool_input":{"command":"git mv README.md .github/ci-archive/README.md","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  deny path traversal"          '{"tool_name":"run_in_terminal","tool_input":{"command":"rm -f .github/ci-archive/../../README.md","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  allow rm inside ci-archive"   '{"tool_name":"run_in_terminal","tool_input":{"command":"rm -rf .github/ci-archive/old","mode":"sync"}}' "$DESTRUCTIVE" allow
run_case "VSC  deny find -delete"            '{"tool_name":"run_in_terminal","tool_input":{"command":"find . -name x -delete","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  deny sudo rm wrapper"         '{"tool_name":"run_in_terminal","tool_input":{"command":"sudo rm README.md","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  deny /bin/rm wrapper"         '{"tool_name":"run_in_terminal","tool_input":{"command":"/bin/rm README.md","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  deny command rm wrapper"      '{"tool_name":"run_in_terminal","tool_input":{"command":"command rm README.md","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  allow non-terminal tool noop" '{"tool_name":"create_file","tool_input":{"filePath":"x.txt","content":"hi"}}' "$DESTRUCTIVE" allow

# --- regression: multi-source git mv must validate EVERY source, not just the last ---
run_case "VSC  deny multi-source git mv w/ unapproved source" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"git mv README.md Jenkinsfile .github/ci-archive/","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  allow multi-source git mv all-approved sources" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"git mv Jenkinsfile .travis.yml .github/ci-archive/","mode":"sync"}}' "$DESTRUCTIVE" allow

# --- regression: absolute path ending in .github/ci-archive that ISN'T under $PWD must deny ---
run_case "VSC  deny mv to external /tmp/.github/ci-archive" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"git mv Jenkinsfile /tmp/x/.github/ci-archive/Jenkinsfile","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  deny rm under external .github/ci-archive" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"rm -rf /tmp/x/.github/ci-archive/blah","mode":"sync"}}' "$DESTRUCTIVE" deny

# --- regression: shell-wrapper (bash -c, sh -c, etc) must be unwrapped before destructive-op scan ---
run_case "CLI  deny bash -c 'rm README.md'" \
  '{"toolName":"bash","toolArgs":"{\"command\":\"bash -c \\\"rm README.md\\\"\"}"}' "$DESTRUCTIVE" deny
run_case "VSC  deny bash -c 'rm README.md'" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"bash -c \"rm README.md\"","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  deny sh -c 'rm Jenkinsfile'" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"sh -c \"rm Jenkinsfile\"","mode":"sync"}}' "$DESTRUCTIVE" deny
run_case "VSC  allow bash -c 'git mv Jenkinsfile .github/ci-archive/'" \
  '{"tool_name":"run_in_terminal","tool_input":{"command":"bash -c \"git mv Jenkinsfile .github/ci-archive/Jenkinsfile\"","mode":"sync"}}' "$DESTRUCTIVE" allow

echo "== migration session tracking =="
# The gate only applies to sessions that ran a migration, and only to workflow files that
# changed after the session's first tool call. State lives under MIGRATION_GATE_STATE_DIR.
export MIGRATION_GATE_STATE_DIR
MIGRATION_GATE_STATE_DIR=$(mktemp -d)
TRACK=$(get_hook preToolUse 2)
SUBSTART=$(get_hook subagentStart 0)
GATE=$(get_hook agentStop 0)
SC_CLI=$(get_hook sessionEnd 0)
SC_STOP=$(get_hook Stop 0)

write_dirty() {
  cat > "$1" <<'YML'
name: CD
on: [push]
jobs:
  d:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
YML
}
write_clean() {
  cat > "$1" <<'YML'
name: CI
permissions:
  contents: read
on: [push]
jobs:
  b:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683 # v4.2.2
YML
}
# new_repo -> a repo with a pre-existing, unrelated workflow that has issues (legacy.yml)
new_repo() {
  local d; d=$(mktemp -d)
  mkdir -p "$d/.github/workflows"
  write_dirty "$d/.github/workflows/legacy.yml"
  printf '%s' "$d"
}
hook() { printf '%s' "$1" | bash -c "$2" 2>/dev/null; }
# start <payload>: the session's first tool call (takes the workflow baseline)
start() { hook "$1" "$TRACK" >/dev/null; }
check() {
  if eval "$2"; then PASS=$((PASS+1)); echo "  ok   $1"; else FAIL=$((FAIL+1)); echo "  FAIL $1"; fi
}
entries() { cat "$1/.github/MIGRATION-SCORECARD.md" 2>/dev/null | grep -c '^## '; }

run_case "CLI  tracker never denies"  '{"sessionId":"x","toolName":"bash","toolArgs":"{\"command\":\"ls\"}"}' "$TRACK" allow
run_case "VSC  tracker never denies"  '{"session_id":"x","tool_name":"read_file","tool_input":{"filePath":"a"}}' "$TRACK" allow

echo "== non-migration sessions are left alone =="
R=$(new_repo)
start '{"sessionId":"n1","cwd":"'"$R"'","toolName":"view","toolArgs":{"path":"README.md"}}'
run_case "CLI  agentStop allows non-migration session" '{"sessionId":"n1","cwd":"'"$R"'","timestamp":1000}' "$GATE" noblock
run_case "CLI  Stop allows non-migration session" '{"sessionId":"n1","cwd":"'"$R"'","timestamp":"1970-01-01T00:00:01.000Z"}' "$SC_STOP" noblock
# a workflow edited in a session that never migrates is not checked either
write_dirty "$R/.github/workflows/edited.yml"
run_case "CLI  postToolUse ignores workflow write outside a migration" \
  '{"sessionId":"n1","cwd":"'"$R"'","toolName":"create","toolArgs":{"path":"'"$R"'/.github/workflows/edited.yml"}}' "$QUALITY" nocontext
run_case "CLI  agentStop ignores workflow edit outside a migration" '{"sessionId":"n1","cwd":"'"$R"'","timestamp":2000}' "$GATE" noblock
hook '{"sessionId":"n1","cwd":"'"$R"'","reason":"complete"}' "$SC_CLI" >/dev/null
start '{"session_id":"n2","cwd":"'"$R"'","tool_name":"read_file","tool_input":{"filePath":"README.md"}}'
run_case "VSC  Stop allows non-migration session" '{"session_id":"n2","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" noblock
check "no scorecard for non-migration sessions" '[ ! -e "$R/.github/MIGRATION-SCORECARD.md" ]'
check "unrelated workflow untouched" 'grep -q "actions/checkout@v4" "$R/.github/workflows/legacy.yml"'
rm -rf "$R"

echo "== CLI migration: only files the migration changed are checked =="
R=$(new_repo)
write_dirty "$R/.github/workflows/uncommitted.yml"   # dirty before the session started
start '{"sessionId":"m1","cwd":"'"$R"'","toolName":"skill","toolArgs":{"skill":"migration-core"}}'
write_clean "$R/.github/workflows/migrated.yml"
run_case "CLI  agentStop allows clean migration despite unrelated dirty workflows" \
  '{"sessionId":"m1","cwd":"'"$R"'","timestamp":1000}' "$GATE" noblock
# migrated file written by apply_patch gets the per-file check
write_dirty "$R/.github/workflows/migrated.yml"
PATCH='*** Begin Patch\n*** Update File: '"$R"'/.github/workflows/migrated.yml\n@@\n-x\n+y\n*** End Patch'
run_case "CLI  postToolUse flags apply_patch workflow write in a migration" \
  '{"sessionId":"m1","cwd":"'"$R"'","toolName":"apply_patch","toolArgs":"'"$PATCH"'"}' "$QUALITY" context
run_case "CLI  postToolUse flags relative workflow path in a migration" \
  '{"sessionId":"m1","cwd":"'"$R"'","toolName":"create","toolArgs":"{\"path\":\".github/workflows/migrated.yml\"}"}' "$QUALITY" context
run_case "CLI  postToolUse leaves clean pre-existing workflows alone" \
  '{"sessionId":"m1","cwd":"'"$R"'","toolName":"edit","toolArgs":{"path":"'"$R"'/README.md"}}' "$QUALITY" nocontext
OUT=$(hook '{"sessionId":"m1","cwd":"'"$R"'","timestamp":2000}' "$GATE")
check "CLI  agentStop blocks dirty migrated workflow" '[ "$(printf "%s" "$OUT" | jq -r .decision)" = block ]'
check "CLI  block names only the migrated file" 'printf "%s" "$OUT" | grep -q "attempt 1/3): migrated.yml" && ! printf "%s" "$OUT" | grep -qE "legacy.yml|uncommitted.yml"'
# Copilot CLI fires agentStop and Stop for the same turn; one turn is one attempt
hook '{"sessionId":"m1","cwd":"'"$R"'","timestamp":"1970-01-01T00:00:02.000Z"}' "$SC_STOP" >/dev/null
OUT=$(hook '{"sessionId":"m1","cwd":"'"$R"'","timestamp":3000}' "$GATE")
check "CLI  agentStop + Stop on the same turn count one attempt" 'printf "%s" "$OUT" | grep -q "attempt 2/3"'
run_case "CLI  agentStop attempt 3 blocks" '{"sessionId":"m1","cwd":"'"$R"'","timestamp":4000}' "$GATE" block
run_case "CLI  agentStop attempt 4 allows (safety valve)" '{"sessionId":"m1","cwd":"'"$R"'","timestamp":5000}' "$GATE" noblock
# a workflow written from a shell command is caught by the turn-end scan
printf 'name: X\non: [push]\njobs: {}\n' > "$R/.github/workflows/shell.yml"
OUT=$(hook '{"sessionId":"m1","cwd":"'"$R"'","timestamp":6000}' "$GATE")
check "CLI  shell-written workflow is checked" 'printf "%s" "$OUT" | grep -q "shell.yml: no-permissions"'
write_clean "$R/.github/workflows/migrated.yml"; write_clean "$R/.github/workflows/shell.yml"
hook '{"sessionId":"m1","cwd":"'"$R"'","reason":"complete"}' "$SC_CLI" >/dev/null
check "CLI  sessionEnd scorecard lists only migrated files" \
  'grep -q "workflows: total=2, clean=2, with_issues=0" "$R/.github/MIGRATION-SCORECARD.md" && grep -q "| migrated.yml | clean |" "$R/.github/MIGRATION-SCORECARD.md" && ! grep -qE "legacy.yml|uncommitted.yml" "$R/.github/MIGRATION-SCORECARD.md"'
check "CLI  sessionEnd removes session state" '[ ! -e "$MIGRATION_GATE_STATE_DIR/m1" ]'
rm -rf "$R"

echo "== CLI migrator subagent =="
R=$(new_repo)
start '{"sessionId":"root1","cwd":"'"$R"'","toolName":"view","toolArgs":{"path":"azure-pipelines.yml"}}'
hook '{"sessionId":"root1","cwd":"'"$R"'","agentName":"actions-migrator:azure-devops-migrator"}' "$SUBSTART" >/dev/null
write_dirty "$R/.github/workflows/migrated.yml"
run_case "CLI  subagent stop is gated through the root session" \
  '{"sessionId":"sub1","agentId":"sub1","parentAgentId":"root1","cwd":"'"$R"'","timestamp":1000}' "$GATE" block
run_case "CLI  root agentStop is gated after subagentStart" '{"sessionId":"root1","cwd":"'"$R"'","timestamp":2000}' "$GATE" block
rm -rf "$R"
R=$(new_repo)
start '{"sessionId":"root2","cwd":"'"$R"'","toolName":"task","toolArgs":{"agent_type":"actions-migrator:gitlab-migrator","prompt":"migrate"}}'
write_dirty "$R/.github/workflows/migrated.yml"
run_case "CLI  task call to a *-migrator marks the session" '{"sessionId":"root2","cwd":"'"$R"'","timestamp":1000}' "$GATE" block
rm -rf "$R"
R=$(new_repo)
start '{"sessionId":"root3","cwd":"'"$R"'","toolName":"task","toolArgs":{"agent_type":"actions-migrator:reusable-workflow-builder"}}'
write_dirty "$R/.github/workflows/reusable-build.yml"
run_case "CLI  non-migrator agent does not mark the session" '{"sessionId":"root3","cwd":"'"$R"'","timestamp":1000}' "$GATE" noblock
rm -rf "$R"

echo "== VS Code migration (Stop) =="
R=$(new_repo)
start '{"session_id":"v1","cwd":"'"$R"'","tool_name":"read_file","tool_input":{"filePath":"/home/u/.vscode/agent-plugins/actions-migrator/skills/migration-core/SKILL.md"}}'
write_dirty "$R/.github/workflows/migrated.yml"
run_case "VSC  postToolUse flags dirty migrated workflow" \
  '{"session_id":"v1","cwd":"'"$R"'","tool_name":"create_file","tool_input":{"filePath":"'"$R"'/.github/workflows/migrated.yml"}}' "$QUALITY" context
run_case "VSC  postToolUse non-workflow file noop" \
  '{"session_id":"v1","cwd":"'"$R"'","tool_name":"create_file","tool_input":{"filePath":"'"$R"'/README.md"}}' "$QUALITY" nocontext
OUT=$(hook '{"session_id":"v1","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP")
check "VSC  Stop blocks dirty migrated workflow only" \
  'printf "%s" "$OUT" | grep -q "attempt 1/3): migrated.yml" && ! printf "%s" "$OUT" | grep -q legacy.yml'
check "VSC  Stop does not append on blocked run" '[ "$(entries "$R")" -eq 0 ]'
BEFORE=$(entries "$R")
hook '{"session_id":"v1","cwd":"'"$R"'","stop_hook_active":true}' "$SC_STOP" >/dev/null
check "VSC  Stop no-ops when stop_hook_active=true" '[ "$(entries "$R")" -eq "$BEFORE" ]'
write_clean "$R/.github/workflows/migrated.yml"
run_case "VSC  Stop allows after clean fix" '{"session_id":"v1","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" noblock
check "VSC  Stop appends scorecard with only migrated files" \
  '[ "$(entries "$R")" -eq 1 ] && grep -q "workflows: total=1, clean=1, with_issues=0" "$R/.github/MIGRATION-SCORECARD.md" && ! grep -q legacy.yml "$R/.github/MIGRATION-SCORECARD.md"'
rm -rf "$R"
R=$(new_repo)
start '{"session_id":"v2","cwd":"'"$R"'","tool_name":"create_file","tool_input":{"filePath":"'"$R"'/.github/ci-archive/MIGRATION-README.md"}}'
write_dirty "$R/.github/workflows/migrated.yml"
run_case "VSC  CI archive write marks the session" '{"session_id":"v2","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" block
run_case "VSC  Stop attempt 2 blocks" '{"session_id":"v2","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" block
run_case "VSC  Stop attempt 3 blocks" '{"session_id":"v2","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" block
run_case "VSC  Stop attempt 4 allows (safety valve)" '{"session_id":"v2","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" noblock
check "VSC  safety-valve release still records issues" 'grep -q "| migrated.yml | unpinned-actions, no-permissions |" "$R/.github/MIGRATION-SCORECARD.md"'
rm -rf "$R"

echo "== actionlint: runner-decision-required placeholder =="
# Migrated jobs that need a human runner decision deliberately use
# "runs-on: runner-decision-required". Only that actionlint finding is ignored;
# every other finding, including other unknown labels, still blocks. The stub
# mimics actionlint's runner-label check and its -ignore <regex> flag.
STUB=$(mktemp -d)
cat > "$STUB/actionlint" <<'SH'
#!/usr/bin/env bash
ign=(); files=()
while [ $# -gt 0 ]; do
  case "$1" in -ignore) ign+=("$2"); shift 2 ;; -*) shift ;; *) files+=("$1"); shift ;; esac
done
rc=0
for f in "${files[@]}"; do
  while IFS= read -r lbl; do
    case "$lbl" in ubuntu-latest|windows-latest|macos-latest|self-hosted) continue ;; esac
    msg="label \"$lbl\" is unknown. available labels are \"ubuntu-latest\", \"windows-latest\""
    skip=0
    for p in "${ign[@]}"; do printf '%s\n' "$msg" | grep -qE -- "$p" && skip=1; done
    [ "$skip" -eq 1 ] && continue
    echo "$f:1:1: $msg [runner-label]"; rc=1
  done < <(sed -nE 's/^[[:space:]]*runs-on:[[:space:]]*([^[:space:]#]+).*/\1/p' "$f")
done
exit $rc
SH
chmod +x "$STUB/actionlint"
OLDPATH=$PATH; PATH="$STUB:$PATH"
write_runner() {
  write_clean "$1"
  sed -i "s/runs-on: ubuntu-latest/runs-on: $2/" "$1"
}
R=$(new_repo)
WF="$R/.github/workflows/migrated.yml"
write_runner "$STUB/probe.yml" runner-decision-required
check "stub reports the placeholder label without -ignore" '! actionlint "$STUB/probe.yml" >/dev/null'
start '{"sessionId":"r1","cwd":"'"$R"'","toolName":"skill","toolArgs":{"skill":"migration-core"}}'
write_runner "$WF" runner-decision-required
run_case "CLI  postToolUse ignores runner-decision-required" \
  '{"sessionId":"r1","cwd":"'"$R"'","toolName":"create","toolArgs":{"path":"'"$WF"'"}}' "$QUALITY" nocontext
run_case "CLI  agentStop ignores runner-decision-required" '{"sessionId":"r1","cwd":"'"$R"'","timestamp":1000}' "$GATE" noblock
run_case "CLI  Stop ignores runner-decision-required" '{"sessionId":"r1","cwd":"'"$R"'","timestamp":"1970-01-01T00:00:01.000Z"}' "$SC_STOP" noblock
write_runner "$WF" big-gpu-runner
OUT=$(hook '{"sessionId":"r1","cwd":"'"$R"'","toolName":"create","toolArgs":{"path":"'"$WF"'"}}' "$QUALITY")
check "CLI  postToolUse still reports another unknown label" 'printf "%s" "$OUT" | grep -q "big-gpu-runner"'
OUT=$(hook '{"sessionId":"r1","cwd":"'"$R"'","timestamp":2000}' "$GATE")
check "CLI  agentStop blocks another unknown label" \
  '[ "$(printf "%s" "$OUT" | jq -r .decision)" = block ] && printf "%s" "$OUT" | grep -q "migrated.yml: actionlint-errors"'
# both labels in one file: the placeholder does not hide the other finding
cat >> "$WF" <<'YML'
  c:
    runs-on: runner-decision-required
    steps:
      - run: echo c
YML
run_case "CLI  agentStop blocks placeholder plus another unknown label" '{"sessionId":"r1","cwd":"'"$R"'","timestamp":3000}' "$GATE" block
write_runner "$WF" runner-decision-required
hook '{"sessionId":"r1","cwd":"'"$R"'","reason":"complete"}' "$SC_CLI" >/dev/null
check "CLI  sessionEnd scorecard counts placeholder workflow as clean" \
  'grep -q "| migrated.yml | clean |" "$R/.github/MIGRATION-SCORECARD.md"'
rm -rf "$R"
R=$(new_repo)
WF="$R/.github/workflows/migrated.yml"
start '{"session_id":"r2","cwd":"'"$R"'","tool_name":"read_file","tool_input":{"filePath":"/p/skills/migration-core/SKILL.md"}}'
write_runner "$WF" runner-decision-required
run_case "VSC  postToolUse ignores runner-decision-required" \
  '{"session_id":"r2","cwd":"'"$R"'","tool_name":"create_file","tool_input":{"filePath":"'"$WF"'"}}' "$QUALITY" nocontext
run_case "VSC  Stop ignores runner-decision-required" '{"session_id":"r2","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" noblock
check "VSC  Stop scorecard counts placeholder workflow as clean" 'grep -q "| migrated.yml | clean |" "$R/.github/MIGRATION-SCORECARD.md"'
rm -rf "$R"
R=$(new_repo)
WF="$R/.github/workflows/migrated.yml"
start '{"session_id":"r3","cwd":"'"$R"'","tool_name":"read_file","tool_input":{"filePath":"/p/skills/migration-core/SKILL.md"}}'
write_runner "$WF" big-gpu-runner
run_case "VSC  postToolUse reports another unknown label" \
  '{"session_id":"r3","cwd":"'"$R"'","tool_name":"create_file","tool_input":{"filePath":"'"$WF"'"}}' "$QUALITY" context
run_case "VSC  Stop blocks another unknown label" '{"session_id":"r3","cwd":"'"$R"'","stop_hook_active":false}' "$SC_STOP" block
rm -rf "$R"
PATH=$OLDPATH; rm -rf "$STUB"

echo "== without jq =="
R=$(new_repo)
run_no_jq_case "no-jq quality hook silent outside a migration" "$QUALITY" none '{"sessionId":"j1","toolName":"create","toolArgs":"{}"}'
run_no_jq_case "no-jq quality gate allows a non-migration session" "$GATE" none '{"sessionId":"j1","cwd":"'"$R"'"}'
run_no_jq_case "no-jq VS Code Stop allows a non-migration session" "$SC_STOP" none '{"session_id":"j1","cwd":"'"$R"'"}'
run_no_jq_case "no-jq tracker marks a migration" "$TRACK" none '{"sessionId":"j1","toolName":"skill","toolArgs":{"skill":"migration-core"}}'
check "no-jq tracker wrote the migration marker" '[ -f "$MIGRATION_GATE_STATE_DIR/j1/migration" ]'
run_no_jq_case "no-jq quality hook emits advisory in a migration" "$QUALITY" context '{"sessionId":"j1","toolName":"create","toolArgs":"{}"}'
run_no_jq_case "no-jq quality gate fails closed in a migration (block)" "$GATE" block '{"sessionId":"j1","cwd":"'"$R"'"}'
run_no_jq_case "no-jq VS Code Stop fails closed in a migration (block)" "$SC_STOP" block '{"session_id":"j1","cwd":"'"$R"'"}'
check "no-jq gates write no scorecard" '[ ! -e "$R/.github/MIGRATION-SCORECARD.md" ]'
rm -rf "$R"

echo "== scorecard deduplication =="
R=$(new_repo)
start '{"sessionId":"t-dedup","cwd":"'"$R"'","toolName":"skill","toolArgs":{"skill":"migration-core"}}'
write_clean "$R/.github/workflows/migrated.yml"
hook '{"session_id":"t-dedup","cwd":"'"$R"'","reason":"complete"}' "$SC_STOP" >/dev/null
hook '{"session_id":"t-dedup","cwd":"'"$R"'","reason":"cancelled"}' "$SC_STOP" >/dev/null
check "distinct reason appends" '[ "$(entries "$R")" -eq 2 ]'
hook '{"session_id":"t-dedup","cwd":"'"$R"'","reason":"complete"}' "$SC_STOP" >/dev/null
hook '{"sessionId":"t-dedup","cwd":"'"$R"'","reason":"complete"}' "$SC_CLI" >/dev/null
check "duplicate completion events append once" '[ "$(entries "$R")" -eq 2 ]'
hook '{"sessionId":"t-other","cwd":"'"$R"'","reason":"complete"}' "$SC_CLI" >/dev/null
check "a session that did not migrate appends nothing" '[ "$(entries "$R")" -eq 2 ]'
rm -rf "$R"

rm -rf "$MIGRATION_GATE_STATE_DIR"

echo
echo "------------------------------------------------------------"
echo "Hook contract tests: $PASS passed, $FAIL failed"
echo "------------------------------------------------------------"
[ "$FAIL" -eq 0 ]
