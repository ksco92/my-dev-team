#!/usr/bin/env bash
# _config-home.sh — resolve user-tier DEV_PROCESS.md and gate-ledger paths.

# Print user-tier DEV_PROCESS.md candidates, one per line, in lookup order.
dev_team_process_candidates() {
  if [[ -n "${DEV_TEAM_HOME:-}" ]]; then
    printf '%s\n' "$DEV_TEAM_HOME/DEV_PROCESS.md"
  else
    printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/DEV_PROCESS.md" "$HOME/.claude/DEV_PROCESS.md"
  fi
}

# Print canonical ledger root on line 1 and optional legacy read-fallback root (or empty) on line 2.
dev_team_ledger_roots() {
  if [[ -n "${GATE_LEDGER_ROOT:-}" ]]; then
    printf '%s\n\n' "$GATE_LEDGER_ROOT"
  elif [[ -n "${DEV_TEAM_HOME:-}" ]]; then
    printf '%s\n\n' "$DEV_TEAM_HOME/gate-ledger"
  else
    printf '%s\n%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/gate-ledger" "$HOME/.claude/gate-ledger"
  fi
}
