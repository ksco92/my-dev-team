---
difficulty: high
priority: p1
status: done
---

## Context

Whole-ledger head wipes on every fix commit and merge-blocking subjective style nits create
unnecessary review-loop churn without proportional defect-catching value. This change mechanizes
fail-closed path-aware verdict carry (`gate-ledger carry`) with cumulative `reviewed_head` tracking
and formalizes a deterministic-vs-subjective `NITS` boundary in `reviewer-baseline.md` and related
prompts/docs. Tracks GitHub issue #111.

## Requirements

- [x] `plugins/dev-team/bin/gate-ledger` implements
      `carry <repo-key> <id> <old-head> <new-head> --repo-dir <dir> [--base <ref>]` under
      `fcntl.flock` with fail-closed path classification (`REBASE_IDENTICAL`, `PURE_DOCS`,
      `TESTS_ONLY`, `CODE_OR_CONFIG`) and cumulative `reviewed_head -> <new-head>` delta checking
      (per-path evaluation so consecutive `TESTS_ONLY` + `PURE_DOCS` carries work for gates that
      allow both while any `CODE_OR_CONFIG` path invalidates all five gates).
- [x] `plugins/dev-team/bin/gate-ledger` stores `reviewed_head` on every `record` entry (defaulting
      to `head`, and `carried: false` in `.history.jsonl`) and `carried_from` / `carry_reason` on
      carried entries (with `carried: true`, `reviewed_head`, `carry_reason` in `.history.jsonl`);
      `gate-ledger stats` reports fresh vs. carried counts (treating legacy rows without `carried`
      as fresh).
- [x] `plugins/dev-team/bin/gate-ledger` rejects carrying any gate whose prior entry is not `PASS`
      with `findings == 0`, rejects unknown/invalid SHAs or head mismatch against `<old-head>`, and
      fails closed on any path outside strict allowlists (explicitly excluding `DEV_PROCESS.md`,
      `CLAUDE.md`, `AGENTS.md`, `**/SKILL.md`, `skills/**`, `**/skills/**`, `agents/**`,
      `**/agents/**`, `context/**`, `**/context/**`, `hooks/**`, `**/hooks/**`, and `.github/**`
      from `PURE_DOCS`; optional `doc_paths:` frontmatter only narrows within non-control-plane
      docs). Calling `gate-ledger record` directly at a new head without `carry` retains its
      existing wipe-all-gates behavior.
- [x] `plugins/dev-team/context/dev-process-contract.md` documents the `Carry ledger` operation and
      optional `doc_paths:` frontmatter key under `## Format` / `## Gates and ledger`.
- [x] `plugins/dev-team/context/reviewer-baseline.md` adds the `NITS` heading and strict
      non-downgrade list (wrong behavior, security, failed AC, false docs, quoted rules, objective
      AI-tells cannot be moved to `NITS`), adds `Proposed linter rule:` guidance, and updates the
      style/register bullet to distinguish quoted-rule violations (blocking) from subjective `NITS`
      (non-blocking).
- [x] `plugins/dev-team/context/policy.md`, `plugins/dev-team/skills/tpm/SKILL.md` (5.1/5.2),
      `plugins/dev-team/context/tpm/gates.md`, and all five reviewer agent files
      (`plugins/dev-team/agents/*-reviewer.md`) are updated to:
  - Use `gate-ledger carry` after fix commits and rebases instead of manual prose carry proofs,
    re-running only invalidated gates.
  - Apply the `NITS` non-blocking rule and piggyback rule (never open a standalone fix round for
    `NITS` alone).
- [x] `docs/reference/hooks-and-ledger.md` and `README.md` document `gate-ledger carry`, the path
      invalidation matrix, and the `NITS` boundary.

## Acceptance Criteria

- [x] All requirements verifiable from the files above and all `AGENTS.md` local checks pass.
- [x] `plugins/dev-team/tests/gate-ledger.test.sh` covers:
  - `PURE_DOCS` change (`README.md`) carries `pr-reviewer`, `code-health`, `security-review` and
    invalidates `readme-writer`, `oss-reviewer`.
  - Control-plane `.md` and workflow changes (`DEV_PROCESS.md`, `CLAUDE.md`, `AGENTS.md`,
    `skills/tpm/SKILL.md`, `plugins/dev-team/skills/tpm/SKILL.md`, `.github/workflows/ci.yml`) are
    classified as `CODE_OR_CONFIG` and invalidate all five gates.
  - `TESTS_ONLY` change carries `security-review` and `readme-writer` and invalidates `pr-reviewer`,
    `code-health`, `oss-reviewer`.
  - `REBASE_IDENTICAL` onto a clean base carries all five gates; rebase onto a base that added a
    `.github/workflows/*.yml` file (or modified `DEV_PROCESS.md`) invalidates all five gates.
  - Chained carry tests: `head1 -> head2 [TESTS_ONLY] -> head3 [PURE_DOCS]` keeps `security-review`
    carried while invalidating `readme-writer`, AND `head1 -> head2 [TESTS_ONLY] -> head3 [CODE]`
    checks `reviewed_head (head1) -> head3` and invalidates all gates (no transitive bypass).
  - Optional `doc_paths:` frontmatter narrows `PURE_DOCS` and cannot widen to control-plane files.
  - Prior `FAIL` or `findings > 0` entry is never carried; invalid SHAs or wrong `<old-head>` fail
    closed.
  - Calling `gate-ledger record` directly at a new head without `carry` still resets all other
    gates.
  - `gate-ledger check` at `<new-head>` passes once only invalidated gates are re-recorded as `PASS`
    with 0 findings.
  - `gate-ledger stats` accurately reports fresh vs. carried counts from `.history.jsonl` (including
    legacy entries without `carried`).
- [x] `plugins/dev-team/tests/merge-gate.test.sh` confirms a PR with carried + re-recorded `PASS`
      verdicts at `<new-head>` passes `merge-gate.sh`, while missing any invalidated gate is denied.
- [x] `lesson-lint`, `shellcheck`, `prettier --check`, `claude plugin validate`,
      `preflight-scan --scope=full`, and all test suites pass.
- [x] `policy.md` stays under the 9,500-char soft budget (10,000-char SessionStart limit).
- [x] Plugin version bumped together in `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, and `README.md` (minor bump on
      0.y: `0.36.0`).

## Implementation Plan

1. Add `reviewed_head` tracking and the `carry` subcommand + fail-closed git path classifier to
   `plugins/dev-team/bin/gate-ledger`, and update `cmd_stats` for fresh vs. carried counts.
2. Add comprehensive unit, tamper, and transitive-bypass tests in
   `plugins/dev-team/tests/gate-ledger.test.sh` and `plugins/dev-team/tests/merge-gate.test.sh`.
3. Update `context/reviewer-baseline.md`, `context/policy.md`, and the five reviewer agent
   definitions (`agents/*-reviewer.md`) with the `NITS` heading and non-downgrade boundary.
4. Update `skills/tpm/SKILL.md`, `context/tpm/gates.md`, and `context/dev-process-contract.md` to
   use `gate-ledger carry` and the `NITS` piggyback rule.
5. Update `docs/reference/hooks-and-ledger.md` and `README.md`, run all `AGENTS.md` checks +
   `lesson-lint` + `preflight-scan --scope=full`, and bump plugin version.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- AST-level or symbol-level call-graph dependency tracking for partial code invalidation (any
  production source change stays fail-closed and re-runs all five gates).
- Automatic linter-rule generation from `Proposed linter rule:` bullets.
