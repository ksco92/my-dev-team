#!/usr/bin/env bash
# Tests for hooks/codex-hook.sh and bin/install-codex (OpenAI Codex adapter).
# Run: bash plugins/dev-team/tests/codex-adapter.test.sh
set -uo pipefail

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ADAPTER="$PLUGIN/hooks/codex-hook.sh"
INSTALLER="$PLUGIN/bin/install-codex"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
mkdir -p "$HOME"
export GATE_LEDGER_ROOT="$TMP/ledger"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
ORIG_CODEX_BIN="${CODEX_BIN:-}"
unset GATE_LEDGER_GATES CODEX_HOME CODEX_BIN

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

# --- codex-hook.sh PreToolUse tests ---
repo="$TMP/repo"
mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "init"

jq -n --arg d "$repo" '{tool_input:{command:"git status"},cwd:$d}' | "$ADAPTER" merge-gate >/dev/null 2>&1
check "merge-gate allows safe git status" "$?" "0"

out_file="$TMP/out.txt"
err_file="$TMP/err.txt"
jq -n --arg d "$repo" '{tool_input:{command:"git push --force origin main"},cwd:$d}' | "$ADAPTER" merge-gate >"$out_file" 2>"$err_file"
check "merge-gate denies force push to main with exit 2" "$?" "2"
check "merge-gate deny writes plain reason to stderr" \
  "$(grep -q 'merge-gate:' "$err_file" && ! grep -q '^{' "$err_file" && echo yes || echo no)" "yes"
check "merge-gate deny leaves stdout empty" "$(test ! -s "$out_file" && echo yes || echo no)" "yes"

# Oversized command exceeding Linux MAX_ARG_STRLEN (128 KiB) must fail closed.
large_payload="$TMP/large-payload.json"
python3 -c '
import json, sys
payload = {"tool_input": {"command": "git push --force origin main # " + ("A" * 200000)}, "cwd": sys.argv[1]}
sys.stdout.write(json.dumps(payload))
' "$repo" >"$large_payload"
"$ADAPTER" merge-gate <"$large_payload" >/dev/null 2>"$err_file"
check "merge-gate denies oversized force-push payload" "$?" "2"
check "merge-gate oversized deny writes stderr reason" "$(test -s "$err_file" && echo yes || echo no)" "yes"

# Assemble attribution trailer at runtime so this file never carries a literal one.
trailer="Co-Authored-By: Cla""ude <noreply@example.com>"
jq -n --arg c "git commit -m \"Msg\n\n$trailer\"" --arg d "$repo" '{tool_input:{command:$c},cwd:$d}' | "$ADAPTER" attribution-guard >"$out_file" 2>"$err_file"
check "attribution-guard denies commit carrying Claude trailer" "$?" "2"
check "attribution-guard deny writes plain reason to stderr" \
  "$(grep -q 'attribution-guard:' "$err_file" && ! grep -q '^{' "$err_file" && echo yes || echo no)" "yes"
check "attribution-guard deny leaves stdout empty" "$(test ! -s "$out_file" && echo yes || echo no)" "yes"

# Fake PreToolUse hooks verify stderr-only, plain-stdout-only, and empty-output fallbacks.
fake_root="$TMP/fake-plugin"
mkdir -p "$fake_root/hooks"
cat >"$fake_root/hooks/merge-gate.sh" <<'EOF'
#!/usr/bin/env bash
echo "stderr only reason" >&2
exit 2
EOF
chmod +x "$fake_root/hooks/merge-gate.sh"
PLUGIN_ROOT="$fake_root" "$ADAPTER" merge-gate <<<'{"tool_input":{"command":"git status"}}' >"$out_file" 2>"$err_file"
check "PreToolUse non-zero stderr-only exits 2" "$?" "2"
check "PreToolUse stderr-only forwards stderr text" "$(cat "$err_file")" "stderr only reason"

cat >"$fake_root/hooks/merge-gate.sh" <<'EOF'
#!/usr/bin/env bash
echo "plain stdout reason"
exit 1
EOF
PLUGIN_ROOT="$fake_root" "$ADAPTER" merge-gate <<<'{"tool_input":{"command":"git status"}}' >"$out_file" 2>"$err_file"
check "PreToolUse non-zero plain-stdout-only exits 2" "$?" "2"
check "PreToolUse plain-stdout-only forwards stdout text to stderr" "$(cat "$err_file")" "plain stdout reason"

cat >"$fake_root/hooks/merge-gate.sh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
PLUGIN_ROOT="$fake_root" "$ADAPTER" merge-gate <<<'{"tool_input":{"command":"git status"}}' >"$out_file" 2>"$err_file"
check "PreToolUse non-zero empty-output exits 2" "$?" "2"
check "PreToolUse empty-output emits fallback reason" "$(cat "$err_file")" "codex-hook: blocked by merge-gate"

