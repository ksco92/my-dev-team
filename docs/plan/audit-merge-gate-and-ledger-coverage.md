---
difficulty: medium
priority: p0
status: done
---

# Close merge-gate, gate-ledger, and attribution-guard test gaps

## Context

Add regression tests for the untested reachable guards in `plugins/dev-team/hooks/merge-gate.sh`,
`plugins/dev-team/bin/gate-ledger`, and `plugins/dev-team/hooks/attribution-guard.sh` identified
during the repository audit.

## Requirements

1. **Configurable fake `gh` and missing `merge-gate.sh` tests**
   (`plugins/dev-team/tests/merge-gate.test.sh`):
   - Extend the fake `gh` stub in `merge-gate.test.sh` via optional environment variables whose
     defaults preserve all existing passing behavior.
   - Add regression tests covering:
     - `gh api repos/<owner>/<repo>/pulls/<n>/merge` (blocked without passing ledger, allowed with
       passing ledger + green CI).
     - GraphQL `mergePullRequest` mutation via `gh api graphql` (always refused).
     - `gh pr view` failure (fail closed).
     - `gh pr checks` failure (non-zero exit with failing or error output -> fail closed).
     - `gh pr checks` CI not green (failing or pending check -> fail closed).
     - `gh pr checks` allowed exceptions: `"no checks reported"` and `"skipping"` checks (allowed
       when ledger passes).
     - `git push -f origin main:main` (refused as force push to `main`).
     - `git push origin HEAD:main` invoked outside a git repository (refused fail-closed).
2. **`attribution-guard.sh` file-argument tests** (`plugins/dev-team/tests/merge-gate.test.sh`):
   - Add regression tests verifying `attribution-guard.sh` inspects file arguments passed via `-F`,
     `--file`, `--body-file`, `--input`, and `-F body=@<path>` (denying files containing forbidden
     attribution strings and allowing clean files).
3. **`gate-ledger` exit-code and validation tests** (`plugins/dev-team/tests/gate-ledger.test.sh`):
   - Verify `gate-ledger check` exits `1` (not `0`) when recorded verdicts are at a stale head SHA.
   - Verify `gate-ledger record` exits `2` on invalid verdict strings (e.g., `MAYBE`) and
     non-integer findings counts (e.g., `abc`, `-1`).
   - Verify `gate-ledger show` exits `1` when no ledger exists for the requested repo/id.
4. **Version bump**:
   - Bump `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`,
     `plugins/dev-team/.codex-plugin/plugin.json`, and `README.md` status version by one patch
     (`0.34.3` -> `0.34.4`).
5. **Plan file status**:
   - Commit this plan file with `status: done`.

## Acceptance Criteria

- All new regression tests fail against the corresponding single-guard mutations on
  `hooks/merge-gate.sh`, `hooks/attribution-guard.sh`, and `bin/gate-ledger`.
- All local checks in `AGENTS.md` (`shellcheck`, `py_compile`, `prettier --check`, all 11 `.test.sh`
  suites, `lesson-lint`, and `preflight-scan --scope=full`) exit `0`.
- `docs/plan/audit-merge-gate-and-ledger-coverage.md` is committed with `status: done`.

## Dependencies

- None.

## Out of Scope

- Production code edits to `merge-gate.sh`, `gate-ledger`, or `attribution-guard.sh` (unless a new
  test exposes a real bug; escalate first).
- Installer, `preflight-scan`, or README restructuring work (covered in separate slices).
