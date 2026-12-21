#!/usr/bin/env bash
# Tests for hooks/agy-hook.sh and bin/install-agy (Antigravity adapter).
# Run: bash plugins/dev-team/tests/agy-adapter.test.sh
set -uo pipefail

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADAPTER="$PLUGIN/hooks/agy-hook.sh"
INSTALLER="$PLUGIN/bin/install-agy"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
mkdir -p "$HOME"
export GATE_LEDGER_ROOT="$TMP/ledger"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset GATE_LEDGER_GATES

pass=0
fail=0
check() {
  if [[ "$2" == "$3" ]]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL: %s\n  expected: %s\n  actual:   %s\n' "$1" "$3" "$2"
  fi
}

# --- agy-hook.sh PreToolUse tests ---
repo="$TMP/repo"
mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "init"

out="$(jq -n --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:"git status"}},cwd:$d}' | "$ADAPTER" merge-gate)"
check "merge-gate allows safe git status" "$(jq -r .decision <<<"$out")" "allow"

out="$(jq -n --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:"git push --force origin main"}},cwd:$d}' | "$ADAPTER" merge-gate)"
check "merge-gate denies force push to main" "$(jq -r .decision <<<"$out")" "deny"
check "merge-gate deny includes reason" "$(jq -r '.reason | length > 0' <<<"$out")" "true"

# Oversized CommandLine exceeding Linux MAX_ARG_STRLEN (128 KiB) must not fail open.
large_payload="$TMP/large-payload.json"
python3 -c '
import json, sys
payload = {"toolCall": {"name": "run_command", "args": {"CommandLine": "git push --force origin main # " + ("A" * 200000)}}, "cwd": sys.argv[1]}
sys.stdout.write(json.dumps(payload))
' "$repo" >"$large_payload"
out="$("$ADAPTER" merge-gate <"$large_payload")"
check "merge-gate denies oversized force-push CommandLine" "$(jq -r .decision <<<"$out")" "deny"

# Assemble attribution trailers at runtime so this test file never carries literal ones.
trailer="Co-Authored-By: Cla""ude <noreply@example.com>"
out="$(jq -n --arg c "git commit -m \"Msg\n\n$trailer\"" --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:$c}},cwd:$d}' | "$ADAPTER" attribution-guard)"
check "attribution-guard denies commit carrying Claude trailer" "$(jq -r .decision <<<"$out")" "deny"

agy_trailer="Co-Authored-By: Agent (Anti""gravity) <noreply@example.com>"
out="$(jq -n --arg c "git commit -m \"Msg\n\n$agy_trailer\"" --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:$c}},cwd:$d}' | "$ADAPTER" attribution-guard)"
check "attribution-guard denies commit carrying Antigravity trailer with n before keyword" "$(jq -r .decision <<<"$out")" "deny"

gem_trailer="Co-Authored-By: Agent <gem""ini@example.com>"
out="$(jq -n --arg c "git commit -m \"Msg\n\n$gem_trailer\"" --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:$c}},cwd:$d}' | "$ADAPTER" attribution-guard)"
check "attribution-guard denies commit carrying Gemini trailer" "$(jq -r .decision <<<"$out")" "deny"

gen_gem="Generated with Gem""ini"
out="$(jq -n --arg c "git commit -m \"Msg\n\n$gen_gem\"" --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:$c}},cwd:$d}' | "$ADAPTER" attribution-guard)"
check "attribution-guard denies Gemini generated-with footer" "$(jq -r .decision <<<"$out")" "deny"

gen_agy="Generated with Anti""gravity"
out="$(jq -n --arg c "git commit -m \"Msg\n\n$gen_agy\"" --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:$c}},cwd:$d}' | "$ADAPTER" attribution-guard)"
check "attribution-guard denies Antigravity generated-with footer" "$(jq -r .decision <<<"$out")" "deny"

out="$(jq -n --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:"git commit -m \"Plain msg\""}},cwd:$d}' | "$ADAPTER" attribution-guard)"
check "attribution-guard allows clean commit" "$(jq -r .decision <<<"$out")" "allow"

out="$(jq -n --arg d "$repo" '{toolCall:{name:"read_file",args:{Path:"README.md"}},cwd:$d}' | "$ADAPTER" merge-gate)"
check "missing CommandLine returns allow" "$(jq -r .decision <<<"$out")" "allow"