jq -n --arg d "$repo" '{tool_input:{command:"git commit -m \"Plain msg\""},cwd:$d}' | "$ADAPTER" attribution-guard >/dev/null 2>&1
check "attribution-guard allows clean commit" "$?" "0"

jq -n --arg d "$repo" '{tool_input:{},cwd:$d}' | "$ADAPTER" merge-gate >/dev/null 2>&1
check "missing tool_input.command allows" "$?" "0"

jq -n --arg d "$repo" '{tool_input:{command:""},cwd:$d}' | "$ADAPTER" merge-gate >/dev/null 2>&1
check "empty tool_input.command allows" "$?" "0"

jq -n --arg d "$repo" '{tool_input:{command:["git","status"]},cwd:$d}' | "$ADAPTER" merge-gate >/dev/null 2>&1
check "non-string array tool_input.command fails closed" "$?" "2"

jq -n --arg d "$repo" '{tool_input:{command:123},cwd:$d}' | "$ADAPTER" merge-gate >/dev/null 2>&1
check "non-string numeric tool_input.command fails closed" "$?" "2"

jq -n --arg d "$repo" '{tool_input:"invalid",cwd:$d}' | "$ADAPTER" merge-gate >/dev/null 2>&1
check "non-object tool_input fails closed" "$?" "2"

"$ADAPTER" merge-gate <<<"not-valid-json" >/dev/null 2>&1
check "malformed JSON on PreToolUse fails closed" "$?" "2"

"$ADAPTER" merge-gate </dev/null >/dev/null 2>&1
check "empty stdin on PreToolUse fails closed" "$?" "2"

printf 'null\n' | "$ADAPTER" merge-gate >/dev/null 2>&1
check "null JSON stdin on PreToolUse fails closed" "$?" "2"

"$ADAPTER" bogus >/dev/null 2>"$err_file"
check "unknown adapter target exits 2" "$?" "2"
check "unknown adapter target prints usage to stderr" "$(grep -c 'codex-hook: unknown target' "$err_file")" "1"

# Fail-closed on PreToolUse and fail-open on SubagentStop when jq is absent.
no_jq_bin="$TMP/no-jq-bin"
mkdir -p "$no_jq_bin"
for util in bash env dirname cat rm mktemp; do
  ln -s "$(command -v "$util")" "$no_jq_bin/$util"
done
PATH="$no_jq_bin" "$ADAPTER" merge-gate <<<'{"tool_input":{"command":"git push -f origin main"}}' >/dev/null 2>"$err_file"
check "PreToolUse fails closed without jq" "$?" "2"
check "PreToolUse no-jq stderr names codex-hook and jq" "$(grep -c 'codex-hook: jq is required' "$err_file")" "1"

PLUGIN_ROOT="$TMP/missing-plugin" "$ADAPTER" merge-gate <<<'{"tool_input":{"command":"git status"}}' >/dev/null 2>&1
check "PreToolUse fails closed when target script is missing" "$?" "2"

# --- codex-hook.sh SubagentStop (verdict-guard) tests ---
jq -n '{agent_type:"pr-reviewer",last_assistant_message:"Looks good."}' | "$ADAPTER" verdict-guard >/dev/null 2>"$err_file"
check "verdict-guard denies review gate missing verdict block" "$?" "2"
check "verdict-guard writes feedback to stderr" "$(grep -c 'verdict-guard:' "$err_file")" "1"

jq -n '{agent_type:"pr-reviewer",last_assistant_message:"Review complete.\n\nGATE: pr-reviewer\nVERDICT: PASS\nHEAD: abcdef1\nFINDINGS: 0"}' | "$ADAPTER" verdict-guard >/dev/null 2>&1
check "verdict-guard allows valid review-gate verdict" "$?" "0"

jq -n '{agent_type:"implementer",last_assistant_message:"Done."}' | "$ADAPTER" verdict-guard >/dev/null 2>&1
check "verdict-guard ignores non-gate subagent" "$?" "0"

PATH="$no_jq_bin" "$ADAPTER" verdict-guard <<<'{"agent_type":"pr-reviewer","last_assistant_message":"no verdict"}' >/dev/null 2>&1
check "verdict-guard fails open without jq" "$?" "0"

# --- codex-hook.sh SessionStart (session-context) tests ---
pol_out="$(jq -n --arg d "$repo" '{cwd:$d}' | "$ADAPTER" session-context policy)"
check "session-context policy exits 0" "$?" "0"
pol_ok="$(python3 - "$pol_out" "$PLUGIN" <<'PY'
import sys
text, root = sys.argv[1], sys.argv[2]
prefix = f"Plugin root (`${{CLAUDE_PLUGIN_ROOT}}`): `{root}`"
print("yes" if prefix in text and "# Harness policy" in text and f"{root}/context/" in text else "no")
PY
)"
check "session-context policy includes Plugin root and policy heading" "$pol_ok" "yes"

