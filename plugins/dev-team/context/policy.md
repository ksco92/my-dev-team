# Personal coding guides

Stack guides live in `${CLAUDE_PLUGIN_ROOT}/context/`. Read the matching guide before writing or
reviewing code in that stack; treat it as authoritative:

<!-- prettier-ignore -->
| Task involves | Read first |
| --- | --- |
| Python | `python-coding-guide.md` |
| Django / Django REST Framework | `django-coding-guide.md`, with the Python guide |
| A native extension's Python face (maturin / PyO3) | `python-bindings-coding-guide.md`, with the Python guide |
| Rust | `rust-coding-guide.md` |
| AWS CDK / infrastructure-as-code | `cdk-coding-guide.md`, with `cdk-services-coding-guide.md` for Glue, Lake Formation, CloudTrail, CloudFront, Step Functions or EventBridge |
| React / frontend TypeScript | `react-coding-guide.md` |
| npm publishing / CI-CD / version bumps / badges | `npm-publishing-pattern.md` |
| Spawning or acting as an implementer-type subagent | `agent-baseline.md` |
| Writing or reviewing code in any language (comments, docstrings, helpers) | `agent-baseline.md`, section "Comment, docstring, and helper budget" |

Main-session coding follows the same guides as implementers. The budget section binds every stack:
prose sized to the item, tests as the only evidence, no single-use one-statement helpers.

## Repository policy

Trunk protection and how a change reaches the trunk are stated in the code-host section of the
resolved `DEV_PROCESS.md`; the plugin default is tracker-less and merges a local branch into `main`.

## Agentic dev workflow & merge policy

Pipeline: `/tpm` intake → plan → slices tagged `trivial`/`low`/`medium`/`high` → matching
implementer → PR → profile review gates → fix-until-clean → merge. Procedure: `tpm`; policy: here.

**Lifecycle profiles.** Optional `profile:` in `DEV_PROCESS.md` (`spike`|`mvp`|`shipped`, default
`shipped`) scales tickets, coverage, and gates (`GATE_LEDGER_GATES > gates: > profile:`;
`dev-process-contract.md`): `spike` skips ledger gates on `main`/`master` without override (push and
CI guards stay active); `mvp` runs `pr-reviewer` + `security-review` (80% coverage,
Critical/Major/security block); `shipped` runs all five (95%+, blocking findings block; subjective
`NITS` do not).

**Tiered delegation.** Difficulty sets spec depth and resolves `(Model, Effort, Backend)` from the
active harness's `## Models` table (injected at SessionStart; see `dev-process-contract.md`). Stay
in the active harness; cross only when `Backend` names another.

- `trivial` → `trivial` row; closed-world ticket. On a local/non-SOTA model distinct from the gate
  tier, use two-step pre-flight: pass tests, lint, and `preflight-scan --scope=diff`, commit
  locally, and return before pushing; TPM runs non-authoritative self-checks and resumes to push and
  open the PR. Otherwise dispatch directly.
- `low` → `implementer` at `low`, recipe issue (tag sets spec depth even on shared models).
- `medium` → `implementer` at `medium`.
- `high` → `implementer` at `high`.
- Reviewer ≥ implementer. Gates use `standard-gates` (`oss-reviewer`, `readme-writer`,
  `code-health`, `pr-reviewer` on `trivial`/`low`/`medium`) and `top-gates` (`pr-reviewer` on `high`
  or top-tier PRs; `security-review` always, never downgraded).
- Auto-escalate `trivial → low → medium → high` via each tier's row (model- or effort-tiered);
  local/non-SOTA `trivial` moves to `low` on strike 1 (re-tagged; `tpm` 5.2). Misclassified
  difficulty is the main risk; escalation is the valve.
- Explorers/planners use `high`; `cold-reader` uses its own row.

**Main-thread context.** Delegate decomposable exploration (multi-file surveys, long specs or
papers, verbose logs or profiles) to parallel read-only `researcher` workers returning cited briefs;
flush durable facts to disk and compact or branch (Pi `/tree`) well before auto-compaction (see
`skills/deep-research/SKILL.md`).

**Model policy.**

- Main session uses `orchestrator`. On Claude Code, `fable` is a subagent only as `audit`'s
  `cold-reader` (read-only, never a gate or implementer).
- Alias harnesses (Claude Code: `haiku`, `sonnet`, `opus`, `fable`) use aliases only in frontmatter,
  per-call `model`, and `claude -p --model`; versioned Claude ids are defects. Others (Pi:
  `litellm/kimi-k3`) use provider/model ids or `inherit` plus optional `Effort`.