out="$(jq -n --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:["git","status"]}},cwd:$d}' | "$ADAPTER" merge-gate)"
check "non-string CommandLine fails closed" "$(jq -r .decision <<<"$out")" "deny"

out="$("$ADAPTER" merge-gate <<<"not-valid-json")"
check "malformed JSON on PreToolUse fails closed" "$(jq -r .decision <<<"$out")" "deny"
check "malformed JSON deny emits invalid-or-empty payload reason" "$(jq -r '.reason | contains("invalid or empty JSON payload")' <<<"$out")" "true"

out="$("$ADAPTER" merge-gate </dev/null)"
check "empty stdin on PreToolUse fails closed" "$(jq -r .decision <<<"$out")" "deny"
check "empty stdin deny emits invalid-or-empty payload reason" "$(jq -r '.reason | contains("invalid or empty JSON payload")' <<<"$out")" "true"

out="$("$ADAPTER" attribution-guard <<<"[]")"
check "non-object JSON on attribution-guard fails closed" "$(jq -r .decision <<<"$out")" "deny"
check "non-object JSON deny emits invalid-or-empty payload reason" "$(jq -r '.reason | contains("invalid or empty JSON payload")' <<<"$out")" "true"

"$ADAPTER" bogus >/dev/null 2>&1
check "unknown adapter target exits 2" "$?" "2"

# Fail-closed when jq is absent from PATH.
no_jq_bin="$TMP/no-jq-bin"
mkdir -p "$no_jq_bin"
for util in bash env dirname cat rm mktemp; do
  ln -s "$(command -v "$util")" "$no_jq_bin/$util"
done
no_jq_out="$(PATH="$no_jq_bin" "$ADAPTER" merge-gate <<<'{"toolCall":{"args":{"CommandLine":"git push -f origin main"}}}')"
check "PreToolUse fails closed without jq" "$(jq -r .decision <<<"$no_jq_out")" "deny"
check "PreToolUse no-jq deny names agy-hook and jq" "$(jq -r '.reason | contains("agy-hook") and contains("jq")' <<<"$no_jq_out")" "true"

# --- agy-hook.sh SessionStart tests ---
pol_out="$(jq -n --arg d "$repo" '{cwd:$d}' | "$ADAPTER" session-context policy)"
check "session-context policy emits injectSteps systemMessage" \
  "$(jq -r '.injectSteps[0].systemMessage.systemMessage | contains("Plugin root") and contains("Personal coding guides")' <<<"$pol_out")" "true"
check "session-context policy expands CLAUDE_PLUGIN_ROOT in body" \
  "$(jq -r --arg r "$PLUGIN" '.injectSteps[0].systemMessage.systemMessage | contains($r + "/context/")' <<<"$pol_out")" "true"

proc_out="$(jq -n --arg d "$repo" '{workspacePaths:[$d]}' | "$ADAPTER" session-context process)"
check "session-context process emits injectSteps systemMessage" \
  "$(jq -r '.injectSteps[0].systemMessage.systemMessage | contains("Development process")' <<<"$proc_out")" "true"

mod_out="$(jq -n --arg d "$repo" '{workspacePaths:[$d]}' | "$ADAPTER" session-context models --harness antigravity)"
check "session-context models forwards --harness antigravity" \
  "$(jq -r '.injectSteps[0].systemMessage.systemMessage | contains("active harness: antigravity") and contains("flash_lite") and (contains("### claude-code") | not) and (contains("### pi") | not)' <<<"$mod_out")" "true"

# --- install-agy tests ---
target="$TMP/agy-plugins/dev-team"
"$INSTALLER" --source "$PLUGIN" --target "$target" >/dev/null
check "install-agy exits 0" "$?" "0"

for link in skills context bin templates hooks README.md; do
  check "symlink created for $link" "$(test -L "$target/$link" && echo yes || echo no)" "yes"
done

check "plugin.json has matching name" "$(jq -r .name "$target/plugin.json")" "dev-team"
check "plugin.json has matching version" "$(jq -r .version "$target/plugin.json")" "$(jq -r .version "$PLUGIN/.claude-plugin/plugin.json")"
check "plugin.json drops Claude-only schema key" "$(jq 'has("$schema")' "$target/plugin.json")" "false"
check "hooks.json wires PreToolUse on run_command" \
  "$(jq -r '.["dev-team-guards"].PreToolUse[0].matcher' "$target/hooks.json")" "run_command"
