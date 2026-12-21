---
difficulty: medium
priority: p1
status: done
---

## Context

Owner-approved fixes from the repository audit (Decisions 1a, 6a, 7a code, 9b, 10a, 12a): keep
internal Python helper libraries out of `bin/`, resolve `claude plugin validate` README word-count
failure, remove two unreachable guards, un-export unused TypeScript types, enforce absolute paths on
XDG/home env vars (closing `docs/plan/audit-pr-97.md`), run `preflight-scan --scope=full` in CI, and
add secret-hygiene guidance to `deep-research`.

## Requirements

- [ ] Move `plugins/dev-team/bin/_installer_common.py` to
      `plugins/dev-team/lib/_installer_common.py`, updating `sys.path` in
      `plugins/dev-team/bin/install-agy` and `plugins/dev-team/bin/install-codex`, plus references
      in `AGENTS.md` and `.github/workflows/ci.yml`.
- [ ] Expand `plugins/dev-team/README.md` to at least 40 words (keeping the exact one-line
      description matching manifests and root `README.md`, pointing to the root README for full
      docs, and adding `/plugin install dev-team --marketplace ksco92/my-dev-team`) so
      `claude plugin validate plugins/dev-team --strict` reports neither `bin:_installer_common.py`
      nor `README_TRIVIAL`.
- [ ] Remove unreachable double-layer guards: `plugins/dev-team/bin/gate-ledger` lines 242-245
      (`if (( ${#required_gates[@]} == 0 )); ...`) and `MARKER_FILE` from the
      `for generated in (*GENERATED_FILES, MARKER_FILE):` loop in `plugins/dev-team/bin/install-agy`
      (keeping `GENERATED_FILES`).
- [ ] Un-export unused internal TypeScript types `JobStatus`, `JobTerminalDetails`, and
      `JobLaunchSpec` in `plugins/dev-team/pi/job-manager.ts`.
- [ ] Ignore non-absolute (relative) values in `XDG_CONFIG_HOME`, `DEV_TEAM_HOME`, and
      `GATE_LEDGER_ROOT` in `plugins/dev-team/hooks/_config-home.sh` and
      `plugins/dev-team/pi/dev-team.ts` (falling back as if unset/empty), with regression tests in
      `dev-process.test.sh`, `gate-ledger.test.sh`, and `pi-adapter.test.sh`; commit
      `docs/plan/audit-pr-97.md` with `status: done`.
- [ ] Add `python3 plugins/dev-team/bin/preflight-scan --scope=full` as a step in the `validate` job
      of `.github/workflows/ci.yml`.
- [ ] Add a one-sentence instruction to Step 1 of `plugins/dev-team/skills/deep-research/SKILL.md`
      forbidding copying credentials, API keys, or secrets from local config files into web queries
      or blackboard files.
- [ ] Bump patch version (`0.34.1` -> `0.34.2`) across
      `plugins/dev-team/.claude-plugin/plugin.json`, `plugins/dev-team/.codex-plugin/plugin.json`,
      `package.json`, and `README.md` status line.

## Acceptance Criteria

- [ ] `claude plugin validate .claude-plugin/marketplace.json --strict` and
      `claude plugin validate plugins/dev-team --strict` pass; output omits
      `bin:_installer_common.py` and `README_TRIVIAL`.
- [ ] All local checks in `AGENTS.md` (shellcheck, py_compile, prettier --check, all 11 `.test.sh`
      suites, `lesson-lint`, and `preflight-scan --scope=full`) exit 0.
- [ ] Base-vs-head input-matrix comparison over valid `gate-ledger check` and `install-agy` inputs
      produces an empty diff, recorded with exact command in the PR body.
- [ ] Relative `XDG_CONFIG_HOME`, `DEV_TEAM_HOME`, and `GATE_LEDGER_ROOT` values are ignored by
      `dev-process`, `gate-ledger`, `merge-gate.sh`, and `pi/dev-team.ts`, verified by unit tests.
- [ ] Both `docs/plan/audit-packaging-and-config-hygiene.md` and `docs/plan/audit-pr-97.md` are
      committed with `status: done`.

## Dependencies

- Blocked by: none · Blocks: audit-merge-gate-and-ledger-coverage,
  audit-preflight-and-adapter-guards, audit-readme-restructure

## Out of Scope

- Adding tests for `merge-gate.sh`, `AI004`/`AI006`, or remaining installer guards (separate
  slices).
- Restructuring root `README.md` (separate slice).
- Probing `researcher.md`'s `Skill` tool on live Claude Code (`docs/plan/audit-pr-101.md` Item 1
  stays open).
