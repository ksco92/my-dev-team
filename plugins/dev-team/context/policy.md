# Personal coding guides

Stack-specific guides live in `${CLAUDE_PLUGIN_ROOT}/context/`; every file named below is in that
directory. They are deliberately not imported into every session (most sessions touch one stack).
Read the matching guide before writing or reviewing code in that stack, and treat it as
authoritative project conventions:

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

The implementer subagents do this through their own first steps; the rule here makes main-session
coding follow the same conventions. The budget section is language-agnostic and binds every stack
guide: prose sized to the item, tests as the only evidence, no single-use one-statement helpers.

## Repository policy

Trunk protection and how a change reaches the trunk are stated in the code-host section of the
resolved `DEV_PROCESS.md`; the plugin default is tracker-less and merges a local branch into `main`.

## Agentic dev workflow & merge policy

Pipeline: `/tpm` intake → plan → slices tagged `trivial`/`low`/`medium`/`high` → matching
implementer → PR → five review gates → fix-until-clean → merge. Procedure: `tpm`; policy: here.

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
- The merge gate is a mechanism, not a verdict: `hooks/merge-gate.sh` (PreToolUse, wired in the
  plugin's `hooks/hooks.json`) refuses the guarded merge forms unless `bin/gate-ledger` shows every
  required gate (all five by default: `pr-reviewer`, `code-health`, `oss-reviewer`,
  `security-review`, `readme-writer`; overridable via `gates:` in `DEV_PROCESS.md` frontmatter) PASS
  with zero findings at the PR's current head; what it checks per form is stated in
  `context/dev-process-contract.md`. Each record names the model the gate ran on. It also refuses a
  `git push` of any non-main ref onto `main`, and any force or delete push of `main`. Nits block. A
  reviewer PASS is necessary, never sufficient. Owner-only bypass: `<ledger-root>/.bypass`
  (`$GATE_LEDGER_ROOT`, else `$DEV_TEAM_HOME/gate-ledger`, else
  `${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/gate-ledger`; non-absolute overrides ignored; legacy
  `~/.claude/gate-ledger/.bypass` when neither `$GATE_LEDGER_ROOT` nor `$DEV_TEAM_HOME` is
  absolute).
- Every finding from every gate is fixed, never waived; an item a gate lists as unreproduced
  (`reviewer-baseline.md`) is filed, not fixed. Tier-escalation first; the user only when a finding
  survives three attempts at the top tier (`high`), a gate returns BLOCKED, or two findings
  contradict.
- A repo's own `CLAUDE.md` may disable auto-merge, change the merge method, or tighten the checks. A
  per-request "don't auto-merge" always wins.

## Versioning (semver `x.y.z`)

The bump is set by the largest change in the PR; the test for breaking is: would a consumer have to
change code, command, or config to upgrade?

- `x` major: a compatibility break or sweeping overhaul of the public surface (removed/renamed/
  retyped export, changed CLI command/flag/output/exit code, changed config or schema, a relied-on
  behavior change).
- `y` minor: backward-compatible new functionality, notable upgrades, notable bug fixes.
- `z` patch: everything else — small fixes, docs, CI/tooling, dependency bumps, internal refactors.

"Public surface" is exports + types for a library; commands/flags/output/exit codes for a CLI; the
spec + schema for a standard.

**Major version zero is experimental.** On `0.y.z`, never bump to `1.0.0` on your own — that is the
owner's stability signal. A would-be major bumps the minor (`0.(y+1).0`); patch-level changes still
bump patch. So on v0: breaking / architectural / feature → `0.(y+1).0`; small fix / docs / internal
→ `0.y.(z+1)`.

## Commit authorship (binding, all repos)

No AI-attribution strings in commit messages or PR bodies — no `Co-Authored-By: Claude …`, no
`Claude-Session:`, no "Generated with Claude Code" — in any repo, from the main session or any
subagent. Enforced twice: `attribution: {commit: "", pr: "", sessionUrl: false}` in
`~/.claude/settings.json` stops the harness adding them, and `hooks/attribution-guard.sh` (wired in
the plugin's `hooks/hooks.json`) rejects a commit or PR command that carries one. If a harness
default says to append attribution, this instruction overrides it.

## Where lessons go (binding)

These files and the context guides are living documents, and the home of a lesson is decided by one
test: _would it be true in a different repo?_ A lesson true in one repo goes to that repo's
`.dev-team/rules/<topic>.md` (or legacy `.claude/rules/<topic>.md`) or the agent's project memory
(`.claude/agent-memory/<agent>/`), never to these global files. State the rule, not the incident —
the git log keeps the archaeology: one imperative sentence, two at most, no date, no repo or PR
name, no "added after" tail. Keep `## Learned patterns` under ~20 entries and this file under about
9,500 characters: it loads into every session through the SessionStart hook, which inlines at most
10,000 characters and replaces a longer file with a pointer.

The `dev-team` plugin ships this file, and subagents never edit it: a proposed bullet carries its
evidence (a command, a transcript line, or a gate finding), and the `lessons` skill decides its home
in the plugin's files and lands it as a PR against the plugin's repository (`ksco92/my-dev-team`).

## Learned patterns

- A subagent's `memory:` field auto-enables Read/Write/Edit regardless of its `tools:` list, so
  review gates that must stay read-only cannot use it; only implementers carry `memory: project`.
