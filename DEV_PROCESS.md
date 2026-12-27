---
tracker: none
host: github
workspace: worktree
merge_method: squash
---

# Development process

How changes reach `ksco92/my-dev-team`. Format: `plugins/dev-team/context/dev-process-contract.md`.

## Tracker: files in the repository

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| ID format | Slug of `docs/plan/<slug>.md` (lowercase, hyphenated); cite as `plan <slug>`, never an ordinal |
| Create ticket | Write `docs/plan/<slug>.md` from template below (`status: open`); stays untracked until committed by its change |
| Read ticket | `cat docs/plan/<slug>.md` (acceptance criteria are the contract) |
| Set difficulty / priority | Edit frontmatter `difficulty` (`trivial\|low\|medium\|high`) and `priority` (`p0`-`p2`) |
| Link dependencies | `Blocked by: <slug> · Blocks: <slug>` under Dependencies |
| Amend ticket | Edit `docs/plan/<slug>.md` before the implementer starts |
| Comment | Not used; progress lives in the change body and commits |
| Link to a change and close | Implementing branch commits file with `status: done`; change body names `docs/plan/<slug>.md`; confirm after merge: `git fetch origin && git show origin/main:docs/plan/<slug>.md \| grep -x 'status: done'` |
| File a follow-up | Create ticket as above; body opens with the originating PR URL |

Ticket body template:

```markdown
---
difficulty: trivial | low | medium | high
priority: p0 | p1 | p2
status: open
---

## Context
[1-2 sentences: why this exists]

## Requirements
- [ ] Testable, binary requirement

## Acceptance Criteria
- [ ] Requirements verifiable from code/tests
- [ ] Lint passes; coverage on new code ≥ standard (default 95%)
- [ ] [Behavioral criterion] · [Edge case]

## Implementation Plan
[Depth scaled to difficulty]

## Dependencies
- Blocked by: <slug> · Blocks: <slug>

## Out of Scope
[Excluded work]
```

## Code host: GitHub

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| Repo key | `ksco92/my-dev-team` (ledger repo key); change id is PR number |
| Trunk | `main`, protected: `validate` check and up-to-date branch required, no approving review, no direct pushes |
| Protection check | `gh api repos/ksco92/my-dev-team --jq .visibility`, `gh api repos/ksco92/my-dev-team/branches/main/protection`, `gh api repos/ksco92/my-dev-team/rules/branches/main --jq '[.[].type]'`; public repo without either blocks |
| Open change | `git push -u origin <branch>` then `gh pr create --base main --title "<title>" --body-file <file>`; returns PR URL |
| Read change | `gh pr view <n> --json title,body`; plan file under Issues Closed |
| Head SHA | `gh pr view <n> --json headRefOid -q .headRefOid` |
| Diff | `gh pr diff <n>` or `git diff origin/main...HEAD` (never two-dot) |
| Merge state | `gh pr view <n> --json mergeStateStatus -q .mergeStateStatus`; `CONFLICTING` means rebase |
| CI status | `gh pr checks <n>`; required check `validate` (`AGENTS.md` non-eval checks + version bump); pin to head via `gh api repos/ksco92/my-dev-team/commits/<sha>/check-suites`; wait via `gh pr checks <n> --watch` |
| Rebase | Onto `origin/main` before opening, before final push, and after sibling merges; push with `--force-with-lease` after checking remote tip matches last push; bump version in final rebase |
| Merge | Orchestrator only: `gh pr merge <n> --repo ksco92/my-dev-team --squash --delete-branch`, only after `gate-ledger check` passes and CI status is terminal-green at head (hook refuses unless ledger passes and `gh pr checks` reports every check passed or skipped, or none reported) |
| After merge | Confirm `status: done` on `origin/main` (Tracker above); remove workspace (below) |
| Repo description | `gh repo view --json description -q .description`; set via `gh repo edit --description "<text>"` |

Change request body template:

```markdown
## Summary
- [1-3 bullets]

## Issues Closed
- docs/plan/<slug>.md (or "None (tracker-less repo)")

## Test Results
- Lint: PASS
- Tests: X passed, Y total
- Coverage: XX.XX% on changed lines

## Skipped
- [Shortcuts/skips and trigger, or "Nothing skipped"]

## Notes
[Trade-offs, assumptions, follow-ups]
```