check "hooks.json wires SessionStart policy, process, and models" \
  "$(jq -r '.["dev-team-guards"].SessionStart | "\(length):\(.[2].command)"' "$target/hooks.json")" \
  "3:./hooks/agy-hook.sh session-context models --harness antigravity"

src_agent_count="$(find "$PLUGIN/agents" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
dst_agent_count="$(find "$target/agents" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
check "generated agent stub count matches source agents" "$dst_agent_count" "$src_agent_count"
check "implementer stub maps write and bash tools" \
  "$(grep -c '^tools: \[read_file, write_file, edit_file, run_command, manage_task, search_web\]$' "$target/agents/implementer.md")" "1"
check "pr-reviewer stub stays read-only plus command and search tools" \
  "$(grep -c '^tools: \[read_file, run_command, manage_task, search_web\]$' "$target/agents/pr-reviewer.md")" "1"
check "agent stub sets subagent: true and omits Claude model" \
  "$(grep -c '^subagent: true$' "$target/agents/pr-reviewer.md"):$(grep -c '^model:' "$target/agents/pr-reviewer.md")" "1:0"
check "code-health-reviewer stub references preloaded skill" \
  "$(grep -c 'skills/code-health/SKILL.md' "$target/agents/code-health-reviewer.md")" "1"
check "researcher stub stays read-only plus command and search tools" \
  "$(grep -c '^tools: \[read_file, run_command, manage_task, search_web\]$' "$target/agents/researcher.md")" "1"
check "researcher stub sets subagent: true and omits model" \
  "$(grep -c '^subagent: true$' "$target/agents/researcher.md"):$(grep -c '^model:' "$target/agents/researcher.md")" "1:0"

# Re-run idempotency and stale-agent cleanup.
touch "$target/agents/stale-removed-agent.md"
"$INSTALLER" --source "$PLUGIN" --target "$target" >/dev/null
check "idempotent re-run exits 0" "$?" "0"
check "re-run removes stale generated agent stub" \
  "$(test -e "$target/agents/stale-removed-agent.md" && echo present || echo gone)" "gone"

# Hooks run cleanly from the installed plugin directory (matching Antigravity cwd = plugin root).
inst_out="$(cd "$target" && jq -n --arg d "$repo" '{toolCall:{name:"run_command",args:{CommandLine:"git push --force origin main"}},cwd:$d}' | PLUGIN_ROOT="$target" ./hooks/agy-hook.sh merge-gate)"
check "installed hooks.json command denies force push from plugin root" "$(jq -r .decision <<<"$inst_out")" "deny"

# Safety: install refuses symlink target, file target, unmanaged non-empty dir, mid-loop collisions, and symlink clobbers.
file_target="$TMP/file-target"
touch "$file_target"
"$INSTALLER" --source "$PLUGIN" --target "$file_target" >/dev/null 2>&1
check "install refuses regular-file target" "$?" "2"

symlink_dest="$TMP/symlink-dest"
mkdir -p "$symlink_dest"
symlink_target="$TMP/symlink-target"
ln -s "$symlink_dest" "$symlink_target"
symlink_err="$("$INSTALLER" --source "$PLUGIN" --target "$symlink_target" 2>&1 >/dev/null)"
check "install refuses symlink target" "$?" "2"
check "install symlink target refusal names symlink target" "$(grep -c 'symlink target' <<<"$symlink_err")" "1"
check "symlink install destination stays empty" "$(find "$symlink_dest" -mindepth 1 | wc -l | tr -d ' ')" "0"

nonempty_unmanaged="$TMP/nonempty-unmanaged"
mkdir -p "$nonempty_unmanaged/other-plugin"
echo "keep" >"$nonempty_unmanaged/other-plugin/data.txt"
"$INSTALLER" --source "$PLUGIN" --target "$nonempty_unmanaged" >/dev/null 2>&1
check "install refuses existing non-empty unmanaged directory" "$?" "2"
check "non-empty unmanaged directory untouched" "$(cat "$nonempty_unmanaged/other-plugin/data.txt")" "keep"
check "non-empty unmanaged directory gets no marker" "$(test -e "$nonempty_unmanaged/.installed-by-dev-team" && echo yes || echo no)" "no"