proc_out="$(jq -n --arg d "$repo" '{cwd:$d}' | "$ADAPTER" session-context process)"
check "session-context process exits 0 and emits Development process" \
  "$(grep -c '^# Development process (resolved from ' <<<"$proc_out")" "1"

cat >"$repo/DEV_PROCESS.md" <<'EOF'
---
tracker: none
host: local
workspace: branch
---

# Process

## Models

### claude-code

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | opus | | |

### codex

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | inherit | | |
| high | gpt-5.4 | high | |
EOF

mod_out="$(jq -n --arg d "$repo" '{cwd:$d}' | "$ADAPTER" session-context models --harness codex)"
check "session-context models --harness codex selects only codex table" \
  "$(python3 -c 'import sys; s=sys.argv[1]; print("yes" if "active harness: codex" in s and "gpt-5.4" in s and "### claude-code" not in s else "no")' "$mod_out")" "yes"

PLUGIN_ROOT="$TMP/missing-plugin" "$ADAPTER" session-context policy <<<'not-json' >/dev/null 2>&1
check "session-context fails open when script is missing" "$?" "0"

# --- install-codex tests ---
codex_home="$TMP/codex-home-fresh"
CODEX_HOME="$codex_home" "$INSTALLER" --source "$PLUGIN" --skip-plugin >/dev/null
check "install-codex installs into CODEX_HOME env with --skip-plugin" "$?" "0"

src_agent_count="$(find "$PLUGIN/agents" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
dst_agent_count="$(find "$codex_home/agents" -maxdepth 1 -name '*.toml' | wc -l | tr -d ' ')"
check "generated agent toml count matches source agents" "$dst_agent_count" "$src_agent_count"

toml_check="$(python3 - "$codex_home/agents" "$PLUGIN" <<'PY'
import sys, tomllib
from pathlib import Path
agents_dir, plugin = Path(sys.argv[1]), Path(sys.argv[2]).resolve()
expected_ro = {
    "code-health-reviewer",
    "cold-reader",
    "oss-readiness-reviewer",
    "pr-reviewer",
    "readme-reviewer",
    "researcher",
    "security-reviewer",
}
for p in sorted(agents_dir.glob("*.toml")):
    data = tomllib.loads(p.read_text(encoding="utf-8"))
    name = data["name"]
    mode = data["sandbox_mode"]
    instr = data["developer_instructions"]
    assert data["description"], f"empty description in {p}"
    assert str(plugin) in instr, f"missing plugin root in {p}"
    assert f"agents/{p.stem}.md" in instr, f"missing agent path in {p}"
    if name == "implementer":
        assert mode == "workspace-write", f"implementer mode={mode}"
    elif name in expected_ro:
        assert mode == "read-only", f"{name} mode={mode}"
    if name == "code-health-reviewer":
        assert "skills/code-health/SKILL.md" in instr, "missing preloaded skill"
print("ok")
PY
)"
check "all generated agent TOMLs parse via tomllib with expected sandbox_mode and instructions" "$toml_check" "ok"

hooks_check="$(jq -r '
  (.hooks.PreToolUse | length == 1)
  and (.hooks.PreToolUse[0].matcher == "Bash")
  and (.hooks.PreToolUse[0].hooks | length == 2)
  and (.hooks.PreToolUse[0].hooks[0].timeout == 60)
  and (.hooks.PreToolUse[0].hooks[0].command | contains("codex-hook.sh merge-gate"))
  and (.hooks.PreToolUse[0].hooks[1].command | contains("codex-hook.sh attribution-guard"))
  and (.hooks.SubagentStop | length == 1)
  and (.hooks.SubagentStop[0].hooks[0].command | contains("codex-hook.sh verdict-guard"))
  and (.hooks.SessionStart | length == 1)
  and (.hooks.SessionStart[0].hooks | length == 3)
  and (.hooks.SessionStart[0].hooks[2].command | contains("session-context models --harness codex"))
' "$codex_home/hooks.json")"
check "hooks.json wires PreToolUse, SubagentStop, and SessionStart" "$hooks_check" "true"

# Installed PreToolUse command runs cleanly from hooks.json.
merge_cmd="$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$codex_home/hooks.json")"
jq -n --arg d "$repo" '{tool_input:{command:"git push --force origin main"},cwd:$d}' | bash -c "$merge_cmd" >/dev/null 2>&1
check "installed hooks.json merge-gate command denies force push" "$?" "2"

# Idempotent re-install does not duplicate hooks.json entries.
"$INSTALLER" --source "$PLUGIN" --codex-home "$codex_home" --skip-plugin >/dev/null
check "idempotent re-install exits 0" "$?" "0"
check "idempotent re-install keeps single group per hook event" \
  "$(jq -r '[.hooks.PreToolUse, .hooks.SubagentStop, .hooks.SessionStart] | map(length) | join(":")' "$codex_home/hooks.json")" "1:1:1"

