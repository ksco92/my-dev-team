---
difficulty: low
priority: p1
status: done
---

## Context

`max-lint` `0.15.0` moves 17 previously prose-only Python coding, formatting, code-economy, and
test-hygiene rules (`MXL013`–`MXL029`, plus `D103`/`DOC101`/`DOC103` ignores under `test-paths`)
into deterministic enforcement. Updating the plugin's Python coding guide and review-gate references
keeps reviewers from manually re-checking what `max-lint` already enforces.

## Requirements

- [ ] Update `plugins/dev-team/context/python-coding-guide.md`:
  - Expand `## Automated Enforcement (max-lint)` to document `MXL013`–`MXL029`, `max_lint.spacing`
    (`MXL025` auto-formatting in write mode and checking in `--check` mode), `max_lint.suite`
    (`MXL026`–`MXL029` cross-file test-suite and `uv.lock` checks), and `D103`/`DOC101`/`DOC103`
    auto-ignored under `test-paths` paired with `MXL022`.
  - Annotate the corresponding prose sections (`### Blank Lines Around Multi-line Statements`,
    `### Docstring Content and Style`, `### Error Handling & Defensive Code`,
    `### Naming, Organization & Lockfiles`, `## Unit Testing Standards`) to note which rules
    `max-lint` enforces mechanically while keeping the concise contract for repos without
    `max-lint`.
  - Add two cross-project Python lessons under `## Learned patterns` (keeping the section under 25
    entries and passing `lesson-lint`):
    1. Keep a `# gremlin: pardon[...]` comment on a single-line `if` header or bind a short
       intermediate boolean so `black` wrapping does not move the comment off the `if` line where
       `pytest-gremlins` anchors the mutant.
    2. Keep consecutive same-section `import` statements dense inside function and `TYPE_CHECKING`
       blocks when writing a custom spacing pass so it never conflicts with `isort --check-only`.
- [ ] Update `plugins/dev-team/skills/code-health/SKILL.md` (Context Loading) and
      `plugins/dev-team/skills/oss-reviewer/references/ai-tells.md` (§4.4, §4.5) to reference the
      newly automated `max-lint` codes (`MXL013`–`MXL018`, `MXL023`–`MXL028`) on Python repos so
      reviewers do not duplicate mechanical checks.
- [ ] Bump `plugins/dev-team/.claude-plugin/plugin.json` and root `package.json` `version` together
      from `0.22.2` to `0.22.3`.
- [ ] Commit `docs/plan/sync-max-lint-0-15-rules.md` with `status: done`.
- [ ] Strictly obey `.claude/rules/public-surface.md` (never mention private repo names or local
      machine paths; refer only to the published PyPI package `max-lint`).

## Acceptance Criteria

- [ ] All requirements verifiable from diff and docs.
- [ ] Every check in `CLAUDE.md` passes (`lesson-lint`, Prettier Markdown check, manifest
      validation, all `tests/*.test.sh` scripts, and
      `preflight-scan --scope=diff --base origin/main` exits `0`).
- [ ] `plugin.json` and `package.json` both read `"0.22.3"`.

## Implementation Plan

1. Read `CLAUDE.md`, `.claude/rules/public-surface.md`,
   `plugins/dev-team/context/python-coding-guide.md`,
   `plugins/dev-team/skills/code-health/SKILL.md`, and
   `plugins/dev-team/skills/oss-reviewer/references/ai-tells.md`.
2. Apply the concise doc updates and two learned patterns.
3. Bump `plugins/dev-team/.claude-plugin/plugin.json` and root `package.json` to `0.22.3` and set
   `status: done` in `docs/plan/sync-max-lint-0-15-rules.md`.
4. Run all `CLAUDE.md` validation checks, Prettier formatting check, `lesson-lint`, and
   `preflight-scan --scope=diff --base origin/main`.

## Dependencies

- Blocked by: `max-lint` `0.15.0` release · Blocks: none

## Out of Scope

- Changes to `preflight-scan`, hooks, or non-Python stack guides.
