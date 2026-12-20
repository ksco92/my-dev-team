---
difficulty: medium
priority: p1
status: done
---

# Add Codex Backend to Pi `run_agent` Adapter

## Context

Pi's `run_agent` tool in `plugins/dev-team/pi/dev-team.ts` currently supports `pi`, `claude`, and
`agy` backends. Adding `backend: "codex"` lets Pi orchestrators delegate implementers or
authoritative review gates to OpenAI Codex (via `codex exec`), including automatically locating the
bundled `codex` binary inside `/Applications/ChatGPT.app` on macOS when standalone `codex` is not on
`PATH`.

## Requirements

- [ ] Add `"codex"` to `BACKENDS` in `plugins/dev-team/pi/dev-team.ts` and update the `run_agent`
      tool schema description and `SELF_CHECK_BANNER` accordingly.
- [ ] Add `"ultra"` to `EFFORT_LEVELS_LIST` in `plugins/dev-team/pi/dev-team.ts`,
      `plugins/dev-team/context/dev-process-contract.md` `## Models` table, and
      `plugins/dev-team/bin/gate-ledger`'s model-effort regex (with accept/reject tests in
      `plugins/dev-team/tests/gate-ledger.test.sh`) so Codex's supported reasoning effort levels
      (`low`, `medium`, `high`, `xhigh`, `max`, `ultra`) validate cleanly.
- [ ] Implement `resolveCodexBinary()` in `plugins/dev-team/pi/dev-team.ts`:
  - Precedence: non-empty `CODEX_BIN` env var -> `codex` found on `PATH` -> macOS bundled binary
    `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex` (only when executable on
    `darwin`) -> fallback `"codex"` so spawn reports `ENOENT` cleanly.
- [ ] Implement `backend === "codex"` in `buildBackendInvocation`:
  - Invokes `<codexBinary> exec` with:
    - `--sandbox` `"read-only"` for `READ_ONLY_AGENTS` (`pr-reviewer`, `code-health-reviewer`,
      `oss-readiness-reviewer`, `security-reviewer`, `readme-reviewer`, `cold-reader`) and
      `"workspace-write"` for `implementer`,
    - `--ephemeral`,
    - `--color` `"never"`,
    - `--model <model>` when `explicitModel` is set (omitted when omitted or `"inherit"`),
    - `--config model_reasoning_effort="<effort>"` when `params.effort` is set,
    - `"-"` to read the assembled prompt from `stdin` (avoiding argv length limits).
  - Verify exact `codex exec` flags against
    `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex exec --help` before
    implementing.
  - Confirm `resolveGateAuthoritative` treats `backend: "codex"` review gates as authoritative
    unless `selfCheck: true` (matching `"claude"` and `"agy"`).
  - Confirm `validateGateVerdict` still validates review-gate output on exit code `0`.
- [ ] Extend `plugins/dev-team/tests/pi-adapter.test.sh` (using existing `STUB_BIN/agent-stub.sh`
      and `check` helpers) to test:
  - `backend: "codex"` for `implementer` (`--sandbox workspace-write`, `--ephemeral`,
    `--color never`, stdin prompt delivery),
  - `backend: "codex"` for a review gate (`--sandbox read-only`, authoritative `true`, verdict
    validation pass/fail, `selfCheck: true` sets authoritative `false`),
  - `--model` omitted on `"inherit"` and forwarded on explicit model,
  - `--config model_reasoning_effort=...` forwarded for `effort` including `"ultra"`,
  - `CODEX_BIN` override precedence and missing binary error handling.
- [ ] Update `README.md` Pi usage line to mention `backend: "codex"` alongside `"claude"` and
      `"agy"`, and bump versions in `plugins/dev-team/.claude-plugin/plugin.json`, `package.json`,
      and `README.md` status line (plus `plugins/dev-team/.codex-plugin/plugin.json` if present on
      `main`).

## Acceptance Criteria

- [ ] All requirements verifiable from code and tests.
- [ ] `bash plugins/dev-team/tests/pi-adapter.test.sh` and all other test suites pass.
- [ ] `shellcheck`, `prettier --check`, `claude plugin validate`, `lesson-lint`, and
      `preflight-scan --scope=full` pass.
- [ ] `docs/plan/pi-codex-backend.md` committed with `status: done`.

## Implementation Plan

1. Verify `codex exec --help` flags against the bundled binary.
2. Update `plugins/dev-team/pi/dev-team.ts`: `BACKENDS`, `EFFORT_LEVELS_LIST`, `SELF_CHECK_BANNER`,
   `RUN_AGENT_SCHEMA`, `resolveCodexBinary`, and `buildBackendInvocation`.
3. Update `plugins/dev-team/context/dev-process-contract.md` `Effort` column to include `ultra`.
4. Add stubbed tests in `plugins/dev-team/tests/pi-adapter.test.sh` (symlinking `codex` to
   `agent-stub.sh` alongside `pi`/`claude`/`agy`).
5. Update `README.md` and bump versions.
6. Run all local checks from `AGENTS.md`.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Codex plugin manifests (`plan codex-plugin-manifest`), `codex-hook.sh` / `install-codex`
  (`plan codex-hook-and-installer`), and `### codex` defaults / `Under Codex` TPM docs
  (`plan codex-model-routing-and-tpm`).