# Clean uninstall removes managed agents, manifest, and installer-created hooks.json.
"$INSTALLER" --uninstall --codex-home "$codex_home" >/dev/null
check "uninstall on fresh install exits 0" "$?" "0"
check "uninstall deletes installer-created hooks.json" "$(test -e "$codex_home/hooks.json" && echo present || echo gone)" "gone"
check "uninstall deletes manifest" "$(test -e "$codex_home/.dev-team-codex-manifest.json" && echo present || echo gone)" "gone"
check "uninstall removes empty agents dir" "$(test -e "$codex_home/agents" && echo present || echo gone)" "gone"

# Preserve pre-existing user hooks and user agent across install, re-install, and uninstall.
user_home="$TMP/codex-home-user"
mkdir -p "$user_home/agents"
cat >"$user_home/agents/custom-user.toml" <<'EOF'
name = "custom-user"
description = "User custom agent"
sandbox_mode = "read-only"
developer_instructions = "Keep me."
EOF
cat >"$user_home/hooks.json" <<'EOF'
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "echo user-pre-hook",
            "timeout": 5
          }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "echo user-stop-hook",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
EOF

"$INSTALLER" --source "$PLUGIN" --codex-home "$user_home" --skip-plugin >/dev/null
check "install with pre-existing user hooks and agent exits 0" "$?" "0"
check "install preserves user PreToolUse and Stop hooks alongside dev-team" \
  "$(jq -r '(.hooks.PreToolUse | length == 2) and (.hooks.PreToolUse[0].hooks[0].command == "echo user-pre-hook") and (.hooks.Stop[0].hooks[0].command == "echo user-stop-hook")' "$user_home/hooks.json")" "true"
check "install preserves custom-user.toml" "$(test -f "$user_home/agents/custom-user.toml" && echo yes || echo no)" "yes"

"$INSTALLER" --source "$PLUGIN" --codex-home "$user_home" --skip-plugin >/dev/null
check "re-install with user hooks remains deduplicated" \
  "$(jq -r '(.hooks.PreToolUse | length == 2) and (.hooks.SessionStart | length == 1)' "$user_home/hooks.json")" "true"

"$INSTALLER" --uninstall --codex-home "$user_home" >/dev/null
check "uninstall with user hooks exits 0" "$?" "0"
check "uninstall preserves user hooks.json without dev-team entries" \
  "$(jq -r '(.hooks.PreToolUse | length == 1) and (.hooks.PreToolUse[0].hooks[0].command == "echo user-pre-hook") and (.hooks.Stop[0].hooks[0].command == "echo user-stop-hook") and ((.hooks | has("SubagentStop")) | not) and ((.hooks | has("SessionStart")) | not)' "$user_home/hooks.json")" "true"
check "uninstall preserves custom-user.toml and removes managed agents" \
  "$(test -f "$user_home/agents/custom-user.toml" && ! test -e "$user_home/agents/implementer.toml" && echo yes || echo no)" "yes"

# Pruning stale managed agents on re-install when source drops an agent.
src_copy="$TMP/src-copy/plugins/dev-team"
mkdir -p "$src_copy/agents" "$src_copy/hooks"
cp "$PLUGIN/agents/"*.md "$src_copy/agents/"
cp "$PLUGIN/hooks/codex-hook.sh" "$src_copy/hooks/codex-hook.sh"
chmod +x "$src_copy/hooks/codex-hook.sh"
prune_home="$TMP/codex-home-prune"
"$INSTALLER" --source "$src_copy" --codex-home "$prune_home" --skip-plugin >/dev/null
rm -f "$src_copy/agents/cold-reader.md"
"$INSTALLER" --source "$src_copy" --codex-home "$prune_home" --skip-plugin >/dev/null
check "re-install prunes removed managed agent" "$(test -e "$prune_home/agents/cold-reader.toml" && echo present || echo gone)" "gone"
check "re-install keeps remaining managed agents" "$(test -f "$prune_home/agents/implementer.toml" && echo yes || echo no)" "yes"

# Safety refusals: unmanaged collision, symlinks, malformed hooks.json, unmanaged uninstall.
collision_home="$TMP/collision-home"
mkdir -p "$collision_home/agents"
echo 'name = "implementer"' >"$collision_home/agents/implementer.toml"
"$INSTALLER" --source "$PLUGIN" --codex-home "$collision_home" --skip-plugin >/dev/null 2>&1
check "install refuses unmanaged agent file collision" "$?" "2"
check "collision refusal does not create hooks.json" "$(test -e "$collision_home/hooks.json" && echo yes || echo no)" "no"

sym_home="$TMP/sym-home"
ln -s "$TMP" "$sym_home"
"$INSTALLER" --source "$PLUGIN" --codex-home "$sym_home" --skip-plugin >/dev/null 2>&1
check "install refuses symlink CODEX_HOME" "$?" "2"

