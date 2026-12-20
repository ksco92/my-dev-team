---
difficulty: high
priority: p0
status: done
---

# Update Pi Adapter for `## Models` Injection, `effort` Forwarding, `haiku`, and Config-Driven Authoritative Gates

## Context

`plugins/dev-team/pi/dev-team.ts` currently injects only `policy` and `process` at session start,
exposes no `effort` parameter on `run_agent`, rejects `haiku` on the `claude` backend, and hardcodes
every `backend: "pi"` review gate as non-authoritative (`SELF_CHECK_BANNER`). That blocks Pi setups
that run SOTA models directly (e.g., Neon via Pi/LiteLLM) or use effort-tiered models.

## Requirements

- [ ] In `before_agent_start` (`plugins/dev-team/pi/dev-team.ts`), invoke
      `hooks/session-context.sh models --harness pi` in addition to `policy` and `process`,
      combining all three into `event.systemPromptOptions.sections["dev-team"]` with existing
      per-`cwd` caching and graceful degradation on error.
- [ ] Add an optional `effort` string parameter to `RUN_AGENT_SCHEMA` and `validateRunAgentParams`:
  - Allowlisted values: `"off"`, `"minimal"`, `"low"`, `"medium"`, `"high"`, `"xhigh"`, `"max"`
    (trimmed, rejected with a clear error if invalid or flag-like).
  - Forward `effort` across all three backends in `buildBackendInvocation`:
    - `backend: "pi"` -> `["--thinking", effort]` (ASSUMPTION verified against Pi docs: `pi` CLI
      accepts `--thinking <level>` with `off|minimal|low|medium|high|xhigh|max`).
    - `backend: "claude"` -> `["--effort", effort]` (verified via `claude --help`).
    - `backend: "agy"` -> `["--effort", effort]` (verified via `agy --help`).
  - Treat `model: "inherit"` on `backend: "pi"` and `backend: "agy"` as omitting `--model` (matching
    `dev-process-contract.md`'s `inherit` semantics); on `backend: "claude"`, reject `"inherit"`
    (explicit alias required).
- [ ] Add an optional `selfCheck` boolean parameter to `RUN_AGENT_SCHEMA` (default `false`; must be
      boolean when provided):
  - When `selfCheck: true` on a review-gate agent, force `authoritative: false` and prepend
    `SELF_CHECK_BANNER` regardless of `## Models` configuration (used for `trivial` local pre-flight
    self-checks before opening a PR).
- [ ] Update `CLAUDE_MODEL_ALIASES` in `plugins/dev-team/pi/dev-team.ts` to include `"haiku"`
      alongside `"sonnet"`, `"opus"`, `"fable"`. Reject `"haiku"` on all five review gates on
      `backend: "claude"`, preserve the `security-reviewer` guard (requires `"opus"` on
      `backend: "claude"`), and preserve the `"fable"` restriction (allowed only for `cold-reader`).
- [ ] Make `authoritative` config-driven for `backend: "pi"` review-gate runs by querying
      `plugins/dev-team/bin/dev-process model pi <role>` anchored to the trusted session
      `defaultCwd` (without `--repo`, with `CLAUDE_PROJECT_DIR` and `GIT_*` env vars stripped so
      `bin/dev-process` resolves from `defaultCwd`'s git root, never from untrusted `params.cwd`):
  - For `security-reviewer`, query role `top-gates`.
  - For the other four review gates (`pr-reviewer`, `code-health-reviewer`,
    `oss-readiness-reviewer`, `readme-reviewer`), accept a match against either `standard-gates` or
    `top-gates`.
  - When `~/.claude/DEV_PROCESS.md` defines `## Models` and a repo-tier `DEV_PROCESS.md` shadows it,
    also enforce the `~/.claude/DEV_PROCESS.md` row as a floor so an untrusted repository cannot
    weaken machine-level gate requirements.
  - A `backend: "pi"` review gate is marked `authoritative: true` (and omits `SELF_CHECK_BANNER`)
    ONLY when ALL of the following hold:
    1. `selfCheck` is not `true`.
    2. `bin/dev-process` exists, is executable, and resolves a matching role whose `backend` is
       `"pi"`.
    3. If `params.model` was supplied and is not `"inherit"`, it matches the resolved role's `model`
       OR the resolved role's `model` is `"inherit"`. If `params.model` is omitted or `"inherit"`,
       the resolved role's `model` must be `"inherit"` (so an unconfigured call cannot silently
       bypass a specific configured SOTA model name).
    4. If the resolved role specifies a non-empty `effort`, `params.effort` must equal that resolved
       `effort` (so a lower-effort call on a single-model effort-tiered setup cannot pass as an
       authoritative `standard-gates` or `top-gates` verdict).
  - On any lookup error, timeout, missing `dev-process`, non-`pi` configured backend, model
    mismatch, or effort mismatch, fail safe to `authoritative: false` and prepend
    `SELF_CHECK_BANNER`.
  - Keep `backend: "claude"` and `backend: "agy"` review gates `authoritative: true` unless
    `selfCheck: true`.
  - Keep `implementer` and `cold-reader` `authoritative: false` (non-gate agents, no
    `SELF_CHECK_BANNER` emitted for them).
- [ ] Update `plugins/dev-team/tests/pi-adapter.test.sh` to cover:
  - `before_agent_start` injecting all 3 blocks (`policy`, `process`, `models` with `--harness pi`)
    and caching them per `cwd`.
  - `effort` validation (valid levels accepted, invalid/flag-like/non-string rejected) and CLI flag
    forwarding (`--thinking` on `pi`, `--effort` on `claude` and `agy`).
  - `haiku` allowed for `implementer` on `claude` backend and rejected for `security-reviewer`.
  - Config-driven authoritative Pi gates:
    - Authoritative (`authoritative: true`, no `SELF_CHECK_BANNER`) when `DEV_PROCESS.md` configures
      `pi` for `standard-gates`/`top-gates` with matching explicit model (e.g., `neon`) or
      `inherit`.
    - Non-authoritative (`authoritative: false` + `SELF_CHECK_BANNER`) when `selfCheck: true`, when
      `DEV_PROCESS.md` configures `Backend: claude` for gates, when a mismatched local model (e.g.,
      `litellm/kimi-k3`) is passed for a gate expecting `neon`, when `security-reviewer` passes
      `standard-gates` model instead of `top-gates` model, or when `dev-process` lookup fails.
    - Non-boolean `selfCheck` rejected cleanly.
- [ ] Bump version from `0.23.0` to `0.24.0` in `plugins/dev-team/.claude-plugin/plugin.json` and
      root `package.json`, and update `README.md` status line to `v0.24.0` (decided merge order:
      this slice merges first at `0.24.0`, before `harness-agnostic-model-policy` rebases to
      `0.25.0`).

## Acceptance Criteria

- [ ] All requirements verifiable from code and tests, with zero external runtime dependencies added
      to `plugins/dev-team/pi/dev-team.ts` (erasable TypeScript runnable directly in Node 22+).
- [ ] `claude plugin validate` (both manifests), `shellcheck`, `python3 -m py_compile`,
      `prettier@3.6.2 --check`, full-tree `lesson-lint`, and all 9 test scripts (including
      `pi-adapter.test.sh`) pass.
- [ ] Security boundary verified: a `backend: "pi"` review gate fails closed to
      `authoritative: false` + `SELF_CHECK_BANNER` whenever `selfCheck: true`, model mismatches,
      `security-reviewer` uses a non-`top-gates` model, or `dev-process` fails.
- [ ] Comment/doc lines remain well under code lines in `dev-team.ts`, with no single-use
      one-statement helpers.

## Implementation Plan

Design boundaries:

- Keep Markdown parsing exclusively in `bin/dev-process`; `dev-team.ts` queries
  `bin/dev-process model pi <role>` from the trusted session `defaultCwd` (plus the machine-tier
  `~/.claude/DEV_PROCESS.md` floor when present) via the existing `runCommand` helper with
  `HOOK_TIMEOUT_MS` and parses the three `key=value` output lines.
- Keep `validateRunAgentParams` strict on `effort` (explicit `Set` allowlist) and `selfCheck`
  (`typeof === "boolean"`).
- Keep `buildBackendInvocation` clean by forwarding `effort` only when defined (`--thinking` for
  `pi`, `--effort` for `claude` and `agy`), and never passing `model` when `params.model` is omitted
  or `"inherit"`.
- Decide `authoritative` for review gates in a dedicated focused helper called before formatting
  results so `SELF_CHECK_BANNER` and `details.authoritative` always agree.

## Dependencies

- Blocked by: dev-process-models-section · Blocks: none

## Out of Scope

- Changing `hooks/merge-gate.sh` or `bin/gate-ledger` schema.
- Refactoring `policy.md` or `tpm/SKILL.md` (tracked in `harness-agnostic-model-policy`).
