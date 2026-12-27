# my-dev-team

![CI](https://github.com/ksco92/my-dev-team/actions/workflows/ci.yml/badge.svg)

**Multi-harness AI development workflow: TPM orchestration, tiered implementers, five review gates,
and stack guides; tracker, host, and workspace commands read from DEV_PROCESS.md**

Status (December 2026): active development (v0.35.0); supports Claude Code, Antigravity, Pi, and
Codex.

## Contents

- [Setup and usage](#setup-and-usage)
- [How it works](#how-it-works)
- [Skills and agents](#skills-and-agents)
- [Guard hooks](#guard-hooks)
- [Configuring DEV_PROCESS.md](#configuring-dev_processmd)
- [Review gates and preflight checks](#review-gates-and-preflight-checks)
- [Contributing](#contributing)
- [License](#license)

## Setup and usage

Requires `bash`, `git`, `jq`, `python3` (`3.11+`), `gh` (for GitHub hosts), and `Node 22.6+` (for Pi
and local Prettier checks).

### Claude Code

```bash
claude plugin marketplace add ksco92/my-dev-team
claude plugin install dev-team@ksco92
```

Invoke with `/tpm <task>` (or `/dev-team:tpm <task>`), `/pm`, `/deep-research`, `/audit`, or
`/oss-reviewer`. The built-in `### claude-code` `## Models` default uses `fable` for `orchestrator`
and `cold-reader`; without `fable` enabled, override `## Models` in
`~/.config/dev-team/DEV_PROCESS.md` (see
[`docs/examples/models-routing-examples.md`](docs/examples/models-routing-examples.md)).

### Antigravity

```bash
git clone https://github.com/ksco92/my-dev-team
./my-dev-team/plugins/dev-team/bin/install-agy
```

Invoke with `/tpm <task>`, `/pm`, `/deep-research`, `/audit`, or `/oss-reviewer`.

### Pi

```bash
pi install git:github.com/ksco92/my-dev-team
```

Invoke with `/skill:tpm <task>` (or `/skill:pm`, `/skill:deep-research`, `/skill:audit`,
`/skill:oss-reviewer`).

### Codex

```bash
git clone https://github.com/ksco92/my-dev-team
./my-dev-team/plugins/dev-team/bin/install-codex
```

Approve merged hooks via `/hooks` in Codex before relying on automatic enforcement. Invoke with
`$dev-team:tpm <task>` (or `$dev-team:pm`, `$dev-team:deep-research`, `$dev-team:audit`,
`$dev-team:oss-reviewer`).

See [`docs/reference/harness-setup.md`](docs/reference/harness-setup.md) for update and uninstall
commands, installer flags (`--target`, `--source`, `--codex-home`, `--codex-bin`, `CODEX_BIN`,
`--skip-plugin`), symlink layouts, and Pi `run_agent`/`manage_agents` options.

### First run

Verify which `DEV_PROCESS.md` governs a repository (`<plugin>` is `<clone>/plugins/dev-team` or the
installed plugin directory; with no local or user config, it prints the default):

```bash
<plugin>/bin/dev-process path
# <plugin>/context/dev-process.default.md
```

Run `/tpm Add CSV export to the report command` (using your harness's syntax): it confirms scope,
assumptions, and the slice list first, writes a `docs/plan/<slug>.md` ticket, implements on a branch
or worktree, runs the five review gates, and merges once the ledger passes.

## How it works

The plugin drives a request from clarified scope through vertical-slice tickets, difficulty-tiered
implementation (`trivial`, `low`, `medium`, `high`), deterministic preflight scanning, five review
gates, fix loops, and a hook-enforced merge. Before dispatching, `/tpm` confirms scope, assumptions,
and the numbered slice list (plus a design sketch on `high` slices); it pauses for you on escalation
(`BLOCKED`, three unresolved attempts at `high`, or contradictory findings). Otherwise, it runs
implementation, gates, and merge autonomously unless `CLAUDE.md` or your session prompt disables
auto-merge.

With no local `DEV_PROCESS.md`, the built-in default
([`dev-process.default.md`](plugins/dev-team/context/dev-process.default.md)) uses local
`docs/plan/<slug>.md` tickets, merges local `git` branches into `main` in-place (no host PRs or CI),
runs all five standing gates, targets 95% coverage on new code, and bumps the version per change.

Stack guides in `plugins/dev-team/context/`:
[`cdk-coding-guide.md`](plugins/dev-team/context/cdk-coding-guide.md),
[`cdk-services-coding-guide.md`](plugins/dev-team/context/cdk-services-coding-guide.md),
[`django-coding-guide.md`](plugins/dev-team/context/django-coding-guide.md),
[`npm-publishing-pattern.md`](plugins/dev-team/context/npm-publishing-pattern.md),
[`python-bindings-coding-guide.md`](plugins/dev-team/context/python-bindings-coding-guide.md),
[`python-coding-guide.md`](plugins/dev-team/context/python-coding-guide.md),
[`react-coding-guide.md`](plugins/dev-team/context/react-coding-guide.md), and
[`rust-coding-guide.md`](plugins/dev-team/context/rust-coding-guide.md).

## Skills and agents

### User-facing skills

| Skill                          | What happens when you run it                                                                                                                                                                                                                                                                                                                                                                                                |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `tpm`                          | Confirms scope and assumptions, decomposes work into vertical-slice tickets tagged `trivial`/`low`/`medium`/`high`, dispatches `implementer` in the configured workspace (branch-in-place by default, or worktrees), runs `preflight-scan --scope=diff` and the required review gates, loops fixes with tier escalation, records verdicts in `gate-ledger`, and merges only when the ledger (and CI, when configured) pass. |
| `pm`                           | Interviews you on problem, user, and alternatives, runs web research on competing options, and writes a Product Brief with an MVP recommendation for `tpm` (writes no code or tickets).                                                                                                                                                                                                                                     |
| `deep-research`                | Grounds in local configs and versions first, fans out parallel read-only `researcher` workers, cross-checks claims against primary sources, and returns a cited report (with optional blackboard files for long runs).                                                                                                                                                                                                      |
| `audit`                        | Clones the repo to a scratch copy, runs suites and probes across `economy`, `tests`, `claims`, `surface`, and `cold-read` lenses (invoking `cold-reader` for the README lens), and hands you a numbered decision list without editing the repo.                                                                                                                                                                             |
| `lessons` (plugin maintainers) | Inventories `## Learned patterns` lists and the lesson outbox, checks `lesson-lint` budgets, assigns fold/move/merge/keep/drop decisions with evidence, and prepares one change against this plugin's repository.                                                                                                                                                                                                           |
| `oss-reviewer`                 | Runs `preflight-scan`, inspects `LICENSE` and manifest metadata, applies structural AI-tell checks, and returns a read-only release-readiness report without modifying the repo.                                                                                                                                                                                                                                            |

### Internal skills and agents

Workflows and review gates invoke these behind the scenes (not directly as user slash commands):

- **Internal skills (2):** [`code-health`](plugins/dev-team/skills/code-health/SKILL.md) (code
  economy, YAGNI, comment/docstring budget, and followability) and
  [`readme-writer`](plugins/dev-team/skills/readme-writer/SKILL.md) (README write and anti-drift
  review checklist).
- **Agents (8):** [`implementer`](plugins/dev-team/agents/implementer.md) (end-to-end slice coding
  and tests), [`pr-reviewer`](plugins/dev-team/agents/pr-reviewer.md) (correctness gate),
  [`code-health-reviewer`](plugins/dev-team/agents/code-health-reviewer.md) (economy gate),
  [`oss-readiness-reviewer`](plugins/dev-team/agents/oss-readiness-reviewer.md) (OSS/AI-tell gate),
  [`security-reviewer`](plugins/dev-team/agents/security-reviewer.md) (security gate),
  [`readme-reviewer`](plugins/dev-team/agents/readme-reviewer.md) (README gate),
  [`cold-reader`](plugins/dev-team/agents/cold-reader.md) (read-only first-time README evaluator for
  `audit`), and [`researcher`](plugins/dev-team/agents/researcher.md) (read-only research worker).

## Guard hooks

While the plugin is enabled, `merge-gate.sh` and `attribution-guard.sh` run on every matching shell
command across all repositories (not only during `/tpm`), leaving unrelated commands untouched:

- `merge-gate.sh`: intercepts `gh pr merge`, `gh api` PR merge and GraphQL `mergePullRequest` calls,
  and `git merge`, `git pull`, or `git push` (plus redirected/compound forms); blocks merges to
  `main`/`master` without a passing ledger (unless the resolved process — extracted from committed
  `main`/`master` when present, else user-tier `DEV_PROCESS.md`, else default `shipped` — declares
  `profile: spike` with no gate override, while still requiring green, skipped, or no reported
  checks on `gh` merges) and unsafe pushes to `main`/`master`. Shell constructs the textual matcher
  cannot expand, non-bare binary names, and non-merge/non-push ref updates are not gated; ledger and
  bypass files are writable by the model, so this guards against mistakes rather than a hostile
  model.
- `attribution-guard.sh`: intercepts `git commit|merge|tag` and `gh` PR, issue, and API commands;
  rejects AI-attribution strings inline or in referenced message/body files.
- `verdict-guard.sh`: verifies each review gate's `GATE`/`VERDICT`/`HEAD`/`FINDINGS` block (`PASS`
  requires `0`; `FAIL` requires `>= 1`) via `SubagentStop` on Claude Code and Codex, `run_agent` on
  Pi, or the orchestrator on Antigravity (and Codex when hooks are inactive).

There is no per-repository opt-out: create the owner-only `<ledger-root>/.bypass` file to bypass
`merge-gate.sh` checks (delete it afterwards), or disable or uninstall the plugin to turn off all
hooks. Full rules live in
[`docs/reference/hooks-and-ledger.md`](docs/reference/hooks-and-ledger.md).

## Configuring DEV_PROCESS.md

Lookup order (first match wins):

1. `<repo>/DEV_PROCESS.md` (symlinked repo files ignored).
2. `${DEV_TEAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-team}/DEV_PROCESS.md`
   (`~/.config/dev-team/DEV_PROCESS.md` by default; non-absolute overrides ignored; legacy fallback
   `~/.claude/DEV_PROCESS.md` when `DEV_TEAM_HOME` is unset, empty, or relative).
3. [`plugins/dev-team/context/dev-process.default.md`](plugins/dev-team/context/dev-process.default.md).

The optional `## Models` section inherits independently at section level.

- Contract and template:
  [`plugins/dev-team/context/dev-process-contract.md`](plugins/dev-team/context/dev-process-contract.md),
  [`plugins/dev-team/templates/DEV_PROCESS.md`](plugins/dev-team/templates/DEV_PROCESS.md)
- Examples: [`docs/examples/DEV_PROCESS.github.md`](docs/examples/DEV_PROCESS.github.md),
  [`docs/examples/DEV_PROCESS.asana.md`](docs/examples/DEV_PROCESS.asana.md),
  [`docs/examples/models-routing-examples.md`](docs/examples/models-routing-examples.md)
- CLI helper: `plugins/dev-team/bin/dev-process` (`path`, `show`, `get`, `profile`, `gates`,
  `models`, `models-path`, `model <harness> <role>`).

Set an optional `profile:` in `DEV_PROCESS.md` frontmatter to match repository maturity (omitting it
defaults to `shipped`; graduation is an explicit owner edit):

| Profile   | Default gates                                                                    | Blocking bar                               | Coverage / test floor                 | Graduate when                                                        |
| --------- | -------------------------------------------------------------------------------- | ------------------------------------------ | ------------------------------------- | -------------------------------------------------------------------- |
| `spike`   | None (`NONE`; ledger skipped on `main`/`master`, push and CI guards stay active) | None                                       | Live verification + format/typecheck  | Real users, persisted state, or deployed infrastructure → `mvp`      |
| `mvp`     | `pr-reviewer`, `security-review`                                                 | Critical, Major, and security; Minor noted | 80% coverage on new code, no mutation | Public/OSS release, external API consumers, or stability → `shipped` |
| `shipped` | All five gates                                                                   | Every finding blocks, nits included        | 95%+ coverage standard                | Default maturity stage                                               |

Required gates resolve with precedence `GATE_LEDGER_GATES` > `gates:` > `profile:` (`merge-gate.sh`
extracts repo `DEV_PROCESS.md` only from committed `main` or `master`, never an unmerged PR branch
or working-tree edit; when committed `main`/`master` has none, `dev-process` falls back to user-tier
`DEV_PROCESS.md` and then the plugin default `shipped`; empty or unknown values fail closed with
exit `2`). Override a profile's gate roster via YAML frontmatter:

```yaml
---
tracker: none
host: github
workspace: worktree
merge_method: squash
profile: mvp
gates: pr-reviewer, code-health, security-review
---
```

Override required gates at check time with `GATE_LEDGER_GATES` (see
[`docs/reference/hooks-and-ledger.md`](docs/reference/hooks-and-ledger.md#gate_ledger_gates-gates-and-profile-precedence)).
Under `## Models`, map the eight canonical roles (`orchestrator`, `trivial`, `low`, `medium`,
`high`, `standard-gates`, `top-gates`, `cold-reader`) per harness (`### claude-code`,
`### antigravity`, `### pi`, `### codex`) to `Model`, optional `Effort`, and optional `Backend`; see
[`docs/examples/models-routing-examples.md`](docs/examples/models-routing-examples.md). An optional
`## Experiment` section enables `experiment/<topic>` branches that skip tickets, gates, and CI until
merged back through every gate; omitting it or writing `Not allowed.` keeps it off.

## Review gates and preflight checks

All five gates run on each PR head by default; any finding at any severity blocks merge:

| Gate              | Agent                                                                            | Focus                                                                                                                                                                                                                                                                                                                                                                                                              |
| ----------------- | -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `pr-reviewer`     | [`pr-reviewer.md`](plugins/dev-team/agents/pr-reviewer.md)                       | Acceptance criteria, correctness, bugs, and test coverage.                                                                                                                                                                                                                                                                                                                                                         |
| `code-health`     | [`code-health-reviewer.md`](plugins/dev-team/agents/code-health-reviewer.md)     | Code economy, YAGNI, comment/docstring budget, and followability.                                                                                                                                                                                                                                                                                                                                                  |
| `oss-reviewer`    | [`oss-readiness-reviewer.md`](plugins/dev-team/agents/oss-readiness-reviewer.md) | OSS readiness, license/manifest checks, and structural AI tells.                                                                                                                                                                                                                                                                                                                                                   |
| `security-review` | [`security-reviewer.md`](plugins/dev-team/agents/security-reviewer.md)           | Always `top-gates` (never downgraded or `fable`, whose classifiers can refuse security analysis). Uses Claude Code's built-in `security-review` skill on Claude Code (and Pi `backend: "claude"`, enforcing `opus`). On Antigravity, Pi (`backend: "pi"`), and Codex, `Skill` is not mapped so that built-in skill is unavailable; Codex's `tpm` instructions direct it to run diff vulnerability review directly. |
| `readme-writer`   | [`readme-reviewer.md`](plugins/dev-team/agents/readme-reviewer.md)               | README drift, structure, quickstart verification, and manifest match.                                                                                                                                                                                                                                                                                                                                              |

Detailed references:

- [`docs/reference/preflight-rules.md`](docs/reference/preflight-rules.md): all 26 `preflight-scan`
  rules (`AI001`–`AI011`, `CH001`–`CH008`, `DOC001`–`DOC007`), CLI flags, denylist, and `ponytail:`
  simplification comments (`# ponytail: <simplification>, <upgrade trigger>`).
- [`docs/reference/hooks-and-ledger.md`](docs/reference/hooks-and-ledger.md): `verdict-guard.sh` and
  Pi `verdictValid` failure-mode matrix, `gate-ledger` CLI, history/stats, `GATE_LEDGER_GATES`, and
  `.bypass` mechanics.

## Contributing

Report bugs and open discussions in [GitHub Issues](https://github.com/ksco92/my-dev-team/issues).
See [`AGENTS.md`](AGENTS.md) for local checks and [`DEV_PROCESS.md`](DEV_PROCESS.md) for this
repository's branch, review-gate, and merge workflow. Plugin maintainers use the `lessons` skill to
prune and re-home `## Learned patterns` bullets in this repository.

## License

Apache License 2.0; see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE).
