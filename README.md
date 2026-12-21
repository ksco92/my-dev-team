# my-dev-team

![CI](https://github.com/ksco92/my-dev-team/actions/workflows/ci.yml/badge.svg)

Multi-harness AI development workflow: TPM orchestration, tiered implementers, five review gates,
and stack guides; tracker, host, and workspace commands read from DEV_PROCESS.md

It reads `DEV_PROCESS.md` from the repository root, then
`${DEV_TEAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-team}/DEV_PROCESS.md`
(`~/.config/dev-team/DEV_PROCESS.md` by default; non-absolute overrides ignored; falling back to
legacy `~/.claude/DEV_PROCESS.md` when `DEV_TEAM_HOME` is unset, empty, or relative), then the
built-in default.

Status (December 2026): active development (v0.34.3); supports Claude Code, Antigravity, Pi, and
Codex.

## Contents

- [Installation](#installation)
- [Usage](#usage)
- [DEV_PROCESS.md](#dev_processmd)
- [Review gates](#review-gates)
- [Verdict guard](#verdict-guard)
- [Preflight scan](#preflight-scan)
- [Gate ledger](#gate-ledger)
- [Contributing](#contributing)
- [License](#license)

## Installation

### Claude Code

From this marketplace:

```
claude plugin marketplace add ksco92/my-dev-team
claude plugin install dev-team@ksco92
```

Or from a local clone, kept current with `git pull`:

```
claude plugin marketplace add /path/to/clone
```

### Antigravity

Clone this repository once and run the adapter installer:

```
git clone https://github.com/ksco92/my-dev-team
./my-dev-team/plugins/dev-team/bin/install-agy
```

`install-agy` installs into `~/.gemini/config/plugins/dev-team` (override with `--target <dir>`) by
symlinking `skills/`, `context/`, `bin/`, `templates/`, `hooks/`, and `README.md` directly to your
local clone and generating only the thin Antigravity `plugin.json`, `hooks.json` (wired through
`hooks/agy-hook.sh`), and `agents/*.md` pointer stubs. Edits to symlinked files and `git pull`
updates take effect in both Claude Code and Antigravity immediately with no duplicated files; re-run
`install-agy` when agents are added, removed, or have their frontmatter changed, when `plugin.json`
changes, or when `hooks.json` wiring in `install-agy` changes. Pass `--uninstall` to remove it
cleanly.

### Pi

Install the root native Pi package (`package.json`) from a local clone:

```
pi install /path/to/clone
```

Or directly from GitHub:

```
pi install git:github.com/ksco92/my-dev-team
```

The package registers [`plugins/dev-team/pi/dev-team.ts`](plugins/dev-team/pi/dev-team.ts) and
exposes [`plugins/dev-team/skills/`](plugins/dev-team/skills/). The extension delegates session
context (`session-context.sh`) and Bash guards (`merge-gate.sh`, `attribution-guard.sh`) to the
canonical hooks and provides the `run_agent` and `manage_agents` tools (see [Usage](#usage)).

### Codex

Clone this repository once and run the Codex installer:

```
git clone https://github.com/ksco92/my-dev-team
./my-dev-team/plugins/dev-team/bin/install-codex
```

`install-codex` generates `$CODEX_HOME/agents/*.toml` (`$CODEX_HOME` defaults to `~/.codex`), merges
dev-team hooks into `$CODEX_HOME/hooks.json` (wired through `hooks/codex-hook.sh`), and registers
`dev-team@ksco92` for the ChatGPT macOS app / Codex Plugins UI via
[`.agents/plugins/marketplace.json`](.agents/plugins/marketplace.json) and
[`plugins/dev-team/.codex-plugin/plugin.json`](plugins/dev-team/.codex-plugin/plugin.json). Approve
the merged hooks via `/hooks` inside Codex. After `git pull`, re-run `install-codex` to refresh the
versioned plugin cache, `agents/*.toml`, and `hooks.json`. Flags: `--codex-home <dir>`,
`--codex-bin <path>`, `--source <dir>`, `--skip-plugin`, and `--uninstall`.

## Usage

In Claude Code or Antigravity, open a repository and invoke a skill directly:

```
/tpm Add CSV export to the report command
```

Other entry points are `/pm` (product brief), `/deep-research` (technical research), `/audit`
(repository audit), and `/lessons` (pattern distribution).

In Pi, invoke a skill with `/skill:tpm` (or `/skill:deep-research`, etc.) or delegate a canonical
agent through the registered `run_agent` tool (pass `async: true` for non-blocking background
execution, and use `manage_agents` to `list`, `wait`, or `cancel` jobs):

```
/skill:tpm Add CSV export to the report command
```

Use `backend: "pi"` for local subagents (`implementer`, `cold-reader`, `researcher`), pre-submission
self-checks (`selfCheck: true`), or authoritative merge-blocking review gates when `DEV_PROCESS.md`
configures `pi` under `## Models`; use `backend: "claude"`, `backend: "agy"`, or `backend: "codex"`
for cross-harness authoritative gates.

In Codex or the ChatGPT macOS app, invoke skills with `$dev-team:tpm` or `$dev-team:deep-research`
(or mention `@dev-team`).

## DEV_PROCESS.md

`DEV_PROCESS.md` holds every tracker, code-host, experiment, and workspace command the skills and
agents run; they carry no commands of their own, and a lesson true only on a GitHub host keeps its
command and says so. The operations it covers, and the forms the merge hook guards, are listed in
`plugins/dev-team/context/dev-process-contract.md`; a blank copy is
`plugins/dev-team/templates/DEV_PROCESS.md`, with examples in `docs/examples/DEV_PROCESS.github.md`,
`docs/examples/DEV_PROCESS.asana.md`, and
[`docs/examples/models-routing-examples.md`](docs/examples/models-routing-examples.md). Run
`plugins/dev-team/bin/dev-process` with no arguments for its usage.

An optional `## Models` section maps eight canonical roles (`orchestrator`, `trivial`, `low`,
`medium`, `high`, `standard-gates`, `top-gates`, `cold-reader`) per harness (`### claude-code`,
`### antigravity`, `### pi`, `### codex`, or custom names) to `Model`, optional `Effort`, and
optional `Backend`. It inherits independently at section level (`<repo>/DEV_PROCESS.md` ->
`${DEV_TEAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-team}/DEV_PROCESS.md` (non-absolute
overrides ignored; legacy `~/.claude/DEV_PROCESS.md` fallback when `DEV_TEAM_HOME` is unset, empty,
or relative) -> `plugins/dev-team/context/dev-process.default.md`), is injected per active harness
by `session-context.sh models --harness <name>`, and can be queried with `dev-process models`,
`dev-process models-path`, and `dev-process model <harness> <role>`. Subagents and gates stay inside
the active harness by default; cross-harness delegation runs only when a row's `Backend` names
another harness.

The Experiment section turns on an experiment mode when the owner asks for one: slice branches are
merged into one experiment branch with no tickets, change requests, gates, tests, or CI, and its
Results row names where raw data, logs, and the report live. The work re-enters the trunk as one
gated change; a file whose section is absent or reads `Not allowed.` keeps the mode off.

## Review gates

All five gates run in parallel on every PR head (narrowable per repository via the optional `gates:`
frontmatter key in `DEV_PROCESS.md`), and any finding at any severity blocks merge:

| Gate              | Agent                                                                            | Checks                                                                                                                                                                        |
| ----------------- | -------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `pr-reviewer`     | [`pr-reviewer.md`](plugins/dev-team/agents/pr-reviewer.md)                       | Acceptance criteria, diff correctness, bugs, and test coverage.                                                                                                               |
| `code-health`     | [`code-health-reviewer.md`](plugins/dev-team/agents/code-health-reviewer.md)     | Code economy, YAGNI, comment/docstring budget, and structural followability.                                                                                                  |
| `oss-reviewer`    | [`oss-readiness-reviewer.md`](plugins/dev-team/agents/oss-readiness-reviewer.md) | Open-source readiness, license/manifest signals, and structural AI tells.                                                                                                     |
| `security-review` | [`security-reviewer.md`](plugins/dev-team/agents/security-reviewer.md)           | Vulnerability and untrusted-input audit on the PR diff (`security-review` skill on Claude Code; direct diff audit on Codex; always runs at `top-gates`; Opus on Claude Code). |
| `readme-writer`   | [`readme-reviewer.md`](plugins/dev-team/agents/readme-reviewer.md)               | README drift, structure, quickstart verification, and manifest triple-match.                                                                                                  |

## Verdict guard

Under Claude Code, the plugin registers a `SubagentStop` hook that refuses a review gate's first
stop when its final message lacks the verdict block, reports a mismatched `GATE:` name for that
subagent, or reports an inconsistent `VERDICT:`/`FINDINGS:` pair (`PASS` requires `0`, `FAIL`
requires `>= 1`), and asks it to resend once. Under Antigravity (which has no `SubagentStop` event),
the orchestrator verifies the same verdict block before calling `gate-ledger record`. Under Pi,
`run_agent` validates review-gate output on exit code `0` by invoking `verdict-guard.sh` (failing
closed with `verdictValid: false` when output is empty or `jq` is absent on `PATH`), reports
`verdictValid`, and prepends a violation banner when invalid. Under Codex, `install-codex` registers
`SubagentStop` via `codex-hook.sh verdict-guard` in `$CODEX_HOME/hooks.json`; when hooks are not
active or trusted, the orchestrator verifies the verdict block before calling `gate-ledger record`.
The block is the one the five reviewer agent files under
[`plugins/dev-team/agents/`](plugins/dev-team/agents/) require. Under Claude Code's and Codex's
`SubagentStop` hooks,
[`plugins/dev-team/hooks/verdict-guard.sh`](plugins/dev-team/hooks/verdict-guard.sh) needs `jq` and
does nothing without it; the exact patterns are defined in that script.

## Preflight scan

`plugins/dev-team/bin/preflight-scan` runs deterministic checks (`AI001`–`AI011`, `CH001`–`CH008`,
`DOC001`–`DOC007`) over a diff (`--scope=diff`) or tracked tree (`--scope=full`), including
extensionless `#!` Python/shell scripts for source rules; `/tpm` runs `--scope=diff` before spawning
the five gates so mechanical defects are caught before semantic review.

| Code     | Checks                                                                                                                                                                                                                                                          |
| -------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `AI001`  | Task/PR-referential leftovers in non-test source (e.g., `§N`, `per the brief`, `this PR lands`, `for issue #N`, `generated by claude`).                                                                                                                         |
| `AI002`  | Comment crumbs (`TODO`, `FIXME`, `XXX`, `HACK`, `DEFERRED`, `future PR`, `v2 lift`) in non-test source.                                                                                                                                                         |
| `AI003`  | Chat leaks or step narration in comments, or status-emoji `print`/log calls in non-test source.                                                                                                                                                                 |
| `AI004`  | AI-slop prose vocabulary (`delve`, `tapestry`, `landscape`, `testament`, `vibrant`, `pivotal`, `nuanced`, `seamless`, `robust and`, `comprehensive and`) in `README.md`.                                                                                        |
| `AI005`  | Committed coding-agent transcripts (`.specstory/history/**/*.md`, `.aider.input.history`, `.aider.chat.history.md`, `.claude/projects/**/*.jsonl`, `.codex/rollout*.jsonl`, `.codex/sessions/`, `.cursor/chats/`, `.windsurf/history/`, `.continue/sessions/`). |
| `AI006`  | Committed build or cache artifacts (`htmlcov/`, `.coverage`, `coverage.xml`, `*.egg-info/`, `node_modules/`, `.next/`, `__pycache__/`, `.pytest_cache/`, `.mypy_cache/`).                                                                                       |
| `AI007`  | Personal `/Users/`, `/home/`, `C:\Users\`, or Homebrew/Cellar paths in non-test source or config files.                                                                                                                                                         |
| `AI008`  | Placeholder text (`TODO`, `WIP`, `Coming soon`, `Lorem ipsum`, `XXX`, `<placeholder>`) in `README.md`, or placeholder `author`/`maintainer` metadata in configs.                                                                                                |
| `AI009`  | JS/TS, Prettier, or Python linter/test configs present when matching supported files are absent (`--scope=full`).                                                                                                                                               |
| `AI010`  | Terms matching optional repo-local denylist `.dev-team/public-surface-deny.txt` (falling back to `.claude/public-surface-deny.txt`) in tracked files.                                                                                                           |
| `AI011`  | Em-dash density in `README.md` or `docs/`/`doc/` Markdown with >= 100 prose words (target <= 0.8, max 1.5 per 100 words).                                                                                                                                       |
| `CH001`  | Comment/docstring prose over 40% of non-blank lines in files with >= 20 non-blank lines (`.py`, extensionless `#!` Python scripts, and non-test JS/TS/Rust/Go).                                                                                                 |
| `CH002`  | Documented-absence claims (`# Panics: never`, `:raises ...: none`/`nothing`/`never`, `# Errors` with `never fails`) in non-test source.                                                                                                                         |
| `CH003`  | Persuasion or defense phrasing in non-test source comments (e.g., `deliberately`, `critically`, `faithful`, `not a gap`).                                                                                                                                       |
| `CH004`  | Rustdoc intra-doc link syntax (``[`crate::...`]``) in Markdown prose, `.py` source, or extensionless `#!` Python scripts.                                                                                                                                       |
| `CH005`  | `ponytail:` marker comments in non-test source missing `, <upgrade trigger>`.                                                                                                                                                                                   |
| `CH006`  | Duplicate top-level `test_*` definitions in a Python test module.                                                                                                                                                                                               |
| `CH007`  | Test-evidence claims (`confirmed empirically`, `verified against`) in non-test comments, or ordinal sibling-test references (`the previous test`, `the test above`, `the test below`) in comments.                                                              |
| `CH008`  | Identical top-level non-`test_*` helpers (>= 4 statements and >= 8 lines) across `.py` test files (excluding `conftest.py`; `.py`-only).                                                                                                                        |
| `DOC001` | Duplicate Markdown headings (case- and whitespace-normalized) within a file.                                                                                                                                                                                    |
| `DOC002` | Broken relative Markdown links pointing outside the repo or to missing files.                                                                                                                                                                                   |
| `DOC003` | Missing or non-SPDX root license file, unfilled `<COPYRIGHT HOLDER>`, or manifest `license` mismatch.                                                                                                                                                           |
| `DOC004` | Missing GitHub Actions CI status badge in root `README.md` when a workflow references `main`.                                                                                                                                                                   |
| `DOC005` | Stale `Status (<Month> <YYYY>):` date (> 90 days) or `vX.Y.Z` drift against manifests in root `README.md`.                                                                                                                                                      |
| `DOC006` | Manifest `description` mismatch against root `README.md` intro paragraphs (before the first `##` heading).                                                                                                                                                      |
| `DOC007` | Root `README.md` structure: missing ToC at >= 100 lines, `## License` not last `##` heading, or > 7 intro badges.                                                                                                                                               |

## Gate ledger

`plugins/dev-team/bin/gate-ledger` records each review gate's verdict per change with atomic locked
writes for the merge hook to check; run it with no arguments for its commands and arguments.
`check --repo-dir <dir>` reads the optional `gates:` override (see [Review gates](#review-gates)).
The ledger root is `GATE_LEDGER_ROOT`, else `$DEV_TEAM_HOME/gate-ledger`, else
`${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/gate-ledger` (`~/.config/dev-team/gate-ledger` by
default; non-absolute overrides ignored, with legacy `~/.claude/gate-ledger` fallback for reads and
reset when `GATE_LEDGER_ROOT` and `DEV_TEAM_HOME` are unset, empty, or relative). A change's ledger
is `<root>/<repo-slug>/<id>.json`, where the slug is the repo key with a leading `/` removed and
each `/` or `:` replaced by `__`.

Every record is also appended as one JSON line to `<root>/<repo-slug>/<id>.history.jsonl`, which a
record at a new head and `reset` leave alone. `stats [<repo-key>]` reads the history files under the
ledger root (plus legacy `~/.claude/gate-ledger` when both overrides are unset, empty, or relative),
or the one repository's, and prints two tab-separated tables: per gate, the records, the records
that are not `PASS` with zero findings (`not_clean`), and the findings; per change, the distinct
heads, the records, and the findings. It prints `no history` when there is none.

## Contributing

Report bugs and open feature discussions in
[GitHub Issues](https://github.com/ksco92/my-dev-team/issues). See [`AGENTS.md`](AGENTS.md) for
local validation checks and [`DEV_PROCESS.md`](DEV_PROCESS.md) for the branch, review-gate, and
merge workflow.

## License

Apache License 2.0; see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
