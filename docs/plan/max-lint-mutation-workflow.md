---
difficulty: low
priority: p1
status: done
---

## Context

`pr-reviewer` currently runs manual, sequential file-edit mutation loops on Python diffs, which is
slow and duplicates mechanical AST checks that `max-lint mutate` (shipped in `ksco92/rattata`
`0.14.0`) automates in parallel with caching. Updating `python-coding-guide.md`, `pr-reviewer.md`,
and `context/tpm/briefing.md` steers Python 3.13+ repos toward `max-lint` when available and
reserves `pr-reviewer`'s manual mutation probes for semantic/regression checks on the targeted test
file.

## Requirements

- [ ] Update `plugins/dev-team/context/python-coding-guide.md` under
      `## Automated Enforcement (max-lint)`:
  - State that Python 3.13+ repos should add `max-lint` (`uv add --dev max-lint`) when available,
    keeping the guide's baseline formatting/style contract for repos without it.
  - Document `max-lint mutate --diff main` (with optional `--tests <path>`) for PR-scoped mechanical
    mutation checks and `max-lint mutate` for milestone/full-repo sweeps (noting
    `# gremlin: pardon[...]` for equivalent mutants and `mutate-fail-under` / `--fail-under`,
    matching `rust-coding-guide.md`'s `cargo mutants` split).
- [ ] Update `plugins/dev-team/agents/pr-reviewer.md` section `D. Tests`:
  - When `max-lint mutate` (or a repo's configured automated mutation runner) has already run
    cleanly on the PR's changed files, skip manual AST/operator/boundary mutations and restrict
    manual scratch probes to semantic/regression checks (e.g. reverting a bug fix, probing a
    concurrency or regex invariant).
  - Run only the targeted test file per manual mutant (the full suite runs once on the unmutated
    head).
- [ ] Update `plugins/dev-team/context/tpm/briefing.md` fix-loop validation bullet to note
      `max-lint mutate --diff main` (or targeted test file for manual probes) alongside
      `cargo mutants`.
- [ ] Bump `version` in `plugins/dev-team/.claude-plugin/plugin.json` and root `package.json`
      together (patch bump `0.21.0` → `0.21.1`, or `main`'s current + patch on final rebase).
- [ ] Commit `docs/plan/max-lint-mutation-workflow.md` with `status: done`.

## Acceptance Criteria

- [ ] All requirements verifiable from the diff and existing repo checks.
- [ ] All local checks in `CLAUDE.md` pass (manifest validation, prettier Markdown check,
      `lesson-lint`, all test scripts).
- [ ] `python-coding-guide.md` still keeps basic style/testing standards for non-`max-lint` Python
      repos while preferring `max-lint` when available and documenting `max-lint mutate`.
- [ ] `pr-reviewer.md` clearly distinguishes automated mechanical AST mutation (`max-lint mutate` /
      `cargo mutants`) from manual semantic probes on targeted test files.

## Implementation Plan

1. Edit `plugins/dev-team/context/python-coding-guide.md` (`## Automated Enforcement (max-lint)`
   section).
2. Edit `plugins/dev-team/agents/pr-reviewer.md` (`**D. Tests.**` paragraph).
3. Edit `plugins/dev-team/context/tpm/briefing.md` (fix-loop validation bullet).
4. Mark `docs/plan/max-lint-mutation-workflow.md` `status: done` and bump
   `plugins/dev-team/.claude-plugin/plugin.json` and root `package.json`.
5. Run all local validation checks from `CLAUDE.md`.

## Dependencies

- Blocked by: `ksco92/rattata#40` · Blocks: none

## Out of Scope

- Changing `audit/SKILL.md` or `mutation-probes.md`'s semantic rules.
- Adding mutation runners for languages other than Python.
