---
difficulty: high
priority: p1
status: done
---

## Context

Today `my-dev-team` has only two speeds: branch-scoped Experiment mode (which skips tickets, PRs,
gates, tests, and lint and never touches `main`) and the full production pipeline (all five review
gates, 95%+ coverage, and full PR/ticket ceremony). Adding an explicit `profile:` frontmatter key
(`spike`, `mvp`, `shipped`) in `DEV_PROCESS.md` lets each repository declare its maturity stage once
while preserving fail-closed security invariants. Tracks GitHub issue #110.

## Requirements

- [x] `plugins/dev-team/context/dev-process-contract.md` documents the optional `profile`
      frontmatter key (`spike`, `mvp`, `shipped`, default `shipped`), precedence with `gates:` and
      `GATE_LEDGER_GATES`, anti-tamper resolution from `main`/`master`, and graduation criteria.
- [x] `plugins/dev-team/context/dev-process.default.md` and
      `plugins/dev-team/templates/DEV_PROCESS.md` document `profile` in frontmatter
      comments/examples while keeping default behavior as `shipped`.
- [x] `plugins/dev-team/bin/dev-process` adds:
  - `dev-process profile [--repo <dir>]`: prints resolved `profile` (`shipped` when absent; exits 2
    on empty or invalid value).
  - `dev-process gates [--repo <dir>]`: prints the effective gate list (one per line) applying
    precedence `GATE_LEDGER_GATES > gates: > profile:`; prints `NONE` when `profile: spike` has no
    explicit gate override; exits 2 on invalid profile, unknown gate, empty `GATE_LEDGER_GATES`, or
    empty explicit `gates:`.
- [x] `plugins/dev-team/bin/gate-ledger` delegates roster resolution in `resolve_required_gates` to
      `dev-process gates`:
  - `spike` with no explicit override passes `gate-ledger check` with exit 0 and stdout
    `profile=spike: no review gates required`.
  - Empty explicit `gates:` or empty `GATE_LEDGER_GATES` continues to fail closed with exit 2.
  - `mvp` checks only `pr-reviewer` and `security-review` (unless `gates:` overrides).
  - `gate-ledger record` accepts optional `--repo-dir <dir>` (keeping 7 positional args
    backward-compatible) and stores resolved `profile` in the ledger and `.history.jsonl` entry when
    available.
- [x] `plugins/dev-team/hooks/merge-gate.sh` resolves `profile:` exclusively from `origin/main` or
      `origin/master` (`gh pr merge` / `gh api`) or committed `main`/`master` (`HEAD:DEV_PROCESS.md`
      on local `git merge`, never an unmerged PR branch or uncommitted edit), logs a clear stderr
      notice when `profile=spike` skips ledger checks, and continues enforcing all forbidden
      push/merge rules and CI checks.
- [x] `plugins/dev-team/hooks/session-context.sh` (`process` block) prints a compact one-line header
      showing the active profile and resolved gate roster so every session sees it immediately.
- [x] `plugins/dev-team/skills/tpm/SKILL.md`, `plugins/dev-team/context/policy.md`,
      `plugins/dev-team/context/reviewer-baseline.md`, `plugins/dev-team/agents/implementer.md`,
      `plugins/dev-team/agents/pr-reviewer.md`, and `plugins/dev-team/agents/security-reviewer.md`
      handle the three profiles:
  - `tpm` Phase 1 reads `dev-process profile` and adapts Phase 3 (ticket depth), Phase 4
    (implementer coverage/test brief line), and Phase 5 (gate dispatch roster and blocking bar).
  - `implementer` honors the profile's coverage/test floor (`spike`: live verification +
    format/typecheck; `mvp`: 80% coverage, no mutation; `shipped`: 95%+ standard).
  - `pr-reviewer` and `security-reviewer` flag any unrequested `DEV_PROCESS.md` profile downgrade in
    a PR diff as a blocking finding.
- [x] `plugins/dev-team/pi/dev-team.ts` passes through or reflects profile resolution without
      breaking Pi harness compatibility.
- [x] `README.md` documents the three profiles and graduation triggers in one concise table.

## Acceptance Criteria

- [x] All requirements verifiable from the files above and all `AGENTS.md` local checks pass.
- [x] `plugins/dev-team/tests/dev-process.test.sh` covers: absent `profile` defaults to `shipped`;
      `spike`/`mvp`/`shipped` resolve expected gates; invalid or empty `profile` exits 2; explicit
      `gates:` overrides `profile:`; `GATE_LEDGER_GATES` overrides both; empty explicit `gates:` and
      empty `GATE_LEDGER_GATES` exit 2.
- [x] `plugins/dev-team/tests/gate-ledger.test.sh` covers: `mvp` passes with only `pr-reviewer` and
      `security-review` PASS; `shipped` fails with only those two; `spike` exits 0 with no ledger
      required; `spike` with explicit `gates: security-review` still requires `security-review`;
      `gate-ledger record` stores resolved `profile` in ledger and `.history.jsonl`.
- [x] `plugins/dev-team/tests/merge-gate.test.sh` covers: PR branch modifying `DEV_PROCESS.md` from
      `shipped` to `spike` is still refused under `main`'s `shipped` profile (both `gh pr merge` and
      local `git merge`); `mvp` on `main` allows merge with 2 PASS gates; `spike` on `main` allows
      merge without ledger while still denying force/delete pushes to `main` and still enforcing CI
      checks.
- [x] `plugins/dev-team/tests/pi-adapter.test.sh` confirms profile header passes through Pi session
      context cleanly.
- [x] `lesson-lint`, `shellcheck`, `prettier --check`, `claude plugin validate`,
      `preflight-scan     --scope=full`, and all test suites pass.
- [x] `policy.md` stays under the 9,500-char soft budget (10,000-char SessionStart limit).
- [x] Plugin version bumped together in `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, and `README.md` (minor bump on
      0.y: `0.35.0`).

## Implementation Plan

1. Update `dev-process-contract.md`, `dev-process.default.md`, and `templates/DEV_PROCESS.md` to
   define `profile` and its precedence/security contract.
2. Implement `dev-process profile` and `dev-process gates` in `plugins/dev-team/bin/dev-process`
   with full unit tests in `tests/dev-process.test.sh`.
3. Update `plugins/dev-team/bin/gate-ledger` and `plugins/dev-team/hooks/merge-gate.sh` to consume
   profile-resolved gates strictly from `main`/`master`, and add tests in
   `tests/gate-ledger.test.sh` and `tests/merge-gate.test.sh`.
4. Update `hooks/session-context.sh`, `skills/tpm/SKILL.md`, `context/policy.md`,
   `context/reviewer-baseline.md`, `agents/implementer.md`, `agents/pr-reviewer.md`,
   `agents/security-reviewer.md`, and verify `pi/dev-team.ts` + `tests/pi-adapter.test.sh`.
5. Update `README.md`, run all `AGENTS.md` checks + `lesson-lint` + `preflight-scan --scope=full`,
   and bump plugin version to `0.35.0`.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Auto-detecting or auto-promoting a repository's profile from metrics or commit count (the owner
  explicitly edits `DEV_PROCESS.md` to graduate).
- Changing external linter CLI flags outside this repository.