file_home="$TMP/file-home"
touch "$file_home"
"$INSTALLER" --source "$PLUGIN" --codex-home "$file_home" --skip-plugin >/dev/null 2>&1
check "install refuses regular-file CODEX_HOME" "$?" "2"

sym_agents_home="$TMP/sym-agents-home"
mkdir -p "$sym_agents_home"
ln -s "$TMP" "$sym_agents_home/agents"
"$INSTALLER" --source "$PLUGIN" --codex-home "$sym_agents_home" --skip-plugin >/dev/null 2>&1
check "install refuses symlink agents directory" "$?" "2"

victim="$TMP/victim.txt"
echo "untouched" >"$victim"
sym_hooks_home="$TMP/sym-hooks-home"
mkdir -p "$sym_hooks_home"
ln -s "$victim" "$sym_hooks_home/hooks.json"
"$INSTALLER" --source "$PLUGIN" --codex-home "$sym_hooks_home" --skip-plugin >/dev/null 2>&1
check "install refuses symlink hooks.json" "$?" "2"
check "symlink hooks.json target left untouched" "$(cat "$victim")" "untouched"

sym_manifest_home="$TMP/sym-manifest-home"
mkdir -p "$sym_manifest_home"
ln -s "$victim" "$sym_manifest_home/.dev-team-codex-manifest.json"
"$INSTALLER" --source "$PLUGIN" --codex-home "$sym_manifest_home" --skip-plugin >/dev/null 2>&1
check "install refuses symlink manifest" "$?" "2"

sym_agent_home="$TMP/sym-agent-home"
mkdir -p "$sym_agent_home/agents"
ln -s "$victim" "$sym_agent_home/agents/implementer.toml"
"$INSTALLER" --source "$PLUGIN" --codex-home "$sym_agent_home" --skip-plugin >/dev/null 2>&1
check "install refuses symlink agent target" "$?" "2"
check "symlink agent target left untouched" "$(cat "$victim")" "untouched"

bad_hooks_home="$TMP/bad-hooks-home"
mkdir -p "$bad_hooks_home"
echo '{not valid json' >"$bad_hooks_home/hooks.json"
"$INSTALLER" --source "$PLUGIN" --codex-home "$bad_hooks_home" --skip-plugin >/dev/null 2>&1
check "install refuses malformed hooks.json" "$?" "2"
check "malformed hooks.json refusal writes no agents" "$(test -e "$bad_hooks_home/agents" && echo yes || echo no)" "no"

bad_type_home="$TMP/bad-type-home"
mkdir -p "$bad_type_home"
for bad_case in \
  "non-object root|expected top-level JSON object|[]" \
  "non-object hooks|expected 'hooks' object|{\"hooks\":[]}" \
  "non-list event array|expected 'PreToolUse' array|{\"hooks\":{\"PreToolUse\":\"not-a-list\"}}" \
  "non-dict event group|expected object entries in 'PreToolUse' in|{\"hooks\":{\"PreToolUse\":[\"not-a-dict\"]}}" \
  "non-list group.hooks|expected object entries in 'PreToolUse.hooks'|{\"hooks\":{\"PreToolUse\":[{\"hooks\":{}}]}}" \
  "non-dict group.hooks item|expected object entries in 'PreToolUse.hooks'|{\"hooks\":{\"PreToolUse\":[{\"hooks\":[\"not-a-dict\"]}]}}"; do
  label="${bad_case%%|*}"
  rest="${bad_case#*|}"
  expected_msg="${rest%%|*}"
  payload="${rest#*|}"
  rm -rf "$bad_type_home/agents" "$bad_type_home/.dev-team-codex-manifest.json"
  printf '%s\n' "$payload" >"$bad_type_home/hooks.json"
  "$INSTALLER" --source "$PLUGIN" --codex-home "$bad_type_home" --skip-plugin >/dev/null 2>"$err_file"
  check "install refuses hooks.json $label with exit 2" "$?" "2"
  check "hooks.json $label writes expected error without traceback" \
    "$(grep -Fq "$expected_msg" "$err_file" && ! grep -q 'Traceback' "$err_file" && echo yes || echo no)" "yes"
  check "hooks.json $label refusal writes no agents" "$(test -e "$bad_type_home/agents" && echo yes || echo no)" "no"
done

unmanaged_home="$TMP/unmanaged-home"
mkdir -p "$unmanaged_home"
"$INSTALLER" --uninstall --codex-home "$unmanaged_home" >/dev/null 2>&1
check "uninstall refuses directory without manifest" "$?" "2"

# Dangling symlink hooks.json refused on uninstall too.
dangling_home="$TMP/dangling-home"
"$INSTALLER" --source "$PLUGIN" --codex-home "$dangling_home" --skip-plugin >/dev/null
rm -f "$dangling_home/hooks.json"
ln -s "$TMP/does-not-exist" "$dangling_home/hooks.json"
"$INSTALLER" --uninstall --codex-home "$dangling_home" >/dev/null 2>&1
check "uninstall refuses dangling symlink hooks.json" "$?" "2"

