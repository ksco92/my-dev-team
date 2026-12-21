---
difficulty: low
priority: p1
status: done
---

# Close preflight-scan and harness adapter guard test gaps

## Context

Add regression tests for the untested documented `preflight-scan` rules (`AI004`, `AI006`) and
high-value surviving user-facing guards across `preflight-scan`, `agy-hook.sh`, `install-agy`,
`install-codex`, and `pi/dev-team.ts`.

## Requirements

1. **`preflight-scan` tests** (`plugins/dev-team/tests/preflight-scan.test.sh`):
   - Add positive and negative tests for `AI004` (README AI-slop phrase detection).
   - Add positive and negative tests for `AI006` (tracked build/cache artifacts such as
     `__pycache__/`, `node_modules/`, `htmlcov/`).
   - Add tests for malformed SPDX license expressions covering the validation guards in
     `bin/preflight-scan` (around lines 605, 614, and 620 — unclosed parenthesis, unexpected
     operator, missing exception).
2. **Antigravity adapter & installer tests** (`plugins/dev-team/tests/agy-adapter.test.sh`):
   - Test `agy-hook.sh` empty and invalid JSON payload fail-closed denial (line 41).
   - Test `install-agy` refusing a symlink install target (around line 186) and refusing
     `--uninstall` on a non-empty directory missing `.installed-by-dev-team` or with a symlink
     target/marker (around lines 285 and 293).
   - Assert no partial symlinks (`skills`, `context`, `bin`, etc.) are created when `install-agy`
     refuses a symlinked `plugin.json`.
3. **Codex installer tests** (`plugins/dev-team/tests/codex-adapter.test.sh`):
   - Test `install-codex` `hooks.json` schema type guards (around lines 225–251: non-object root,
     non-object `hooks`, non-list event hooks, malformed hook entry).
   - Test `install-codex` missing or non-executable `codex` binary guards via `CODEX_BIN` / `PATH`
     (around lines 369–391).
4. **Pi extension tests** (`plugins/dev-team/tests/pi-adapter.test.sh`):
   - Test `pi/dev-team.ts` guards for empty/whitespace `cwd` (around line 381), empty/whitespace
     model id (around line 425), hook execution timeout/spawn failure fail-closed (around lines
     843–845), and missing agent definition file (around line 923).
5. **Version bump**:
   - Bump `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`,
     `plugins/dev-team/.codex-plugin/plugin.json`, and `README.md` status version by one patch.
6. **Plan file status**:
   - Commit this plan file with `status: done`.

## Acceptance Criteria

- Each new test fails when its corresponding target guard in `bin/preflight-scan`,
  `hooks/agy-hook.sh`, `bin/install-agy`, `bin/install-codex`, or `pi/dev-team.ts` is disabled in an
  isolated scratch copy.
- All local checks in `AGENTS.md` (`shellcheck`, `py_compile`, `prettier --check`, all 11 `.test.sh`
  suites, `lesson-lint`, and `preflight-scan --scope=full`) exit `0`.
- `docs/plan/audit-preflight-and-adapter-guards.md` is committed with `status: done`.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Low-risk OS failure branches (`mktemp` failures, `OSError` handlers, catch-all `*)` arms).
- Production code edits unless a test uncovers a real defect.
