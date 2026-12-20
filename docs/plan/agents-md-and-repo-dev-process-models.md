---
difficulty: medium
priority: p1
status: done
---

# Move Repo Instructions to `AGENTS.md`, Trim `DEV_PROCESS.md`, and Add `## Models`

## Context

`CLAUDE.md` is only auto-discovered by Claude Code (and Pi as a fallback), while Antigravity, Pi,
and Codex auto-discover `AGENTS.md`. Moving repository instructions into `AGENTS.md` with a one-line
`@AGENTS.md` import in `CLAUDE.md` gives every harness a single source of truth while updating the
model-alias line to reflect `haiku` and `## Models`. At the same time, trimming redundant prose from
root `DEV_PROCESS.md` makes room for all three harness `## Models` tables (`claude-code`,
`antigravity`, `pi`) well under the 9,500-character SessionStart budget.

## Requirements

- [ ] Create root `AGENTS.md` containing the repository instructions from `CLAUDE.md`:
  - Keep layout, local checks, and conventions accurate (updating the layout list to mention
    `AGENTS.md` / `CLAUDE.md` shim if appropriate, and updating the model-naming convention so
    Claude Code aliases include `haiku`, `sonnet`, `opus`, `fable`, never versioned Claude IDs,
    while non-Claude harnesses use their `DEV_PROCESS.md` `## Models` IDs or `inherit`).
- [ ] Replace `CLAUDE.md` with a single-line `@AGENTS.md` import.
- [ ] Trim redundant/dated wordiness in root `DEV_PROCESS.md` and add a `## Models` section with all
      three harnesses (`claude-code`, `antigravity`, `pi`, each carrying all 8 canonical roles
      matching the defaults in `plugins/dev-team/context/dev-process.default.md`):
  - Keep every contract operation row in `Tracker`, `Code host`, `Experiment`, and `Workspace` with
    exact column-1 operation names, the ticket and change body templates, the `Merge` row requiring
    `gate-ledger check` and `CI status`, and every required keyword in `Forbidden`.
  - Update the `Repository-specific constraints` reference from `CLAUDE.md` to `AGENTS.md`.
  - Keep total length of `DEV_PROCESS.md` comfortably under 9,500 UTF-8 characters (target <= 8,500
    chars so `session-context.sh process` and `models` both inline with generous headroom).
- [ ] Update `README.md` line 210 (`See [CLAUDE.md](CLAUDE.md)` -> `See [AGENTS.md](AGENTS.md)` for
      local validation commands, noting `CLAUDE.md` imports it if helpful, keeping `README.md` <=
      250 lines and byte-identical description).
- [ ] Update `plugins/dev-team/tests/dev-process.test.sh`:
  - Update the `repo root DEV_PROCESS.md` assertion (line 225) to verify
    `models-path --repo "$REPO_ROOT"` resolves to `"$REPO_ROOT/DEV_PROCESS.md"` and verify all 24
    harness/role rows resolve cleanly on `"$REPO_ROOT/DEV_PROCESS.md"` (while keeping
    omitted-`## Models` fallback coverage via `$repo`).
- [ ] Bump version to `0.25.2` (after `trim-plugin-md-em-dashes` merged at `0.25.1`) in
      `plugins/dev-team/.claude-plugin/plugin.json`, root `package.json`, and `README.md` status
      line.

## Acceptance Criteria

- [ ] `DEV_PROCESS.md` stays well under 9,500 UTF-8 characters (target <= 8,500), passes every
      conformance check in `dev-process.test.sh`, and inlines cleanly under a 120-character plugin
      root via both `session-context.sh process` and `session-context.sh models --harness <name>`.
- [ ] `CLAUDE.md` is a single `@AGENTS.md` line and `AGENTS.md` carries the updated repository
      layout, local checks, and conventions (including `haiku` and `## Models`).
- [ ] `claude plugin validate` (both manifests `--strict`), `shellcheck`, `python3 -m py_compile`,
      `prettier@3.6.2 --check`, full-tree `lesson-lint`, `preflight-scan --scope=diff`,
      `git diff --check`, and all 9 test scripts pass.
- [ ] Zero em-dashes in added/modified lines, no versioned Claude model IDs, and 7-way synced
      one-line description preserved.

## Implementation Plan

1. Create `AGENTS.md` from `CLAUDE.md` with updated model-naming conventions (`haiku`, `sonnet`,
   `opus`, `fable` on Claude Code; `## Models` for other harnesses) and replace `CLAUDE.md` with
   `@AGENTS.md`.
2. Trim verbose wording in `DEV_PROCESS.md` (preserving every contract row, template, Merge rule,
   and Forbidden action), update `CLAUDE.md` -> `AGENTS.md` in `Repository-specific constraints`,
   and add `## Models` for `claude-code`, `antigravity`, and `pi`.
3. Update `README.md` reference to `AGENTS.md` and update
   `plugins/dev-team/tests/dev-process.test.sh` for repo-root `DEV_PROCESS.md` `## Models`.
4. Bump version, commit this plan with `status: done`, and run every local check in `AGENTS.md`.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Updating `tpm` or other skills' "Context to load first" lists (keep scope focused on this repo).
- Pre-existing em-dash trimming in plugin Markdown files (tracked in `trim-plugin-md-em-dashes`).