# Default $HOME/.codex resolution when CODEX_HOME is unset and --codex-home is omitted.
"$INSTALLER" --source "$PLUGIN" --skip-plugin >/dev/null
check "default HOME/.codex install exits 0" "$?" "0"
check "default HOME/.codex install writes manifest" "$(test -f "$HOME/.codex/.dev-team-codex-manifest.json" && echo yes || echo no)" "yes"
"$INSTALLER" --uninstall >/dev/null
check "default HOME/.codex uninstall exits 0" "$?" "0"
check "default HOME/.codex uninstall removes manifest" "$(test ! -e "$HOME/.codex/.dev-team-codex-manifest.json" && echo yes || echo no)" "yes"

# Pre-existing empty hooks.json ({}) survives install + uninstall on disk.
empty_hooks_home="$TMP/empty-hooks-home"
mkdir -p "$empty_hooks_home"
echo '{}' >"$empty_hooks_home/hooks.json"
"$INSTALLER" --source "$PLUGIN" --codex-home "$empty_hooks_home" --skip-plugin >/dev/null
check "install over pre-existing empty hooks.json exits 0" "$?" "0"
"$INSTALLER" --uninstall --codex-home "$empty_hooks_home" >/dev/null
check "uninstall after pre-existing empty hooks.json exits 0" "$?" "0"
check "pre-existing empty hooks.json stays on disk after uninstall" "$(test -f "$empty_hooks_home/hooks.json" && echo yes || echo no)" "yes"

# Manifest path-traversal entries are refused on uninstall without touching external files.
traversal_home="$TMP/traversal-home"
mkdir -p "$traversal_home/agents"
echo "keep" >"$traversal_home/victim.txt"
cat >"$traversal_home/.dev-team-codex-manifest.json" <<'EOF'
{"version":1,"agents":["../victim.txt"],"hook_commands":[]}
EOF
"$INSTALLER" --uninstall --codex-home "$traversal_home" >/dev/null 2>&1
check "uninstall refuses manifest path-traversal agent entry" "$?" "2"
check "path-traversal victim file survives untouched" "$(cat "$traversal_home/victim.txt")" "keep"

bad_ver_home="$TMP/bad-ver-home"
mkdir -p "$bad_ver_home"
echo '{"version":"bad","agents":[],"hook_commands":[]}' >"$bad_ver_home/.dev-team-codex-manifest.json"
"$INSTALLER" --uninstall --codex-home "$bad_ver_home" >/dev/null 2>"$err_file"
check "uninstall refuses string manifest version with exit 2" "$?" "2"
check "string manifest version writes clean error without traceback" \
  "$(grep -q 'invalid version' "$err_file" && ! grep -q 'Traceback' "$err_file" && echo yes || echo no)" "yes"

echo '{"version":true,"agents":[],"hook_commands":[]}' >"$bad_ver_home/.dev-team-codex-manifest.json"
"$INSTALLER" --uninstall --codex-home "$bad_ver_home" >/dev/null 2>"$err_file"
check "uninstall refuses boolean manifest version with exit 2" "$?" "2"
check "boolean manifest version writes clean error without traceback" \
  "$(grep -q 'invalid version' "$err_file" && ! grep -q 'Traceback' "$err_file" && echo yes || echo no)" "yes"

PYTHONSAFEPATH=1 "$INSTALLER" --help >/dev/null 2>&1
check "install-codex --help succeeds under PYTHONSAFEPATH=1" "$?" "0"
PYTHONSAFEPATH=1 "$PLUGIN/bin/install-agy" --help >/dev/null 2>&1
check "install-agy --help succeeds under PYTHONSAFEPATH=1" "$?" "0"

# --- Plugin registration with stub codex binary ---
stub_repo="$TMP/stub-repo"
stub_src="$stub_repo/plugins/dev-team"
mkdir -p "$stub_repo/.agents/plugins" "$stub_src/.codex-plugin" "$stub_src/agents" "$stub_src/hooks"
echo '{"name":"ksco92","plugins":[]}' >"$stub_repo/.agents/plugins/marketplace.json"
echo '{"name":"dev-team","version":"0.26.0"}' >"$stub_src/.codex-plugin/plugin.json"
cp "$PLUGIN/agents/implementer.md" "$stub_src/agents/"
cp "$PLUGIN/hooks/codex-hook.sh" "$stub_src/hooks/codex-hook.sh"
chmod +x "$stub_src/hooks/codex-hook.sh"

stub_log="$TMP/stub-codex.log"
stub_codex="$TMP/stub-codex"
cat >"$stub_codex" <<EOF
#!/usr/bin/env bash
printf '%s|%s\n' "\${CODEX_HOME:-}" "\$*" >>"$stub_log"
exit 0
EOF
chmod +x "$stub_codex"

