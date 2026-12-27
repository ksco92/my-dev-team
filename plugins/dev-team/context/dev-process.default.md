---
tracker: none
host: none
workspace: branch-in-place
merge_method: merge
# Optional profile: spike, mvp, or shipped
# profile: shipped
---

# Development process

Built-in default when repo, `$DEV_TEAM_HOME`, `~/.config/dev-team/`, and `~/.claude/` lack
`DEV_PROCESS.md`. Tickets are repo files, changes are local branches merged into `main`, one slice
per checkout. Format: `${CLAUDE_PLUGIN_ROOT}/context/dev-process-contract.md`.

## Tracker: files in the repository

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| ID format | Slug of `docs/plan/<slug>.md` (lowercase, hyphenated); cite as `plan <slug>`, never an ordinal |
| Create ticket | Write `docs/plan/<slug>.md` from template below (`status: open`); untracked until committed by its change |
| Read ticket | `cat docs/plan/<slug>.md` (acceptance criteria are the contract) |
| Set difficulty / priority | Edit frontmatter `difficulty` (`trivial\|low\|medium\|high`) and `priority` (`p0`-`p2`) |
| Link dependencies | `Blocked by: <slug> · Blocks: <slug>` under Dependencies |
| Amend ticket | Edit `docs/plan/<slug>.md` before the implementer starts |
| Comment | Not used; progress lives in the change body and commits |
| Link to a change and close | Implementing branch commits file with `status: done`; change body names `docs/plan/<slug>.md`; confirm after merge: `git show main:docs/plan/<slug>.md \| grep -x 'status: done'` |
| File a follow-up | Create ticket as above; body opens with originating branch and head SHA |

Ticket body template:

```markdown
---
difficulty: trivial | low | medium | high
priority: p0 | p1 | p2
status: open
---

## Context
[1-2 sentences: why this exists, what need it serves]

## Requirements
- [ ] Concrete requirement (testable, binary)

## Acceptance Criteria
- [ ] All requirements verifiable from code/tests
- [ ] Lint passes · coverage on new code ≥ project standard (default 95%)
- [ ] [Specific behavioral criterion] · [Specific edge case]

## Implementation Plan
[Depth scaled to difficulty]

## Dependencies
- Blocked by: <slug> · Blocks: <slug>

## Out of Scope
[What this ticket does not cover]
```

## Code host: none (local branch)

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| Repo key | `git rev-parse --show-toplevel` absolute path (ledger repo key); change id is branch name |
| Trunk | `main`, advanced only by gated `git merge` below; no direct commits |
| Protection check | Not applicable; merge hook is the only local trunk protection |
| Open change | Commit on branch, then write change body (template below) to `"$(git rev-parse --git-common-dir)/changes/<branch>.md"` (`mkdir -p` dir); change id is branch name |
| Read change | `cat "$(git rev-parse --git-common-dir)/changes/<branch>.md"` |
| Head SHA | `git rev-parse <branch>` |
| Diff | `git diff main...<branch>` (never two-dot once `main` moves) |
| Merge state | `git merge-tree --write-tree main <branch> >/dev/null`; non-zero means rebase |
| CI status | No CI: run project lint, test, and build commands (`CLAUDE.md`) at head and record under Test Results in change body; hook checks ledger only |
| Rebase | `git rebase main` before gates and merge; nothing pushed |
| Merge | Orchestrator only, as two separate commands because the hook reads the current branch before the command runs: `git checkout main`, then `git merge --no-ff <branch> -F "$(git rev-parse --git-common-dir)/changes/<branch>.md"` with the branch as the first non-option argument, only after `gate-ledger check <repo-path> <branch> <head>` passes and every CI status command recorded for the head passed; the hook also refuses it unless the ledger check passes |
| After merge | Confirm ticket reads `status: done` on `main`; delete change body; remove workspace (below) |
| Repo description | Not applicable; README opening line is the only description |

Change body template:

