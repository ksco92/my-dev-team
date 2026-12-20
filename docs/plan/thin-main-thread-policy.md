---
difficulty: low
priority: p2
status: done
---

# Add Thin-Main-Thread Context Rule to Harness Policy

## Context

`plugins/dev-team/context/policy.md` loads into every session across all four harnesses, while
`skills/deep-research/SKILL.md` only loads when invoked. Adding a concise session-wide rule keeps
main-thread contexts short by delegating decomposable exploration to parallel `researcher` workers
and checkpointing durable facts to disk before auto-compaction.

## Requirements

- [x] Add a `**Main-thread context.**` paragraph to `plugins/dev-team/context/policy.md` under
      `## Agentic dev workflow & merge policy` (immediately after `**Tiered delegation.**` and
      before `**Model policy.**`) delegating decomposable exploration to parallel read-only
      `researcher` workers and flushing durable facts before auto-compaction (pointing to
      `skills/deep-research/SKILL.md`).
- [x] Keep line 3's `${CLAUDE_PLUGIN_ROOT}/context/` intact and replace the four redundant
      `${CLAUDE_PLUGIN_ROOT}/` prefixes later in `plugins/dev-team/context/policy.md`
      (`hooks/merge-gate.sh`, `bin/gate-ledger`, `context/dev-process-contract.md`, and
      `hooks/attribution-guard.sh`) with plugin-root-relative paths so the expanded
      `session-context.sh policy` block stays `<= 9,500` characters under the 120-character plugin
      root test (`dev-process.test.sh`).
- [x] Bump patch version from `0.34.0` to `0.34.1` in `package.json`,
      `plugins/dev-team/.claude-plugin/plugin.json`, `plugins/dev-team/.codex-plugin/plugin.json`,
      and `README.md` status line (`v0.34.1`), keeping the one-line description unchanged.

## Acceptance Criteria

- [x] All requirements verifiable from the diff and checks
      (`wc -c plugins/dev-team/context/policy.md` `< 9500`, and `session-context.sh policy` under
      the 120-char root `<= 9500`).
- [x] All non-eval checks in `AGENTS.md` pass (`claude plugin validate --strict` on both manifests,
      `shellcheck`, `python3 -m py_compile`, `prettier@3.6.2 --check`, all 11 test scripts,
      `lesson-lint`) plus `plugins/dev-team/bin/preflight-scan --scope=diff --base origin/main`.
- [x] Zero em-dashes added in touched Markdown files; `README.md` stays `<= 250` lines.

## Implementation Plan

1. Edit `plugins/dev-team/context/policy.md` to add the `**Main-thread context.**` paragraph between
   `**Tiered delegation.**` and `**Model policy.**` and replace the four redundant
   `${CLAUDE_PLUGIN_ROOT}/` prefixes with plugin-root-relative paths, formatted with
   `prettier@3.6.2 --write`.
2. Bump `0.34.0` -> `0.34.1` in `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`,
   `plugins/dev-team/.codex-plugin/plugin.json`, and `README.md`.
3. Commit `docs/plan/thin-main-thread-policy.md` with `status: done`, run all checks, push, and open
   the PR.

## Dependencies

- Blocked by: deep-research-skill-and-blackboard (merged in PR #101) · Blocks: none

## Out of Scope

- Duplicating `skills/deep-research/SKILL.md` blackboard filenames, compaction token thresholds, or
  harness delegation syntax inside `policy.md`.
- Editing repo-local `AGENTS.md`.
