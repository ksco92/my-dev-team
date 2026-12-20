#!/usr/bin/env bash
# codex-hook.sh — Codex lifecycle-hook protocol adapter for dev-team hooks.
#
# Usage:
#   codex-hook.sh merge-gate
#   codex-hook.sh attribution-guard
#   codex-hook.sh verdict-guard
#   codex-hook.sh session-context <policy|process|models> [args...]
set -uo pipefail

ROOT="${PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export CLAUDE_PLUGIN_ROOT="$ROOT"

TMP_IN=""
TMP_OUT=""
TMP_ERR=""
trap 'rm -f "$TMP_IN" "$TMP_OUT" "$TMP_ERR"' EXIT

target="${1:-}"
shift || true

fail_pre_tool_use() {
  printf '%s\n' "$1" >&2
  exit 2
}

run_pre_tool_use() {
  local script="$ROOT/hooks/${1}.sh"
  command -v jq >/dev/null 2>&1 || fail_pre_tool_use "codex-hook: jq is required to run ${1}."
  [[ -x "$script" ]] || fail_pre_tool_use "codex-hook: hook script not executable: $script"

  TMP_IN="$(mktemp)" || fail_pre_tool_use "codex-hook: failed to create temporary input file."
  TMP_OUT="$(mktemp)" || fail_pre_tool_use "codex-hook: failed to create temporary output file."
  TMP_ERR="$(mktemp)" || fail_pre_tool_use "codex-hook: failed to create temporary error file."

  cat >"$TMP_IN" || fail_pre_tool_use "codex-hook: failed to read PreToolUse payload."
  if [[ ! -s "$TMP_IN" ]] || ! jq -e 'type == "object"' "$TMP_IN" >/dev/null 2>&1; then
    fail_pre_tool_use "codex-hook: invalid or empty JSON payload on PreToolUse."
  fi
  if ! jq -e '(.tool_input == null) or ((.tool_input | type) == "object" and ((.tool_input.command == null) or ((.tool_input.command | type) == "string")))' "$TMP_IN" >/dev/null 2>&1; then
    fail_pre_tool_use "codex-hook: unexpected non-string tool_input.command on PreToolUse."
  fi
  if jq -e '(.tool_input.command // "") == ""' "$TMP_IN" >/dev/null 2>&1; then
    exit 0
  fi

  local rc=0 reason
  "$script" <"$TMP_IN" >"$TMP_OUT" 2>"$TMP_ERR" || rc=$?
  if (( rc == 0 )); then
    exit 0
  fi

  reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' "$TMP_OUT" 2>/dev/null || true)"
  [[ -n "$reason" ]] || reason="$(cat "$TMP_ERR")"
  [[ -n "$reason" ]] || reason="$(cat "$TMP_OUT")"
  [[ -n "$reason" ]] || reason="codex-hook: blocked by ${1}"
  fail_pre_tool_use "$reason"
}

run_subagent_stop() {
  local script="$ROOT/hooks/verdict-guard.sh"
  if ! command -v jq >/dev/null 2>&1 || [[ ! -x "$script" ]]; then
    exit 0
  fi
  exec "$script"
}

run_session_start() {
  local block="${1:-}"
  local script="$ROOT/hooks/session-context.sh"
  [[ -x "$script" ]] || exit 0

  local text
  text="$("$script" "$@" 2>/dev/null || true)"
  if [[ "$block" == "policy" && -n "$text" ]]; then
    text="Plugin root (\`\${CLAUDE_PLUGIN_ROOT}\`): \`$ROOT\`

$text"
  fi
  [[ -n "$text" ]] && printf '%s\n' "$text"
  exit 0
}

case "$target" in
  merge-gate|attribution-guard)
    run_pre_tool_use "$target"
    ;;
  verdict-guard)
    run_subagent_stop
    ;;
  session-context)
    run_session_start "$@"
    ;;
  *)
    echo "codex-hook: unknown target '$target' (expected merge-gate|attribution-guard|verdict-guard|session-context)" >&2
    exit 2
    ;;
esac