plug_home="$TMP/codex-home-plugin"
"$INSTALLER" --source "$stub_src" --codex-home "$plug_home" --codex-bin "$stub_codex" >/dev/null
check "install with stub codex binary exits 0" "$?" "0"
check "stub codex invoked marketplace add and plugin add with CODEX_HOME" \
  "$(python3 - "$stub_log" "$plug_home" "$stub_repo" <<'PY'
import sys
from pathlib import Path
lines = Path(sys.argv[1]).read_text().splitlines()
home = str(Path(sys.argv[2]))
repo = str(Path(sys.argv[3]).resolve())
ok = (
    len(lines) == 2
    and lines[0] == f"{home}|plugin marketplace add {repo}"
    and lines[1] == f"{home}|plugin add dev-team@ksco92"
)
print("yes" if ok else f"no:{lines}")
PY
)" "yes"

"$INSTALLER" --uninstall --codex-home "$plug_home" --codex-bin "$stub_codex" >/dev/null
check "uninstall with stub codex binary exits 0" "$?" "0"
check "stub codex invoked plugin remove with CODEX_HOME on uninstall" \
  "$(tail -n 1 "$stub_log")" "${plug_home}|plugin remove dev-team@ksco92"

# Failing stub binary stops before writing files.
fail_codex="$TMP/fail-codex"
cat >"$fail_codex" <<'EOF'
#!/usr/bin/env bash
echo "simulated codex failure" >&2
exit 1
EOF
chmod +x "$fail_codex"
fail_plug_home="$TMP/codex-home-fail-plugin"
"$INSTALLER" --source "$stub_src" --codex-home "$fail_plug_home" --codex-bin "$fail_codex" >/dev/null 2>&1
check "install exits 2 when codex plugin command fails" "$?" "2"
check "failed plugin install writes no manifest or agents" \
  "$(test ! -e "$fail_plug_home/.dev-team-codex-manifest.json" && test ! -e "$fail_plug_home/agents" && echo yes || echo no)" "yes"

# CODEX_BIN env resolution path.
env_plug_home="$TMP/codex-home-env-bin"
CODEX_BIN="$stub_codex" "$INSTALLER" --source "$stub_src" --codex-home "$env_plug_home" >/dev/null
check "install resolves stub codex binary via CODEX_BIN env" "$?" "0"
CODEX_BIN="$stub_codex" "$INSTALLER" --uninstall --codex-home "$env_plug_home" >/dev/null
check "uninstall resolves stub codex binary via CODEX_BIN env" "$?" "0"

# Missing or non-executable codex binary guards via --codex-bin, CODEX_BIN, and PATH.
non_exec_codex="$TMP/non-exec-codex"
printf '#!/usr/bin/env bash\nexit 0\n' >"$non_exec_codex"
chmod 0644 "$non_exec_codex"
dir_codex="$TMP/dir-codex"
mkdir -p "$dir_codex"
chmod 0755 "$dir_codex"

"$INSTALLER" --source "$stub_src" --codex-home "$TMP/no-bin-home" --codex-bin "$TMP/missing-codex" >/dev/null 2>"$err_file"
check "install exits 2 when explicit --codex-bin is missing" "$?" "2"
check "missing --codex-bin error names not executable" "$(grep -c 'codex binary is not executable' "$err_file")" "1"

"$INSTALLER" --source "$stub_src" --codex-home "$TMP/nonexec-arg-home" --codex-bin "$non_exec_codex" >/dev/null 2>"$err_file"
check "install exits 2 when explicit --codex-bin is non-executable" "$?" "2"
check "non-executable --codex-bin error names not executable" "$(grep -c 'codex binary is not executable' "$err_file")" "1"

"$INSTALLER" --source "$stub_src" --codex-home "$TMP/dir-arg-home" --codex-bin "$dir_codex" >/dev/null 2>"$err_file"
check "install exits 2 when explicit --codex-bin is a directory" "$?" "2"
check "directory --codex-bin error names not executable" "$(grep -c 'codex binary is not executable' "$err_file")" "1"

CODEX_BIN="$TMP/missing-codex" "$INSTALLER" --source "$stub_src" --codex-home "$TMP/missing-env-home" >/dev/null 2>"$err_file"
check "install exits 2 when CODEX_BIN is missing" "$?" "2"
check "missing CODEX_BIN error names CODEX_BIN" "$(grep -c 'CODEX_BIN is not executable' "$err_file")" "1"

CODEX_BIN="$non_exec_codex" "$INSTALLER" --source "$stub_src" --codex-home "$TMP/nonexec-env-home" >/dev/null 2>"$err_file"
check "install exits 2 when CODEX_BIN is non-executable" "$?" "2"
check "non-executable CODEX_BIN error names CODEX_BIN" "$(grep -c 'CODEX_BIN is not executable' "$err_file")" "1"

