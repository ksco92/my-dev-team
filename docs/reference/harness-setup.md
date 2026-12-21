# Harness setup and adapter reference

Detailed install, update, and uninstall commands, installer flags, generated layouts, and Pi
extension tool options for all four supported harnesses. For quick-start installation and invocation
syntax, see [`README.md`](../../README.md#setup-and-usage).

## Claude Code

Install from the GitHub marketplace, or pass a local clone path to `marketplace add`:

```bash
claude plugin marketplace add ksco92/my-dev-team
claude plugin install dev-team@ksco92
```

Update or uninstall:

```bash
claude plugin marketplace update ksco92 && claude plugin update dev-team@ksco92
claude plugin uninstall dev-team@ksco92
```

If `fable` is not enabled on your account, override the built-in `### claude-code` `## Models` table
in `~/.config/dev-team/DEV_PROCESS.md` (see
[`docs/examples/models-routing-examples.md`](../examples/models-routing-examples.md)).

## Antigravity

[`plugins/dev-team/bin/install-agy`](../../plugins/dev-team/bin/install-agy) installs without
duplicating shared files:

```bash
git clone https://github.com/ksco92/my-dev-team
./my-dev-team/plugins/dev-team/bin/install-agy
```

### Flags

| Flag             | Default                             | Purpose                                                                                               |
| ---------------- | ----------------------------------- | ----------------------------------------------------------------------------------------------------- |
| `--source <dir>` | `plugins/dev-team/` in this clone   | Path to `plugins/dev-team/` inside the clone (not the repo root).                                     |
| `--target <dir>` | `~/.gemini/config/plugins/dev-team` | Destination Antigravity plugin install directory.                                                     |
| `--uninstall`    | Off                                 | Remove an existing `install-agy` installation (requires the marker file and rejects unmanaged files). |

### Symlinked paths and generated files

- **Symlinked from `--source`:** `skills`, `context`, `bin`, `templates`, `hooks`, and `README.md`.
- **Generated in `--target`:** `plugin.json` (converted from `.claude-plugin/plugin.json`),
  `hooks.json` (`PreToolUse` on `run_command` calling `./hooks/agy-hook.sh merge-gate` with a 60s
  timeout and `attribution-guard` with 10s; `SessionStart` calling
  `./hooks/agy-hook.sh session-context policy`, `process`, and `models --harness antigravity` with
  10s each), `agents/*.md` pointer stubs (`subagent: true`, `mainAgent: false`, mapped Antigravity
  tool names), and `.installed-by-dev-team`.

### Updating and uninstalling Antigravity

`git pull` updates symlinked entries immediately; re-run `install-agy` when agents, frontmatter,
`plugin.json`, or `hooks.json` wiring change. Uninstall with:

```bash
./my-dev-team/plugins/dev-team/bin/install-agy --uninstall
```

Pass `--target <dir>` if you installed to a custom directory.

## Pi

Install from GitHub or a local clone:

```bash
pi install git:github.com/ksco92/my-dev-team
pi install /path/to/clone
```

Update or uninstall using the same source you installed:

```bash
pi update git:github.com/ksco92/my-dev-team
pi remove git:github.com/ksco92/my-dev-team
```

Root [`package.json`](../../package.json) registers `./plugins/dev-team/skills` and the extension
[`plugins/dev-team/pi/dev-team.ts`](../../plugins/dev-team/pi/dev-team.ts), which delegates:

- `before_agent_start`: `session-context.sh` (`policy`, `process`, `models --harness pi`).
- `tool_call` on `bash`: `merge-gate.sh` (60s) and `attribution-guard.sh` (10s), failing closed if
  `jq` is absent.
- `session_shutdown`: cancels and settles running background jobs.

### `run_agent` options

`run_agent` runs one canonical agent from `plugins/dev-team/agents/*.md` over `pi`, `claude`, `agy`,
or `codex`:

| Parameter        | Required | Details                                                                                                                                                                                                                         |
| ---------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `agent`          | Yes      | `implementer`, `pr-reviewer`, `code-health-reviewer`, `oss-readiness-reviewer`, `security-reviewer`, `readme-reviewer`, `cold-reader`, or `researcher`.                                                                         |
| `prompt`         | Yes      | Task brief for the subagent.                                                                                                                                                                                                    |
| `backend`        | Gates    | `"pi"`, `"claude"`, `"agy"`, or `"codex"`. Required for the five review-gate agents; defaults to `"pi"` for `implementer`, `cold-reader`, and `researcher`.                                                                     |
| `cwd`            | No       | Working directory (defaults to the session cwd).                                                                                                                                                                                |
| `model`          | No       | Override model. On `claude`, alias-only (`haiku`, `sonnet`, `opus`, `fable`; `security-reviewer` requires `opus`, gates reject `haiku`, only `cold-reader` allows `fable`). On `pi`/`agy`/`codex`, `"inherit"` omits `--model`. |
| `effort`         | No       | `off`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`, or `ultra`.                                                                                                                                                          |
| `selfCheck`      | No       | Boolean; when `true` on a review-gate agent, marks the run non-authoritative regardless of `## Models`.                                                                                                                         |
| `async`          | No       | Boolean; when `true`, runs in the background (up to 16 concurrent, 64 stored) and returns a `jobId` immediately, delivering completion via `sendMessage`.                                                                       |
| `timeoutSeconds` | No       | Finite number `> 0` and `<= 3600` (default `600`).                                                                                                                                                                              |

Backend notes:

- `pi` runs read-only agents without `edit`/`write` and `cold-reader` without `bash`. On
  `backend: "pi"`, `authoritative` is `false` unless `selfCheck` is unset/`false` and
  `model`/`effort` match `## Models` (`standard-gates` or `top-gates`; `top-gates` only for
  `security-reviewer`).
- `agy` passes `--mode plan` for read-only agents (`auto` for `implementer`); `codex` passes
  `--sandbox read-only` (`workspace-write` for `implementer`) and resolves the binary via
  `CODEX_BIN`, `PATH`, then macOS
  `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`.
- When a review-gate run exits `0`, `run_agent` validates its verdict block with `verdict-guard.sh`
  and sets `details.verdictValid` (plus `details.verdictError` on failure); see
  [`docs/reference/hooks-and-ledger.md#verdict-guard`](hooks-and-ledger.md#verdict-guard).

### `manage_agents` options

Implemented in [`plugins/dev-team/pi/job-manager.ts`](../../plugins/dev-team/pi/job-manager.ts) for
background jobs started with `async: true`:

| Parameter        | Required | Details                                                                                                               |
| ---------------- | -------- | --------------------------------------------------------------------------------------------------------------------- |
| `action`         | Yes      | `"list"`, `"wait"`, or `"cancel"`.                                                                                    |
| `jobId`          | No       | Optional job ID; when omitted, applies to all tracked jobs (`list`) or all running jobs (`wait`, `cancel`).           |
| `timeoutSeconds` | No       | Optional wait timeout (`> 0` and `<= 3600`); timing out returns running status without cancelling the background job. |

## Codex

[`plugins/dev-team/bin/install-codex`](../../plugins/dev-team/bin/install-codex) installs agents,
lifecycle hooks, and (unless `--skip-plugin` is passed) the marketplace plugin:

```bash
git clone https://github.com/ksco92/my-dev-team
./my-dev-team/plugins/dev-team/bin/install-codex
```

### Flags and environment variables

| Flag / env var       | Default                           | Purpose                                                                                                                                                      |
| -------------------- | --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `--source <dir>`     | `plugins/dev-team/` in this clone | Path to `plugins/dev-team/` inside the clone (not the repo root).                                                                                            |
| `--codex-home <dir>` | `$CODEX_HOME`, else `~/.codex`    | Target Codex home directory.                                                                                                                                 |
| `--codex-bin <path>` | `CODEX_BIN`, `PATH`, app bundle   | Explicit path to the `codex` binary; overrides `CODEX_BIN`, `PATH`, and macOS `/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex`.            |
| `CODEX_BIN`          | Unset                             | Environment override for the `codex` executable path (used when `--codex-bin` is omitted).                                                                   |
| `--skip-plugin`      | Off                               | Skip `codex plugin marketplace add` / `codex plugin add` on install, or `codex plugin remove dev-team@ksco92` on uninstall (installs only hooks and agents). |
| `--uninstall`        | Off                               | Remove managed agents, managed hook entries, manifest, and registered plugin (unless `--skip-plugin`).                                                       |

### Generated files and hook approval

- Writes `$CODEX_HOME/agents/*.toml` (`sandbox_mode = "workspace-write"` for `implementer` and any
  agent with `Write`/`Edit`/`MultiEdit`; `"read-only"` otherwise).
- Merges hooks into `$CODEX_HOME/hooks.json` via `hooks/codex-hook.sh`, preserving unrelated user
  hooks: `PreToolUse` on `Bash` (`merge-gate` 60s, `attribution-guard` 10s), `SubagentStop`
  (`verdict-guard` 10s), and `SessionStart` (`session-context policy`, `process`,
  `models --harness codex`, 10s each).
- Tracks managed state in `$CODEX_HOME/.dev-team-codex-manifest.json`.
- Registers `dev-team@ksco92` using
  [`.agents/plugins/marketplace.json`](../../.agents/plugins/marketplace.json) unless
  `--skip-plugin` is passed.
- Approve the merged hooks via `/hooks` in Codex before relying on automatic enforcement.

### Updating and uninstalling Codex

After `git pull`, re-run `install-codex` to refresh cached plugin files, `agents/*.toml`, and
`hooks.json`. Uninstall with:

```bash
./my-dev-team/plugins/dev-team/bin/install-codex --uninstall
```

Pass `--skip-plugin` to skip `codex plugin remove dev-team@ksco92`, or `--codex-home <dir>` /
`--codex-bin <path>` if used at install. On uninstall, `hooks.json` is deleted only if the installer
created it and no unrelated hooks remain.