collision_target="$TMP/collision-target"
mkdir -p "$collision_target/context"
touch "$collision_target/.installed-by-dev-team"
"$INSTALLER" --source "$PLUGIN" --target "$collision_target" >/dev/null 2>&1
check "install refuses overwriting non-symlink directory" "$?" "2"
check "pre-validation leaves earlier entry untouched on collision" "$(test -e "$collision_target/skills" && echo yes || echo no)" "no"

victim="$TMP/victim.txt"
echo "untouched" >"$victim"
clobber_target="$TMP/clobber-target"
mkdir -p "$clobber_target"
touch "$clobber_target/.installed-by-dev-team"
ln -s "$victim" "$clobber_target/plugin.json"
"$INSTALLER" --source "$PLUGIN" --target "$clobber_target" >/dev/null 2>&1
check "install refuses writing through symlinked plugin.json" "$?" "2"
check "external symlink target left untouched" "$(cat "$victim")" "untouched"
partial_links=0
for link in skills context bin templates hooks README.md; do
  if [[ -e "$clobber_target/$link" || -L "$clobber_target/$link" ]]; then
    partial_links=$((partial_links + 1))
  fi
done
check "symlinked plugin.json refusal creates no partial symlinks" "$partial_links" "0"

# Safety: uninstall refuses unmanaged directory without marker, symlink target, symlink marker, and unmanaged files.
unmanaged="$TMP/unmanaged"
mkdir -p "$unmanaged"
echo "keep" >"$unmanaged/data.txt"
echo '{"name":"keep"}' >"$unmanaged/plugin.json"
unmanaged_err="$("$INSTALLER" --uninstall --target "$unmanaged" 2>&1 >/dev/null)"
check "uninstall refuses non-empty directory without marker" "$?" "2"
check "uninstall without marker names missing regular marker" "$(grep -c 'without regular \.installed-by-dev-team' <<<"$unmanaged_err")" "1"
check "unmanaged non-empty directory file left intact" "$(cat "$unmanaged/data.txt")" "keep"
check "unmanaged plugin.json sentinel left intact" "$(cat "$unmanaged/plugin.json")" '{"name":"keep"}'

symlink_uninstall="$TMP/symlink-uninstall"
ln -s "$target" "$symlink_uninstall"
sym_un_err="$("$INSTALLER" --uninstall --target "$symlink_uninstall" 2>&1 >/dev/null)"
check "uninstall refuses symlink target" "$?" "2"
check "uninstall symlink target refusal names symlink target" "$(grep -c 'symlink target' <<<"$sym_un_err")" "1"
check "symlink uninstall leaves real installed target intact" "$(test -f "$target/plugin.json" && echo yes || echo no)" "yes"

sym_marker_target="$TMP/sym-marker-target"
"$INSTALLER" --source "$PLUGIN" --target "$sym_marker_target" >/dev/null
rm -f "$sym_marker_target/.installed-by-dev-team"
ln -s "$victim" "$sym_marker_target/.installed-by-dev-team"
sym_mk_err="$("$INSTALLER" --uninstall --target "$sym_marker_target" 2>&1 >/dev/null)"
check "uninstall refuses symlink marker file" "$?" "2"
check "uninstall symlink marker refusal names marker" "$(grep -c '\.installed-by-dev-team' <<<"$sym_mk_err")" "1"
check "uninstall symlink marker leaves plugin.json intact" "$(test -f "$sym_marker_target/plugin.json" && echo yes || echo no)" "yes"
check "uninstall symlink marker leaves pointed file untouched" "$(cat "$victim")" "untouched"

extra_file="$target/user-notes.txt"
echo "preserve" >"$extra_file"
"$INSTALLER" --uninstall --target "$target" >/dev/null 2>&1
check "uninstall refuses removing target with unmanaged file" "$?" "2"
check "unmanaged file inside target preserved on uninstall" "$(cat "$extra_file")" "preserve"
rm -f "$extra_file"

"$INSTALLER" --source "$PLUGIN" --target "$target" >/dev/null
check "re-install after removing unmanaged file exits 0" "$?" "0"
"$INSTALLER" --uninstall --target "$target" >/dev/null
check "uninstall removes installed plugin" "$(test -e "$target" && echo present || echo gone)" "gone"
check "uninstall leaves source repo intact" "$(test -d "$PLUGIN/skills" && echo yes || echo no)" "yes"

echo "$pass passed, $fail failed"
(( fail == 0 ))