CODEX_BIN="$dir_codex" "$INSTALLER" --source "$stub_src" --codex-home "$TMP/dir-env-home" >/dev/null 2>"$err_file"
check "install exits 2 when CODEX_BIN is a directory" "$?" "2"
check "directory CODEX_BIN error names CODEX_BIN" "$(grep -c 'CODEX_BIN is not executable' "$err_file")" "1"

path_bin_dir="$TMP/path-codex-bin"
mkdir -p "$path_bin_dir"
cp "$stub_codex" "$path_bin_dir/codex"
chmod +x "$path_bin_dir/codex"
path_plug_home="$TMP/codex-home-path-bin"
PATH="$path_bin_dir:$PATH" "$INSTALLER" --source "$stub_src" --codex-home "$path_plug_home" >/dev/null
check "install resolves executable codex binary via PATH" "$?" "0"
PATH="$path_bin_dir:$PATH" "$INSTALLER" --uninstall --codex-home "$path_plug_home" >/dev/null
check "uninstall resolves executable codex binary via PATH" "$?" "0"

# Inject absent MACOS_CODEX_BIN so missing-PATH fallback is deterministic across macOS hosts.
missing_path_res="$(python3 - "$INSTALLER" "$stub_src" "$TMP" <<'PY'
import importlib.machinery, importlib.util, io, os, sys
from contextlib import redirect_stderr
from pathlib import Path

installer_path, src_dir, tmp_dir = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("install_codex_mod", installer_path)
spec = importlib.util.spec_from_loader("install_codex_mod", loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)

mod.MACOS_CODEX_BIN = Path(tmp_dir) / "absent-app-codex"
no_codex_dir = Path(tmp_dir) / "nonexec-path-bin"
no_codex_dir.mkdir(exist_ok=True)
(no_codex_dir / "codex").write_text("#!/bin/sh\nexit 0\n")
(no_codex_dir / "codex").chmod(0o644)

orig_path = os.environ.get("PATH", "")
os.environ.pop("CODEX_BIN", None)
os.environ["PATH"] = str(no_codex_dir)
try:
    buf = io.StringIO()
    with redirect_stderr(buf):
        rc = mod.main(["--source", src_dir, "--codex-home", str(Path(tmp_dir) / "no-path-home")])
    err = buf.getvalue()
    print(f"{rc}:{'codex binary not found' in err}")
finally:
    os.environ["PATH"] = orig_path
PY
)"
check "install exits 2 and reports missing codex when PATH and fallback lack executable" "$missing_path_res" "2:True"

# Missing Codex plugin manifests without --skip-plugin exits 2 with actionable hint.
rm -f "$stub_src/.codex-plugin/plugin.json"
"$INSTALLER" --source "$stub_src" --codex-home "$TMP/no-manifest-home" --codex-bin "$stub_codex" >/dev/null 2>"$err_file"
check "install without --skip-plugin exits 2 when Codex manifests absent" "$?" "2"
check "missing manifest error suggests --skip-plugin" "$(grep -c -- '--skip-plugin' "$err_file")" "1"

# --- Optional live Codex CLI verification (isolated CODEX_HOME) ---
live_codex=""
if [[ -n "$ORIG_CODEX_BIN" && -x "$ORIG_CODEX_BIN" ]]; then
  live_codex="$ORIG_CODEX_BIN"
elif command -v codex >/dev/null 2>&1; then
  live_codex="$(command -v codex)"
elif [[ -x "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" ]]; then
  live_codex="/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"
fi

if [[ -n "$live_codex" ]]; then
  live_home="$TMP/codex-home-live"
  "$INSTALLER" --source "$PLUGIN" --codex-home "$live_home" --skip-plugin >/dev/null
  live_prompt="$TMP/live-prompt.json"
  CODEX_HOME="$live_home" "$live_codex" debug prompt-input "hello" >"$live_prompt" 2>/dev/null
  live_rc=$?
  check "live codex debug prompt-input exits 0" "$live_rc" "0"
  if (( live_rc == 0 )); then
    live_ok="$(python3 - "$live_prompt" "$PLUGIN/agents" <<'PY'
import json, sys
from pathlib import Path
data = json.load(open(sys.argv[1]))
spawn_blob = "".join(json.dumps(item) for item in data if "spawn_agent" in json.dumps(item))
expected = [p.stem for p in sorted(Path(sys.argv[2]).glob("*.md"))]
missing = [name for name in expected if f"{name}: {{" not in spawn_blob]
print("ok" if not missing else f"missing:{','.join(missing)}")
PY
)"
    check "live codex debug prompt-input loads all generated agents under spawn_agent" "$live_ok" "ok"
  fi
fi

echo "$pass passed, $fail failed"
(( fail == 0 ))