## Experiment

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| Enter | Owner request only; record once in session |
| Branch name | `experiment/<topic>` |
| Slice branch | `exp/<slice>`, cut from experiment branch |
| Integrate | Separate `cd` to experiment worktree, then `git merge exp/<slice>` (hook gates merges on `main`) |
| Skipped | Tickets, PRs, five gates, tests, lint, CI, version bump |
| Required | Live verification + evidence, small commits, no attribution, `git push origin experiment/<topic>` |
| Results | Raw data `results/<machine-slug>/raw/`, gitignored logs, `results/RESULTS.md`, portable `run_*.sh` |
| Exit | One gated PR from experiment branch to `main` at highest slice difficulty |

## Workspace: git worktree

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| Branch name | `<type>/<slug>` (`type`: `feature\|fix\|chore\|refactor\|docs`; `<slug>`: plan file's) |
| Create workspace | `git -C ~/projects/my-dev-team fetch origin && git -C ~/projects/my-dev-team worktree add ~/worktrees/my-dev-team/<branch> -b <branch> origin/main` (or subagent `isolation: "worktree"`) |
| Primary checkout | Stays on `main`; never check out a branch there |
| Reviewer probe | Detached worktree per round: `git worktree add --detach <scratchpad>/<gate>-<pr>-<suffix> <sha>`; remove only yours |
| Parallelism | Independent slices run in parallel, each in its own workspace |
| Remove workspace | After merge: `git -C ~/projects/my-dev-team worktree remove ~/worktrees/my-dev-team/<branch>`, then full-line `ps` scan for the path and kill strays |
| Gitignored `.claude` | Not applicable |

## Gates and ledger

All five gates run on every change: `pr-reviewer`, `code-health`, `oss-reviewer`, `security-review`,
`readme-writer`; every blocking finding blocks (`NITS` and `UNREPRODUCED` do not). Record with
`${CLAUDE_PLUGIN_ROOT}/bin/gate-ledger record ksco92/my-dev-team <pr> <gate> <PASS|FAIL|BLOCKED> <findings> <head-sha> <model>`,
carry with `gate-ledger carry ksco92/my-dev-team <pr> <old-head> <new-head> --repo-dir <dir>`, check
with `gate-ledger check ksco92/my-dev-team <pr> <head-sha>`, show with
`gate-ledger show ksco92/my-dev-team <pr>`; a direct record at a new head resets others.

## Commits

No AI-attribution strings in commits or PR bodies (hook-enforced). Small, logical commits (squashed
on merge). Bump version once in final rebase per harness semver (major zero: breaking/feature →
minor, else patch).

## Forbidden

Pushing any non-`main` ref onto `main`; force or delete pushes of `main`; merging by anyone but the
orchestrator; commenting on, closing, or approving a PR from a reviewer; editing the gate ledger,
hooks, or CI inside a slice; deleting outside the workspace under work.

## Repository-specific constraints

Every change bumps `plugins/dev-team/.claude-plugin/plugin.json`,
`plugins/dev-team/.codex-plugin/plugin.json`, and root `package.json` `version` together (`validate`
checks it). Keep the one-line description identical in GitHub repo, root README, `package.json`,
both marketplace fields, both `plugin.json` files (`plugins/dev-team/.claude-plugin/plugin.json` and
`plugins/dev-team/.codex-plugin/plugin.json`), and plugin README. Local checks live in `AGENTS.md`.

## Models

### claude-code

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | fable | | |
| trivial | haiku | | |
| low | haiku | | |
| medium | sonnet | | |
| high | opus | | |
| standard-gates | sonnet | | |
| top-gates | opus | | |
| cold-reader | fable | high | |

### antigravity

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | inherit | | |
| trivial | flash_lite | | |
| low | flash | | |
| medium | pro | | |
| high | inherit | | |
| standard-gates | pro | | |
| top-gates | inherit | | |
| cold-reader | inherit | | |

### pi

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | inherit | | |
| trivial | inherit | low | |
| low | inherit | low | |
| medium | inherit | medium | |
| high | inherit | high | |
| standard-gates | inherit | medium | |
| top-gates | inherit | high | |
| cold-reader | inherit | high | |

### codex

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | inherit | | |
| trivial | inherit | low | |
| low | inherit | low | |
| medium | inherit | medium | |
| high | inherit | high | |
| standard-gates | inherit | medium | |
| top-gates | inherit | high | |
| cold-reader | inherit | high | |
