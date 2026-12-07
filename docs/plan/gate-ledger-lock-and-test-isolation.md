---
difficulty: low
priority: p2
status: done
---

## Context

Two reliability bugs surfaced during recent runs:

1. `plugins/dev-team/bin/gate-ledger` used a `mkdir` + `sleep 0.05` + `kill -0` polling lock loop
   whose stale-lock reclamation had a TOCTOU race and dropped concurrent gate records on Ubuntu CI
   (`gate-ledger.test.sh`'s 5-way concurrency test flaked repeatedly).
2. Four bash test scripts (`merge-gate.test.sh`, `lesson-lint.test.sh`, `agy-adapter.test.sh`, and
   `pi-adapter.test.sh`) ran `git commit` on temporary test repositories without isolating
   `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_SYSTEM`, causing failures when a developer's ambient
   `~/.gitconfig` enables `commit.gpgsign = true` without GPG agent access.

## Requirements

- [ ] Replace the `mkdir` + `kill -0` polling lock in `plugins/dev-team/bin/gate-ledger` with
      kernel-enforced advisory locking (`fcntl.flock` via `python3`, already a repo dependency in
      `CLAUDE.md`) inside a shared `run_locked_ledger_op` helper used by `cmd_record` and
      `cmd_reset`:
  - Serialize ledger updates, history appends, and resets under `fcntl.flock(fd, LOCK_EX)` on
    `${path}.flock` (kernel-released automatically on exit or `SIGKILL`), writing ledger JSON
    atomically via temp file + `os.replace`.
  - Clean up pre-existing legacy stale `${path}.lock` directories inside the flock when `pid` is
    absent, non-numeric, or dead (preserving directories held by a live PID and never following
    symlinks).
  - Preserve `gate-ledger`'s existing CLI interface, exit codes, JSON format, and history format.
- [ ] Strengthen `plugins/dev-team/tests/gate-ledger.test.sh` to cover:
  - Multiple rounds of 5-way concurrent `gate-ledger record` calls preserving all 5 gates.
  - 5-way concurrent `gate-ledger record` calls with a pre-existing stale legacy `.lock` directory
    preserving all 5 gates and removing the stale directory.
  - `reset` preserving a legacy `.lock` directory held by a live PID.
- [ ] Export `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null` near the top of
      `plugins/dev-team/tests/merge-gate.test.sh`, `plugins/dev-team/tests/lesson-lint.test.sh`,
      `plugins/dev-team/tests/agy-adapter.test.sh`, and `plugins/dev-team/tests/pi-adapter.test.sh`
      so test fixture commits never read ambient git config.
- [ ] Bump `version` from `0.22.1` to `0.22.2` across `plugins/dev-team/.claude-plugin/plugin.json`,
      root `package.json`, and `README.md` (`Status (December 2026): active development (v0.22.2)`).
- [ ] Commit `docs/plan/gate-ledger-lock-and-test-isolation.md` with `status: done`.

## Acceptance Criteria

- [ ] `bash plugins/dev-team/tests/gate-ledger.test.sh` passes consistently across repeated local
      stress runs and on Ubuntu CI `validate`.
- [ ] `bash plugins/dev-team/tests/merge-gate.test.sh`, `lesson-lint.test.sh`,
      `agy-adapter.test.sh`, and `pi-adapter.test.sh` all pass even when `HOME` points to a
      `.gitconfig` with `commit.gpgsign = true` and no GPG binary/agent.
- [ ] All `CLAUDE.md` checks pass (`shellcheck` via CI, `claude plugin validate --strict` on both
      manifests, `prettier@3.6.2 --check`, `lesson-lint`, `preflight-scan --scope=full` and
      `--scope=diff`, and all `*.test.sh`).

## Implementation Plan

1. Replace `acquire_lock` / `release_lock` in `plugins/dev-team/bin/gate-ledger` with
   `run_locked_ledger_op` using `python3` `fcntl.flock` for `cmd_record` and `cmd_reset`.
2. Add concurrency, stale legacy `.lock`, and live-PID legacy `.lock` tests to
   `plugins/dev-team/tests/gate-ledger.test.sh`.
3. Export `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null` in `merge-gate.test.sh`,
   `lesson-lint.test.sh`, `agy-adapter.test.sh`, and `pi-adapter.test.sh`.
4. Bump `version` to `0.22.2` in `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`, and
   `README.md`, and commit `docs/plan/gate-ledger-lock-and-test-isolation.md` with `status: done`.
5. Run all local checks and verify CI `validate` passes on Ubuntu.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Rewriting `gate-ledger`'s CLI subcommands (`check`, `show`, `stats`) in Python or changing its CLI
  interface or ledger JSON schema.
