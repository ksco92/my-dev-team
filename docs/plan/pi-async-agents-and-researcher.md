---
difficulty: high
priority: p1
status: done
---

# Add `researcher` Agent and Async Non-Blocking Pi Subagent Execution

## Context

In Pi, `run_agent` currently blocks the main turn until the child process exits and exposes only
`implementer`, the five review gates, and `cold-reader`. Adding a harness-agnostic read-only
`researcher` agent plus non-blocking background execution (`async: true`), completion wakeups via
`pi.sendMessage`, `manage_agents`, and `session_shutdown` cleanup enables parallel research and
delegation without freezing the main session.

## Requirements

- [x] Add `plugins/dev-team/agents/researcher.md`:
  - Strictly read-only (`tools: Read, Glob, Grep, Bash, WebFetch, WebSearch`), with no `Write`,
    `Edit`, `MultiEdit`, `memory:`, or pinned `model:` in frontmatter so every harness inherits or
    routes via `## Models`.
  - Instructs the worker to answer one focused technical question from local files, bounded
    read-only commands, or web sources, cite `file:line` or URLs, separate verified facts from
    unresolved gaps, never modify files or git state, and return a concise <=1.5k-token brief.
- [x] Update `plugins/dev-team/pi/dev-team.ts`:
  - Add `"researcher"` to `CANONICAL_AGENTS` and `READ_ONLY_AGENTS`: defaults to `backend: "pi"`,
    non-gate (`authoritative: false`, no `SELF-CHECK ONLY` banner, no verdict guard), read-only
    across all four backends (`pi`, `claude`, `agy`, `codex`), and rejects `"fable"` on `claude`.
  - Add optional `async?: boolean` (default `false`) to `RUN_AGENT_SCHEMA` and
    `validateRunAgentParams` (reject non-boolean values).
  - Preserve existing synchronous blocking behavior when `async` is `false` or omitted.
  - When `async: true`:
    - Validate parameters, agent definition, and backend invocation synchronously before spawning.
    - Enforce `MAX_CONCURRENT_JOBS = 16` (rejecting with a clear message naming `manage_agents` when
      at capacity) and prune oldest terminal jobs when stored jobs would exceed
      `MAX_STORED_JOBS = 64`.
    - Spawn the child process with a per-job `AbortController` decoupled from the launch tool call's
      `signal`, store a `JobRecord` in an extension-scoped `Map`, and return immediately with
      `jobId`, `status: "running"`, `agent`, and `backend`.
    - On completion, compute terminal state (`completed`, `failed`, `timed_out`, `aborted`), run
      `validateGateVerdict` for review gates on exit code `0`, format the result identically to
      synchronous mode, store it on the job record, and if not cancelled or shutting down deliver it
      to the main session via `pi.sendMessage`
      (`{ customType: "dev-team-agent-result", content, display: true, details }`,
      `{ triggerTurn: true, deliverAs: "followUp" }`) guarded in `try/catch`.
  - Register a `manage_agents` tool
    (`{ action: "list" | "wait" | "cancel", jobId?: string, timeoutSeconds?: number }`):
    - Validate `action`, `jobId` (non-empty string, must exist in tracked jobs), and
      `timeoutSeconds` (finite number `> 0` and `<= MAX_AGENT_TIMEOUT_SECONDS`).
    - `list`: without `jobId`, summarize all tracked jobs; with `jobId`, return that job's full
      stored output/error and details.
    - `wait`: await `jobId` (or all currently running jobs when `jobId` is omitted), honoring
      `signal` and optional `timeoutSeconds` without cancelling the underlying job when a wait times
      out or is aborted.
    - `cancel`: abort `jobId` (or all currently running jobs when `jobId` is omitted) via its
      `AbortController` (killing its process tree), suppress its wakeup message, and report status.
  - Register `pi.on("session_shutdown", ...)` to mark shutdown, abort every still-running background
    job's process tree, and suppress pending wakeup messages.
- [x] Update tests:
  - `plugins/dev-team/tests/pi-adapter.test.sh`: cover `researcher` across all four backends,
    `async: true` launch/parallelism/completion wakeup/review-gate verdict validation/capacity cap/
    terminal pruning/non-boolean rejection, `manage_agents` (`list`, `wait`, `cancel`, wait timeout,
    wait abort, unknown `jobId`, invalid params), and `session_shutdown` cleanup + wakeup
    suppression.
  - `plugins/dev-team/tests/codex-adapter.test.sh`: include `"researcher"` in `expected_ro` so
    `sandbox_mode = "read-only"` is asserted.
  - `plugins/dev-team/tests/agy-adapter.test.sh`: assert generated `researcher.md` stub is read-only
    (`tools: [read_file, run_command, manage_task, search_web]`) and omits `model:`.
- [x] Update docs and manifests:
  - `plugins/dev-team/skills/tpm/SKILL.md`: note `async: true` and `manage_agents` under Pi
    delegation.
  - `README.md`: document `researcher`, `async: true`, and `manage_agents` in the Pi sections and
    update status line to `v0.33.0`.
  - Bump version from `0.32.0` to `0.33.0` in `plugins/dev-team/.claude-plugin/plugin.json`,
    `plugins/dev-team/.codex-plugin/plugin.json`, and root `package.json`.

## Acceptance Criteria

- [x] All requirements verifiable from code and tests; `plugins/dev-team/pi/dev-team.ts` remains
      erasable TypeScript runnable directly in Node 22+ with zero runtime dependencies.
- [x] All non-eval local checks in `AGENTS.md` pass (`claude plugin validate` on both manifests,
      `shellcheck`, `python3 -m py_compile`, `prettier@3.6.2 --check`, all 11 test scripts, and
      `lesson-lint`) plus `plugins/dev-team/bin/preflight-scan --scope=diff --base origin/main`.
- [x] Background jobs run concurrently without blocking the main turn, wake the main session via
      `pi.sendMessage` on completion, and leave zero surviving child processes after `cancel` or
      `session_shutdown`.
- [x] Comment/doc lines stay well under code lines in touched source files, with no single-use
      one-statement helpers.

## Implementation Plan

Design boundaries:

- Keep job state encapsulated in a small manager object created inside `devTeamExtension` (per
  extension instance, avoiding module-global cross-test leakage).
- Reuse `runCommand`, `buildBackendInvocation`, `resolveGateAuthoritative`, `validateGateVerdict`,
  and `formatRunAgentResult` across both synchronous and asynchronous paths so gate security and
  formatting never diverge.
- Keep `wait` non-destructive: racing the job completion promise against a wait timeout or
  `AbortSignal` resolves or rejects the `wait` call without aborting the job's own
  `AbortController`.
- Use an explicit `suppressedWakeup` flag (set by `cancel` and `session_shutdown`) checked right
  before `pi.sendMessage` so late exit events never wake a cancelled or shutting-down session.

## Dependencies

- Blocked by: none · Blocks: research-skill-and-blackboard

## Out of Scope

- The `/research` skill and blackboard templates (covered by `research-skill-and-blackboard`).
- Changing the eight-role `## Models` schema in `DEV_PROCESS.md` (`researcher` routes via `high` or
  inherits).
