---
difficulty: high
priority: p0
status: done
---

# Codex Lifecycle Hook Adapter and Installer

## Context

OpenAI Codex (and the ChatGPT macOS app's Codex mode) runs `PreToolUse`, `SubagentStop`, and
`SessionStart` hooks from `$CODEX_HOME/hooks.json` and loads custom subagents from
`$CODEX_HOME/agents/*.toml`, while `plugin_hooks` is removed in `codex-cli 0.171.0`. Adding a thin
`codex-hook.sh` protocol adapter and `install-codex` installer reuses the canonical `hooks/*.sh`
scripts and `agents/*.md` definitions with zero duplicated guard or agent logic.

## Requirements

- [ ] **ASSUMPTION TO VERIFY FIRST against the live bundled binary**
      (`/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex` in an isolated `mktemp -d`
      `CODEX_HOME`): confirm the exact `$CODEX_HOME/hooks.json` layout, `$CODEX_HOME/agents/*.toml`
      fields accepted by `codex debug prompt-input` (verifying every generated agent appears under
      `spawn_agent`'s `agent_type` list), and `SessionStart` output handling. Record verified
      behaviors in the PR body without leaking absolute local paths.
- [ ] Add `plugins/dev-team/hooks/codex-hook.sh` with CLI
      `codex-hook.sh <merge-gate|attribution-guard|verdict-guard|session-context> [args...]`:
  - Resolves `CLAUDE_PLUGIN_ROOT` from its own path (or `PLUGIN_ROOT` if set) and exports it.
  - `merge-gate` and `attribution-guard` (`PreToolUse`): fail closed (exit `2` with reason on
    `stderr`) when `jq` is absent, target script is not executable, stdin is empty/invalid JSON, or
    `tool_input.command` is non-string; pass through exit `0` when allowed or when
    `tool_input.command` is absent/empty; on non-zero exit from the canonical hook, extract the
    denial reason (`hookSpecificOutput.permissionDecisionReason` -> `stderr` -> `stdout` ->
    fallback), write it to `stderr`, and exit `2`. Handle oversized payloads without shell argv
    overflow.
  - `verdict-guard` (`SubagentStop`): delegate JSON stdin to `hooks/verdict-guard.sh`, preserving
    exit `2` + `stderr` feedback for the five review gates and exiting `0` otherwise.
  - `session-context` (`SessionStart`): delegate to `hooks/session-context.sh "$@"`; prepend
    `` Plugin root (`${CLAUDE_PLUGIN_ROOT}`): `$ROOT` `` on `policy`; emit output cleanly and always
    exit `0` (fail-open so a broken hook never blocks sessions).
  - Unknown target exits `2` with usage on `stderr`.
- [ ] Add `plugins/dev-team/bin/install-codex` (Python 3 stdlib only, matching `install-agy`'s
      safety standards) with CLI:
      `install-codex [--source <plugins/dev-team>] [--codex-home <dir>] [--codex-bin <path>] [--skip-plugin] [--uninstall]`
  - Default `--codex-home` respects `$CODEX_HOME` if set, else `~/.codex`.
  - Generates `$CODEX_HOME/agents/<name>.toml` for every canonical agent in `<source>/agents/*.md`
    with `name`, `description`, `sandbox_mode` (`"workspace-write"` for `implementer`, `"read-only"`
    for the five review gates and `cold-reader`), and `developer_instructions` pointing to the
    canonical `.md` file, resolving `${CLAUDE_PLUGIN_ROOT}` to `<resolved_source>`, and listing any
    preloaded skills.
  - Tracks managed agent files and hook entries in `$CODEX_HOME/.dev-team-codex-manifest.json`;
    pre-validates all destination paths before mutating anything; refuses symlink targets, unmanaged
    file collisions, or invalid existing `hooks.json` with exit `2` and actionable `stderr`; writes
    files with `O_NOFOLLOW`.
  - Merges dev-team hook entries (`PreToolUse` matcher `"Bash"` for `merge-gate` and
    `attribution-guard`, `SubagentStop` for `verdict-guard`, `SessionStart` for `policy`, `process`,
    and `models --harness codex`) into `$CODEX_HOME/hooks.json` while preserving all unrelated user
    hooks; re-running is idempotent and updates/prunes stale dev-team agents cleanly.
  - Unless `--skip-plugin` is passed, resolves the Codex binary (`--codex-bin` -> `CODEX_BIN` ->
    `codex` on `PATH` -> `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`) and
    registers the repository marketplace + installs `dev-team@ksco92` (or removes on `--uninstall`
    when installed); fails clearly (exit `2`) when `--skip-plugin` is not set and no binary is found
    or registration fails.
  - `--uninstall` removes only dev-team-managed agent `.toml` files, dev-team hook entries from
    `hooks.json` (deleting `hooks.json` only if empty and originally created, else keeping user
    entries intact), and the manifest marker.
- [ ] Add comprehensive test suite `plugins/dev-team/tests/codex-adapter.test.sh` covering:
  - `codex-hook.sh` `PreToolUse` (allow, force-push deny, attribution deny, oversized payload,
    missing command, non-string command, malformed/empty stdin, missing `jq` fail-closed, unknown
    target exit 2), `SubagentStop` (missing verdict exit 2, valid verdict exit 0, non-gate agent
    exit 0), and `SessionStart` (`policy` with `Plugin root`, `process`, `models --harness codex`,
    fail-open on errors).
  - `install-codex` install, idempotent re-install, preserving unrelated user hooks in `hooks.json`
    and unrelated user agents in `agents/`, pruning removed agents on re-install, refusing unmanaged
    collisions, symlink targets, and malformed `hooks.json`, `--uninstall` clean removal, and
    `--skip-plugin` vs stub `codex` binary invocation (plus live `codex debug prompt-input` check
    verifying generated `.toml` agents load into `spawn_agent` when a local Codex binary is
    available).
- [ ] Wire `codex-hook.sh`, `install-codex`, and `codex-adapter.test.sh` into
      `.github/workflows/ci.yml` (`shellcheck`, `py_compile`, and test step) and `AGENTS.md`.
- [ ] Bump versions in `plugins/dev-team/.claude-plugin/plugin.json`, `package.json`, `README.md`
      status line (and `plugins/dev-team/.codex-plugin/plugin.json` if present on `main`).

## Acceptance Criteria

- [ ] All requirements verifiable from code and tests; coverage on new code meets project standard.
- [ ] `codex-hook.sh` passes `shellcheck`; `install-codex` passes `python3 -m py_compile`.
- [ ] `bash plugins/dev-team/tests/codex-adapter.test.sh` and all existing test suites pass.
- [ ] Generated `$CODEX_HOME/agents/*.toml` files load cleanly in the bundled `codex` binary's
      `debug prompt-input` under an isolated `CODEX_HOME`.
- [ ] `claude plugin validate` (marketplace + plugin), `prettier --check`, `lesson-lint`, and
      `preflight-scan --scope=full` pass.
- [ ] `docs/plan/codex-hook-and-installer.md` committed with `status: done`.

## Implementation Plan

High-level boundaries (approved in design micro-checkpoint):

- Follow `hooks/agy-hook.sh` and `bin/install-agy` idioms for security, fail-closed `PreToolUse`,
  fail-open `SessionStart`, `O_NOFOLLOW` writes, and pre-mutation validation.
- Keep `codex-hook.sh` thin with zero duplicated guard regexes or ledger parsing.
- Keep `install-codex` stdlib-only Python 3 (use `tomllib` to validate generated TOML syntax in
  tests or installer sanity check).
- Never touch the user's real `~/.codex/` directory in any test or verification step; always use
  `mktemp -d` `CODEX_HOME`.

## Dependencies

- Blocked by: none · Blocks: codex-model-routing-and-tpm

## Out of Scope

- `.agents/plugins/marketplace.json` and `plugins/dev-team/.codex-plugin/plugin.json` (covered by
  `plan codex-plugin-manifest`).
- `### codex` model routing defaults and `Under Codex` TPM prose (covered by
  `plan codex-model-routing-and-tpm`).
- Pi `backend: "codex"` support (covered by `plan pi-codex-backend`).
- Root README.md Codex installation and status documentation (owned by plan
  codex-model-routing-and-tpm once codex-plugin-manifest and this slice merge).
- Installing into the owner's live `~/.codex/` directory.