```markdown
## Summary
- [1-3 bullets describing the change]

## Issues Closed
- docs/plan/<slug>.md

## Test Results
- Lint: PASS (`<command>`)
- Tests: X passed, Y total (`<command>`)
- Coverage: XX.XX% on changed lines

## Skipped
- [What was deliberately not built or was cut to a simpler form, and the trigger to add it;
  "Nothing skipped" if so]

## Notes
[Non-obvious trade-offs, assumptions made, follow-ups found]
```

## Experiment

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| Enter | Only when the owner says so; record it once in the session |
| Branch name | `experiment/<topic>` |
| Slice branch | `exp/<slice>`, cut from the experiment branch |
| Integrate | With the experiment branch checked out (the checkout is its own command), `git merge exp/<slice>`; a merge run on `main` is refused by the hook |
| Skipped | Tickets, change bodies, the five gates, tests, lint, CI, the version bump |
| Required | Live verification with its evidence, small commits, no attribution lines; there is no remote, so nothing is pushed |
| Results | Raw data under `results/<machine-slug>/raw/`, logs gitignored, the report at `results/RESULTS.md`, and a `run_*.sh` entry point that reruns on another machine without code changes |
| Exit | One change from the experiment branch to the trunk, tagged at the highest slice difficulty, through every gate |

## Workspace: branch-in-place

<!-- prettier-ignore -->
| Operation | Command / rule |
| --- | --- |
| Branch name | `<type>/<slug>` with `<type>` in `feature\|fix\|chore\|refactor\|docs` and `<slug>` the ticket's |
| Create workspace | `git -C <repo> status --porcelain --untracked-files=no` prints nothing, then `git -C <repo> checkout main && git -C <repo> checkout -b <branch>` |
| Primary checkout | It is the only workspace: one slice at a time, no uncommitted tracked changes when switching branches, back on `main` after each merge |
| Reviewer probe | Read the head in place without checking anything out: `git diff main...<sha>`, `git show <sha>:<path>`, `git grep <pattern> <sha>`; to run anything, `mkdir -p <scratchpad>/<gate>-<branch-slug>-<suffix> && git archive <sha> \| tar -x -C` that directory, and delete only that directory afterwards |
| Parallelism | One slice at a time; the gates of that slice may run in parallel because none writes to the checkout |
| Remove workspace | After the merge, on `main`: `git branch -d <branch>`, then stop any process the slice started (full-line `ps` scan for its scratch paths) |
| Gitignored `.claude` | Not applicable; work never leaves the checkout |

## Gates and ledger

All five gates run on every change: `pr-reviewer`, `code-health`, `oss-reviewer`, `security-review`,
`readme-writer`. Every finding at any severity blocks; nits included. Verdicts are recorded with
`${CLAUDE_PLUGIN_ROOT}/bin/gate-ledger record <repo-path> <branch> <gate> <PASS|FAIL|BLOCKED> <findings> <head-sha> <model>`,
checked with `gate-ledger check <repo-path> <branch> <head-sha>`, and listed with
`gate-ledger show <repo-path> <branch>`; a record at a new head resets the others.

## Commits

No AI-attribution strings in commit messages or change bodies; a hook rejects them. Small, logically
grouped commits on the branch; the merge keeps them under one merge commit. The version bump follows
the semver policy in the harness (major zero: breaking or feature → minor, otherwise patch). This
process bumps per change: the bump is made once, in the final rebase before the merge. A repository
that batches releases says so in its process file's Version bump rule or its own rules and follows
`${CLAUDE_PLUGIN_ROOT}/context/tpm/releases.md`.

## Forbidden

Moving any other ref onto `main` except by the gated `git merge`, a direct commit on `main`
included; force or delete pushes of `main` where a remote exists; merging by anyone but the
orchestrator; commenting on, closing, or approving a change from a reviewer; editing the gate
ledger, the hooks, or CI configuration inside a slice; deleting outside the workspace under work.

## Repository-specific constraints

None in the default. A repository states its own under this heading in its root `DEV_PROCESS.md`.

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