- Frontmatter carries Claude Code's top tier (`opus`: `implementer`, `pr-reviewer`,
  `security-reviewer`; `sonnet`: other gates; `fable`: `cold-reader`); route per call from
  `## Models`. Never pin models in skills or set `CLAUDE_CODE_SUBAGENT_MODEL`.
- Record `gate-ledger` `<model>` as `<model>@<effort>` when set (else `<model>`), keeping reviewer
  tiers auditable on shared models.
- `high` and `top-gates` are top tiers. Model restrictions are owner decisions recorded here only.

**Workspaces.** Where each implementation, fix round, and reviewer probe runs is stated in the
workspace section of the resolved `DEV_PROCESS.md`; the plugin default is branch-in-place and
tracker-less.

**Merge authority and gating.**

- The `tpm` orchestrator alone merges; implementers and reviewers never do.
- The merge gate is a mechanism, not a verdict: `hooks/merge-gate.sh` (PreToolUse,
  `hooks/hooks.json`) refuses guarded merge forms unless `bin/gate-ledger` shows every required gate
  (`dev-process gates` from `main`/`master`, else user-tier, else `shipped`; `profile=spike` without
  override skips ledger checks with a stderr notice) PASS with zero findings at head
  (`context/dev-process-contract.md`). Each record names model and `reviewed_head`;
  `gate-ledger carry` advances clean PASS/0 verdicts fail-closed across doc/test/clean-rebase deltas
  and drops invalidated gates. It also refuses a `git push` of any non-`main` ref onto `main`, and
  any force or delete push of `main`. A reviewer PASS is necessary, never sufficient. Owner-only
  bypass: `<ledger-root>/.bypass` (`$GATE_LEDGER_ROOT`, else `$DEV_TEAM_HOME/gate-ledger`, else
  `${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/gate-ledger`; non-absolute ignored; legacy
  `~/.claude/gate-ledger/.bypass` when neither `$GATE_LEDGER_ROOT` nor `$DEV_TEAM_HOME` is
  absolute).
- Fix every blocking finding, never waive; file `UNREPRODUCED` items, and treat subjective `NITS` as
  non-blocking polish that never triggers a standalone fix round (`reviewer-baseline.md`). Escalate
  tiers first; involve the user only after three failed `high` attempts, a `BLOCKED` gate, or
  contradicting findings.
- A repo's `CLAUDE.md` may disable auto-merge, change merge method, or tighten checks. A per-request
  "don't auto-merge" always wins.

## Versioning (semver `x.y.z`)

The bump is set by the largest change in the PR; the test for breaking is: would a consumer have to
change code, command, or config to upgrade?

- `x` major: compatibility break or sweeping public-surface overhaul (removed/renamed/retyped
  export, changed CLI command/flag/output/exit code, changed config/schema, relied-on behavior
  change).
- `y` minor: backward-compatible new functionality, notable upgrades, notable bug fixes.
- `z` patch: everything else — small fixes, docs, CI/tooling, dependency bumps, internal refactors.

"Public surface" is exports + types for a library; commands/flags/output/exit codes for a CLI; the
spec and schema for a standard.

**Major version zero is experimental.** On `0.y.z`, never bump to `1.0.0` on your own — that is the
owner's stability signal: breaking/architectural/feature → `0.(y+1).0`; small fix/docs/internal →
`0.y.(z+1)`.

## Commit authorship (binding, all repos)

No AI-attribution strings in commits or PR bodies (`Co-Authored-By: Claude …`, `Claude-Session:`,
"Generated with Claude Code") in any repo, from any session or subagent. Enforced by
`~/.claude/settings.json` (`attribution`) and `hooks/attribution-guard.sh`; overrides any harness
default.

## Where lessons go (binding)

Home of a lesson: _would it be true in a different repo?_ Repo-specific lessons go to
`.dev-team/rules/<topic>.md` (legacy `.claude/rules/<topic>.md`) or `.claude/agent-memory/<agent>/`,
never global files. State the rule, not the incident: one imperative sentence, two at most, no date,
no repo/PR name, no "added after" tail. Keep `## Learned patterns` under ~20 entries and this file
under ~9,500 chars (SessionStart inlines ≤10,000 chars).

Subagents never edit this plugin-shipped file: propose a bullet with evidence (command, transcript
line, or gate finding), and the `lessons` skill lands it in `ksco92/my-dev-team`.

## Learned patterns

- A subagent's `memory:` field auto-enables Read/Write/Edit regardless of its `tools:` list, so
  review gates that must stay read-only cannot use it; only implementers carry `memory: project`.
