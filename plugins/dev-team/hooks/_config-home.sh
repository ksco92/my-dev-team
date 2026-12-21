#!/usr/bin/env bash
# _config-home.sh — resolve user-tier DEV_PROCESS.md and gate-ledger paths.

# Print user-tier DEV_PROCESS.md candidates, one per line, in lookup order.
# Non-absolute overrides are ignored per the XDG Base Directory Specification.
dev_team_process_candidates() {
  if [[ "${DEV_TEAM_HOME:-}" == /* ]]; then
    printf '%s\n' "$DEV_TEAM_HOME/DEV_PROCESS.md"
  else
    local xdg="$HOME/.config"
    if [[ "${XDG_CONFIG_HOME:-}" == /* ]]; then
      xdg="$XDG_CONFIG_HOME"
    fi
    printf '%s\n' "$xdg/dev-team/DEV_PROCESS.md" "$HOME/.claude/DEV_PROCESS.md"
  fi
}

# Print canonical ledger root on line 1 and optional legacy fallback root (or empty) on line 2.
dev_team_ledger_roots() {
  if [[ "${GATE_LEDGER_ROOT:-}" == /* ]]; then
    printf '%s\n\n' "$GATE_LEDGER_ROOT"
  elif [[ "${DEV_TEAM_HOME:-}" == /* ]]; then
    printf '%s\n\n' "$DEV_TEAM_HOME/gate-ledger"
  else
    local xdg="$HOME/.config"
    if [[ "${XDG_CONFIG_HOME:-}" == /* ]]; then
      xdg="$XDG_CONFIG_HOME"
    fi
    printf '%s\n%s\n' "$xdg/dev-team/gate-ledger" "$HOME/.claude/gate-ledger"
  fi
}
