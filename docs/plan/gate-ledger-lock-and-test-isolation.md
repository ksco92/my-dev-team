---
difficulty: low
priority: p2
status: done
---

## Context

Two reliability bugs surfaced during recent runs:

1. `plugins/dev-team/bin/gate-ledger` has a TOCTOU race in `acquire_lock`: when waiter A reads a
   holder's PID from `$lockdir/pid`, the holder releases `$lockdir` and exits, and waiter B acquires
   `$lockdir`, waiter A observes `! kill -0 "$holder"` on the already-exited PID and unconditionally
   calls `release_lock "$lockdir"`, deleting waiter B's live lock and allowing a concurrent write to
   drop one gate entry (`gate-ledger.test.sh`'s 5-way concurrency test flaked on Ubuntu CI).
2. Four bash test scripts (`merge-gate.test.sh`, `lesson-lint.test.sh`, `agy-adapter.test.sh`, and
   `pi-adapter.test.sh`) run `git commit` on temporary test repositories without isolating
   `GIT_CONFIG_GLOBAL` and `GIT_CONFIG_SYSTEM`, causing failures when a developer's ambient
   `~/.gitconfig` enables `commit.gpgsign = true` without GPG agent access.

## Requirements

- [ ] Fix the stale-lock reclamation race in `plugins/dev-team/bin/gate-ledger`:
  - Add `reclaim_stale_lock "$lockdir" "$expected_pid"` that serializes reclamation with an
    auxiliary `${lockdir}.reclaim` directory (with dead-PID cleanup on `${lockdir}.reclaim/pid`),
    re-reads `$lockdir/pid` inside the guard, removes `$lockdir` only when `cur == expected_pid` and
    `! kill -0 "$cur"`, removes `${lockdir}.reclaim`, and returns `0` only when `$lockdir` was
    actually reclaimed.
  - Call `reclaim_stale_lock` from `acquire_lock` (falling through to `attempts` + `sleep 0.05` when
    reclamation did not remove `$lockdir`) and from `cmd_reset` for numeric dead PIDs (still
    cleaning up empty/corrupt lock directories).
- [ ] Strengthen `plugins/dev-team/tests/gate-ledger.test.sh` to cover:
  - Multiple rounds of 5-way concurrent `gate-ledger record` calls preserving all 5 gates.
  - 5-way concurrent `gate-ledger record` calls racing to reclaim a pre-existing stale lock
    directory held by a dead PID (`999999`), preserving all 5 gates.
  - Stale `${lockdir}.reclaim` directory held by a dead PID does not block reclamation.
- [ ] Export `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null` near the top of
      `plugins/dev-team/tests/merge-gate.test.sh`, `plugins/dev-team/tests/lesson-lint.test.sh`,
      `plugins/dev-team/tests/agy-adapter.test.sh`, and `plugins/dev-team/tests/pi-adapter.test.sh`
      so test fixture commits never read ambient git config.
- [ ] Bump `version` from `0.22.1` to `0.22.2` across `plugins/dev-team/.claude-plugin/plugin.json`,
      root `package.json`, and `README.md` (`Status (December 2026): active development (v0.22.2)`).
- [ ] Commit `docs/plan/gate-ledger-lock-and-test-isolation.md` with `status: done`.

## Acceptance Criteria

- [ ] `bash plugins/dev-team/tests/gate-ledger.test.sh` passes consistently across repeated runs
      (including the new concurrent stale-lock reclaim and repeated 5-way concurrency checks).
- [ ] `bash plugins/dev-team/tests/merge-gate.test.sh`, `lesson-lint.test.sh`,
      `agy-adapter.test.sh`, and `pi-adapter.test.sh` all pass even when `HOME` points to a
      `.gitconfig` with `commit.gpgsign = true` and no GPG binary/agent.
- [ ] All `CLAUDE.md` checks pass (`shellcheck` via CI, `claude plugin validate --strict` on both
      manifests, `prettier@3.6.2 --check`, `lesson-lint`, `preflight-scan --scope=full` and
      `--scope=diff`, and all `*.test.sh`).

## Implementation Plan

1. Add `reclaim_stale_lock` to `plugins/dev-team/bin/gate-ledger` and wire it into `acquire_lock`
   and `cmd_reset`.
2. Add concurrency and stale-reclaim regression tests to
   `plugins/dev-team/tests/gate-ledger.test.sh`.
3. Export `GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null` in `merge-gate.test.sh`,
   `lesson-lint.test.sh`, `agy-adapter.test.sh`, and `pi-adapter.test.sh`.
4. Bump `version` to `0.22.2` in `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`, and
   `README.md`, and mark `docs/plan/gate-ledger-lock-and-test-isolation.md` `status: done`.
5. Run all local validation checks and stress-test `gate-ledger.test.sh`.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Rewriting `gate-ledger` in Python or changing its CLI interface or ledger JSON schema.
