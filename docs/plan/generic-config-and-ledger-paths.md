---
difficulty: medium
priority: p1
status: done
---

## Context

Global `dev-team` runtime paths (`DEV_PROCESS.md`, `gate-ledger`, `.bypass`) currently hardcode
`~/.claude/`, tying non-Claude harnesses (Codex, Antigravity, Pi) to a Claude-specific home
directory. Move default global config and state paths to
`${DEV_TEAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-team}` (`~/.config/dev-team/` by default)
with legacy fallback to `~/.claude/` when explicit override env vars are unset or empty (reads fall
back and `gate-ledger reset` also clears legacy `<id>.json`) so existing installations keep working
seamlessly.

## Requirements

### 1. `DEV_PROCESS.md` lookup (`plugins/dev-team/bin/dev-process` & `plugins/dev-team/pi/dev-team.ts`)

- [x] In `plugins/dev-team/bin/dev-process`, resolve the user-level `DEV_PROCESS.md` candidate(s) in
      this order after `<repo>/DEV_PROCESS.md` (and before the built-in default): 1. If
      `DEV_TEAM_HOME` is set and non-empty: `$DEV_TEAM_HOME/DEV_PROCESS.md` only (do NOT fall back
      to `~/.claude/DEV_PROCESS.md`). 2. Otherwise:
      `${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/DEV_PROCESS.md`, then legacy
      `$HOME/.claude/DEV_PROCESS.md`. This applies uniformly to `path`, `show`, `get`, `models`,
      `models-path`, and `model`. Update the header comment in `bin/dev-process`.
- [x] In `plugins/dev-team/pi/dev-team.ts`, update the home-tier `DEV_PROCESS.md` lookup in
      `resolveGateAuthoritative` (currently hardcoded to `~/.claude/DEV_PROCESS.md`) to use the same
      precedence (`DEV_TEAM_HOME` -> `XDG_CONFIG_HOME/dev-team` -> `~/.config/dev-team`, with legacy
      `~/.claude/DEV_PROCESS.md` fallback only when `DEV_TEAM_HOME` is unset/empty).

### 2. Gate ledger & bypass (`plugins/dev-team/bin/gate-ledger`, `plugins/dev-team/hooks/merge-gate.sh`, & `plugins/dev-team/hooks/_config-home.sh`)

- [x] Share Bash path resolution via `plugins/dev-team/hooks/_config-home.sh`, sourced by
      `bin/dev-process`, `bin/gate-ledger`, and `hooks/merge-gate.sh`.
- [x] In `plugins/dev-team/bin/gate-ledger`: - Precedence for `LEDGER_ROOT`: 1. `GATE_LEDGER_ROOT`
      (if set and non-empty) -> no legacy fallback. 2. `DEV_TEAM_HOME` (if set and non-empty) ->
      `$DEV_TEAM_HOME/gate-ledger`, no legacy fallback. 3. Otherwise ->
      `${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/gate-ledger`, with legacy fallback to
      `$HOME/.claude/gate-ledger` (reads fall back and `reset` also clears legacy `<id>.json`). -
      `record` always targets `$LEDGER_ROOT` (the canonical root). - `reset` unlinks canonical
      `<id>.json` under lock and, when legacy fallback is active and a distinct legacy `<id>.json`
      exists, unlinks the legacy `<id>.json` under lock too (preserving `.history.jsonl` for
      `stats`) so `reset` cannot resurrect a shadowed legacy PASS. - `check` and `show` look up
      `$LEDGER_ROOT` first; when legacy fallback is active and the file is absent in `$LEDGER_ROOT`
      but exists in `$HOME/.claude/gate-ledger`, read the legacy file. - `stats` reads
      `.history.jsonl` from deduplicated (by inode) roots: `$LEDGER_ROOT` and
      `$HOME/.claude/gate-ledger` when legacy fallback is active and that directory exists.
- [x] In `plugins/dev-team/hooks/merge-gate.sh`: - Resolve bypass path using the same precedence: 1.
      If `GATE_LEDGER_ROOT` is set and non-empty: check `$GATE_LEDGER_ROOT/.bypass` only. 2. Else if
      `DEV_TEAM_HOME` is set and non-empty: check `$DEV_TEAM_HOME/gate-ledger/.bypass` only. 3.
      Else: check `${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/gate-ledger/.bypass` and legacy
      `$HOME/.claude/gate-ledger/.bypass`. - Do NOT export a defaulted `GATE_LEDGER_ROOT` before
      invoking `$LEDGER`, so `gate-ledger` preserves legacy fallback when the caller did not set
      `GATE_LEDGER_ROOT`. - Update the header comment in `merge-gate.sh`.
- [x] Update default user-tier paths in `README.md`,
      `plugins/dev-team/context/dev-process-contract.md`, `plugins/dev-team/context/policy.md`,
      `plugins/dev-team/context/dev-process.default.md`,
      `plugins/dev-team/templates/DEV_PROCESS.md`, and `docs/examples/*.md`.

### 3. `lesson-lint` path allowlist (`plugins/dev-team/bin/lesson-lint`)

- [x] Allow `~/.config/dev-team/(DEV_PROCESS\.md|gate-ledger|lesson-outbox\.md)` alongside the
      existing `~/.claude/(DEV_PROCESS\.md|gate-ledger|settings\.json|projects)` allowlist so
      generic global paths pass `lesson-lint`, while non-allowlisted `~/.claude/` paths continue to
      fail with `claude-path`.

### 4. Tests, version bump, and ticket closure

- [x] Add focused tests in `dev-process.test.sh`, `gate-ledger.test.sh`, `merge-gate.test.sh`,
      `pi-adapter.test.sh`, and `lesson-lint.test.sh` covering: - Default `~/.config/dev-team/` path
      resolution. - `XDG_CONFIG_HOME` override and `DEV_TEAM_HOME` override (verifying
      `DEV_TEAM_HOME` isolates from legacy `~/.claude/`). - Legacy `~/.claude/` fallback for
      `dev-process` (`path` & `models`), `dev-team.ts`, `gate-ledger` (`check`, `show`, `stats`),
      and `merge-gate.sh` (`.bypass` & ledger check). - Precedence when both `~/.config/dev-team/`
      and `~/.claude/` exist (generic wins). - `lesson-lint` accepting `~/.config/dev-team/` paths
      while still rejecting non-allowlisted `~/.claude/` paths.
- [x] Bump version `0.29.1` -> `0.30.0` (minor: new default global config/ledger root with legacy
      fallback) across all 4 version files (`plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, `README.md` status line).
- [x] Commit this ticket (`docs/plan/generic-config-and-ledger-paths.md`) with `status: done`.
- [x] Run all local non-eval checks (`claude plugin validate`, `shellcheck`, `py_compile`,
      `prettier@3.6.2 --check`, `lesson-lint`, `preflight-scan`, and all 11 Bash test suites).
