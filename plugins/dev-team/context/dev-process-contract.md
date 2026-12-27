# DEV_PROCESS.md contract

A `DEV_PROCESS.md` states how tickets, changes, workspaces, and merges are done on one machine or in
one repository, and optionally sets per-harness model, effort, and cross-harness backend routing
under `## Models`. The skills and agents call the operations below by name; the resolved file
supplies each command. Nothing in it changes how work is decomposed, what each tier means, or what a
gate checks: that is `${CLAUDE_PLUGIN_ROOT}/context/policy.md`.

## Resolution

The first match wins, and the winning file is used whole; process sections never merge across tiers.
The optional `## Models` section inherits independently at section level: if the repository's
`DEV_PROCESS.md` omits an unfenced `## Models` section, resolve `## Models` from
`${DEV_TEAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-team}/DEV_PROCESS.md`
(`~/.config/dev-team/DEV_PROCESS.md` by default; non-absolute overrides ignored; legacy fallback
`~/.claude/DEV_PROCESS.md` when `DEV_TEAM_HOME` is unset, empty, or relative), then
`${CLAUDE_PLUGIN_ROOT}/context/dev-process.default.md`. A symlinked `DEV_PROCESS.md` at the
repository root is ignored for both process and model resolution.

1. An instruction given in the session.
2. `DEV_PROCESS.md` at the repository root.
3. `${DEV_TEAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-team}/DEV_PROCESS.md` (non-absolute
   overrides ignored; legacy fallback: `~/.claude/DEV_PROCESS.md` when `DEV_TEAM_HOME` is unset,
   empty, or relative).
4. The plugin default, `${CLAUDE_PLUGIN_ROOT}/context/dev-process.default.md`.

`${CLAUDE_PLUGIN_ROOT}/bin/dev-process path` prints the file tiers 2 to 4 resolve to,
`show [<section>|--without <section>]` prints it, one section (exits 1 when absent), or the file
minus one section (exits 0 when absent), `get <key>` prints one frontmatter value, `profile` prints
the resolved lifecycle profile (`spike`, `mvp`, or `shipped`, defaulting to `shipped`, exiting 2 on
empty or unknown values), `gates` prints the effective required gates one per line (or `NONE` for
`profile: spike` without an override, exiting 2 on invalid or empty configuration),
`models [--harness <name>]` prints the resolved `## Models` section or one harness subsection,
`models-path` prints the file supplying `## Models`, and `model <harness> <role>` prints
`model=<val>`, `effort=<val>`, and `backend=<val>` for one role. Separate SessionStart hooks inject
the resolved process file (prefixed with a one-line `Profile: ... | Gates: ...` header and with any
unfenced `## Models` section stripped so other harnesses' rows do not leak into the prompt and
`process` keeps its character budget) and `models --harness <name>` for the active harness. A blank
file to copy is `${CLAUDE_PLUGIN_ROOT}/templates/DEV_PROCESS.md`.

## Format

YAML frontmatter with four required keys and three optional keys (`profile`, `gates`, `doc_paths`),
then eight required `## ` sections in the order below, plus an optional `## Models` section. A
heading starts with its section's first word (`## Tracker: Asana`, `## Code host: GitHub`), which
`dev-process show <word>` matches by `[a-z]+` prefix; `show --without <word>` matches the full
`[a-z0-9_-]+` word.

| Key            | Values                                                                                                                                |
| -------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `tracker`      | an adapter name such as `github`, `asana`, or `none`                                                                                  |
| `host`         | an adapter name such as `github` or `none`                                                                                            |
| `workspace`    | an adapter name such as `worktree` or `branch-in-place`                                                                               |
| `merge_method` | `squash`, `merge`, or `rebase`                                                                                                        |
| `profile`      | optional lifecycle profile: `spike`, `mvp`, or `shipped`; defaults to `shipped` when omitted; empty or unknown values exit `2`        |
| `gates`        | optional comma-separated subset of the five gate names overriding the profile default; empty explicit value or unknown gate exits `2` |
| `doc_paths`    | optional comma-separated globs narrowing `gate-ledger carry` `PURE_DOCS` within non-control-plane docs (never widens)                 |

### Lifecycle profiles

Optional `profile:` declares repository maturity once and scales ticket depth, test/coverage floors,
review-gate rosters, and blocking bars:

| Profile   | Default gates (`dev-process gates`)                                              | Blocking bar                                                      | Ticket depth                                         | Test / coverage floor                 | Graduation trigger                                                       |
| --------- | -------------------------------------------------------------------------------- | ----------------------------------------------------------------- | ---------------------------------------------------- | ------------------------------------- | ------------------------------------------------------------------------ |
| `spike`   | `NONE` (zero review gates)                                                       | None (ledger skipped on `main`/`master`; CI still runs)           | Optional or lightweight slice list                   | Live verification + format/typecheck  | Real users, persisted state, or deployed infrastructure → `mvp`          |
| `mvp`     | `pr-reviewer`, `security-review`                                                 | Critical, Major, and security findings; Minor notes/NITS excluded | Lightweight (Context, Requirements, Acceptance, OOS) | 80% coverage on new code, no mutation | Public/OSS release, external API consumers, or stability SLA → `shipped` |
| `shipped` | `pr-reviewer`, `code-health`, `oss-reviewer`, `security-review`, `readme-writer` | Every blocking finding blocks (subjective `NITS` do not)          | Full template                                        | 95%+ coverage standard                | Default when `profile:` is omitted                                       |

Gate-roster precedence is `GATE_LEDGER_GATES` env var > explicit `gates:` in `DEV_PROCESS.md`
frontmatter > `profile:` default roster. An empty `GATE_LEDGER_GATES`, an empty explicit `gates:`
key (distinguished from an absent `gates:` key), an empty or unknown `profile:`, or an unknown gate
name fails closed with exit `2`.

Anti-tamper resolution: `merge-gate.sh` extracts repo `DEV_PROCESS.md` only from committed
`origin/main` or `origin/master` (for `gh pr merge` and `gh api`) or committed `HEAD:DEV_PROCESS.md`
on `main` or `master` (for local `git merge`), never from an unmerged PR branch or working-tree
edits. When committed `main`/`master` has no `DEV_PROCESS.md`, `dev-process` falls back to user-tier
`DEV_PROCESS.md` and then the plugin default (`shipped`). Under `profile: spike` without a gate
override, `merge-gate.sh` logs a stderr notice and skips the ledger check while continuing to
enforce all `main`/`master` push protections, disallowed merge/pull forms, and CI checks. Promotion
between profiles is an explicit owner edit to `DEV_PROCESS.md`.

Any adapter name is valid as long as every operation in its section has a command or rule; the name
is a label. `none` is the one built-in meaning: for `tracker`, tickets are files in the repository;
for `host`, a change is a local branch merged into the trunk with `git merge`.

The Tracker, Code host, Experiment, and Workspace sections are tables whose first column is the
operation name exactly as listed here and whose second is the command or rule; further columns are
ignored. An operation the process does not use keeps its row and says "Not used" or "Not applicable"
with where that concern lives instead. The other four sections are prose or a table that states
every rule listed for them. Values the owner fills in are written `<...>`. The Tracker section
carries the ticket body template and the Code host section the change body template. Keep the file
under about 9,500 characters: the hook inlines at most 10,000 characters of output and replaces a
longer file with a pointer to `dev-process show`.

## Tracker

| Operation                  | Called by                                                                       | Inputs                                       | The file states                                                                                                                                                                                                                                                                                                                                                      |
| -------------------------- | ------------------------------------------------------------------------------- | -------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ID format                  | every role citing a ticket                                                      | ticket                                       | the ID's shape, its permalink, and how code and docs cite it                                                                                                                                                                                                                                                                                                         |
| Create ticket              | tpm, Phase 3                                                                    | title, difficulty, component, priority, body | the command; it yields the new ID; the ticket body template's minimum headings, or their native equivalents: Context, Requirements (testable, binary), Acceptance Criteria (lint passing and coverage on new code at or above the project standard among them), Implementation Plan, Dependencies (a tracker with native dependency links may omit it), Out of Scope |
| Read ticket                | implementer and pr-reviewer before work; tpm                                    | ID                                           | the command printing title, body, state, difficulty                                                                                                                                                                                                                                                                                                                  |
| Set difficulty / priority  | tpm, Phase 3 and on tier escalation                                             | ID, `trivial\|low\|medium\|high`, `p0`-`p2`  | where each is stored and the command that changes it                                                                                                                                                                                                                                                                                                                 |
| Link dependencies          | tpm, Phase 3                                                                    | ID, blocking and blocked IDs                 | how "blocked by" and "blocks" are recorded                                                                                                                                                                                                                                                                                                                           |
| Amend ticket               | tpm, before dispatch or after escalation                                        | ID, new body                                 | the command that replaces the body                                                                                                                                                                                                                                                                                                                                   |
| Comment                    | tpm                                                                             | ID, text                                     | the command, or "Not used" and where progress lives                                                                                                                                                                                                                                                                                                                  |
| Link to a change and close | implementer in the change body; tpm after merge                                 | ID, change                                   | the link the change carries, what closes the ticket, how the tpm confirms it closed                                                                                                                                                                                                                                                                                  |
| File a follow-up           | tpm, on a gate finding outside the diff or an item a gate lists as unreproduced | title, body, originating change              | the command; the body cites the originating change                                                                                                                                                                                                                                                                                                                   |

## Code host

| Operation        | Called by                          | Inputs                      | The file states                                                                                 |
| ---------------- | ---------------------------------- | --------------------------- | ----------------------------------------------------------------------------------------------- |
| Repo key         | tpm, `gate-ledger`, the merge hook | repository                  | the ledger's repo key and what the change id is                                                 |
| Trunk            | every role                         | none                        | the trunk's name and its protection                                                             |
| Protection check | oss-reviewer                       | repo key                    | the command reporting visibility and trunk protection, or "Not applicable"                      |
| Open change      | implementer                        | branch, title, body         | the command; what it returns                                                                    |
| Read change      | pr-reviewer, readme-reviewer       | change id                   | the command printing title, body, and linked ticket                                             |
| Head SHA         | tpm, every gate                    | change id                   | the command                                                                                     |
| Diff             | every gate; tpm under Pi           | change id, or base and head | the command; three-dot against the base                                                         |
| Merge state      | tpm before merge, gates            | change id                   | the command, and what a conflict requires                                                       |
| CI status        | tpm, pr-reviewer                   | change id, head SHA         | the required checks, how to read them at that head, how to wait, what a repo with no CI records |
| Rebase           | implementer                        | branch                      | when to rebase and how the result is pushed                                                     |
| Merge            | tpm only                           | change id                   | the command, using `merge_method`                                                               |
| After merge      | tpm                                | change id                   | the confirmation and cleanup steps                                                              |
| Repo description | readme-reviewer, tpm               | text                        | the command that reads and sets the one-line description, or "Not applicable"                   |

The merge hook refuses `gh pr merge` and a `gh api` call to a PR's merge endpoint unless the ledger
passes at the head (extracting repo `DEV_PROCESS.md` only from committed `origin/main` or
`origin/master` when `origin` matches the repo, else falling back through user-tier `DEV_PROCESS.md`
to default `shipped`, skipping the ledger check with a stderr notice under `profile: spike` with no
explicit gate override) and `gh pr checks` reports every check passed or skipped, treating a PR that
reports no checks as passing. It refuses `git merge` into `main` or `master` unless the ledger
passes for the merged branch (extracting repo `DEV_PROCESS.md` only from committed
`HEAD:DEV_PROCESS.md` on `main` or `master`, else falling back through user-tier `DEV_PROCESS.md` to
default `shipped`, skipping the ledger check with a stderr notice under `profile: spike` with no
explicit gate override; `-` is the previous branch); a bare `git merge` there passes only when the
upstream is a remote's `main` or `master`. A `git -C <dir> merge` is gated the same way on the
branch checked out in `<dir>` (a relative `<dir>` resolves from the working directory), and is
refused when `<dir>`, read literally with no `~` or variable expansion, is not inside a git
repository, when `-C` is given more than once, or when the git options before `merge` cannot be
parsed. On `main` or `master` it allows only a bare `git pull` whose `@{upstream}` is a remote's
`main` or `master`, or `git pull <remote> main|master` (`refs/heads/main` counts as `main`), either
form with or without `--ff-only`, `--rebase`, `--no-rebase`, or a strategy option given as a
separate word (`-X theirs`), and denies any other pull. It always refuses a command with more than
one `git merge`, `git pull`, or `git push`, a GraphQL `mergePullRequest`, a `git merge` without `-C`
from a working directory that is not a repository, a merge of two branches, and a `git merge` or
`git pull` in the same command as a `cd`, `pushd`, `git worktree add`, a checkout or switch to
`main`, `master`, `-`, or `@{-N}`, or a `rebase <branch> main`, or redirected with `--git-dir`,
`--work-tree`, `GIT_DIR`, `GIT_WORK_TREE`, or `env -C` (a pull also with `-C`), or run in a subshell
or `$(...)`. A `git push` in any of those forms or with `-C` passes only when it names its remote
and literal refspecs whose destination is neither `main`, `master`, nor `HEAD`/`@`, with a non-empty
source and no delete, `--all`, or `--mirror` (force is allowed); one with no refspec is denied,
since the other directory's branch cannot be read. Push accepts only literal refspecs (a branch or
`<src>:<dst>`, one colon at most), refusing a pattern (`*`) or matching (`:`, `+:`) refspec; it
matches long options from the shortest prefix git accepts (`--prune` counts as a delete). Shell
redirections (fd numbers, `&N`, `&>`, `>&`, `>!`, `{fd}`) are dropped with their targets wherever
they sit, including between `git` and its subcommand, and again when a subcommand's arguments are
read, which covers one inside `$(...)`. It refuses a push of `<src>:main` (`heads/main` and
`refs/heads/main` included) unless `<src>` is main itself, and always refuses `--mirror`, an empty
source onto main, a force or delete of main (a bare `HEAD` or `@` resolved first), a forced `--all`,
and a force push without a refspec from `main` or `master`. Not gated: git reached through shell
constructs the matcher does not expand (quoting, escapes, line continuations, variables, `eval`,
`bash -c`, backticks, aliases, git config, split strings, argument-supplying commands such as
`xargs`, `find -exec`, `parallel`), git or gh named other than as the bare lowercase word (a path to
the binary, a wrapper under another name, a case variant that a case-insensitive filesystem still
runs), and an update of `main` or `master` with no merge or push (`reset --hard`, `update-ref`). The
hook checks CI for some forms only and passes a PR with no reported checks or with skipped checks,
so the tpm runs the Check ledger and CI status operations before every Merge, including any form
outside those, and the file's Merge row states that its command runs only after both.

## Experiment

A process file whose Experiment section is absent, or is the single line `Not allowed.`, turns the
mode off.

| Operation    | Called by        | Inputs                | The file states                                                                                                                                                       |
| ------------ | ---------------- | --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Enter        | tpm, Phase 1     | the owner's statement | that the statement enters the mode, recorded once in the session, or "Not allowed"                                                                                    |
| Branch name  | tpm              | topic                 | the experiment branch's pattern                                                                                                                                       |
| Slice branch | tpm, implementer | slice                 | the pattern, cut from the experiment branch                                                                                                                           |
| Integrate    | tpm              | slice branch          | the merge of a slice branch into the experiment branch, run as its own command after a separate command checks out the experiment branch or changes into its worktree |
| Skipped      | every role       | none                  | what the mode skips: tickets, change requests, the five gates, tests, lint, CI, the version bump                                                                      |
| Required     | every role       | none                  | live verification with its evidence, small commits, no attribution lines, and a push of the experiment branch by name, or that there is no remote                     |
| Results      | implementer      | none                  | where raw data, logs, the report, and the rerun script live, so another machine reruns without code changes                                                           |
| Exit         | tpm              | experiment branch     | one change from the experiment branch to the trunk, tagged at the highest slice difficulty, through every gate                                                        |

## Workspace

| Operation            | Called by                              | Inputs                             | The file states                                                                           |
| -------------------- | -------------------------------------- | ---------------------------------- | ----------------------------------------------------------------------------------------- |
| Branch name          | tpm, implementer                       | type, ticket ID, short description | the pattern                                                                               |
| Create workspace     | implementer; tpm in a cross-repo brief | repository, branch                 | the command                                                                               |
| Primary checkout     | every role                             | none                               | what may and may not happen in it                                                         |
| Reviewer probe       | every gate                             | head SHA, gate, change id          | how a reviewer reads and runs the head without touching another checkout, and its cleanup |
| Parallelism          | tpm, Phase 4                           | none                               | how many slices run at once                                                               |
| Remove workspace     | tpm after merge                        | branch                             | the command, and how stray processes are found                                            |
| Gitignored `.claude` | tpm, cross-repo brief                  | repository                         | what to do when the repository ignores `.claude/*`, or "Not applicable"                   |

## Gates and ledger

| Operation      | Called by                        | Inputs                                                           | The file states                                                                                                                    |
| -------------- | -------------------------------- | ---------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| Gate roster    | tpm, Phase 5                     | none                                                             | the required gates (`dev-process gates`: `GATE_LEDGER_GATES > gates: > profile:`) and the profile's blocking bar (`NITS` excluded) |
| Record verdict | tpm as each verdict lands        | repo key, change id, gate, verdict, findings, head, model        | the `gate-ledger record` invocation (optional `--repo-dir <dir>` records the resolved `profile`)                                   |
| Carry ledger   | tpm after fix commits or rebases | repo key, change id, old head, new head, repo dir, optional base | the `gate-ledger carry` invocation                                                                                                 |
| Check ledger   | tpm before merge; the merge hook | repo key, change id, head                                        | the `gate-ledger check` invocation (`profile=spike` with no override exits 0 with no ledger required)                              |
| Show ledger    | tpm, final count                 | repo key, change id                                              | the `gate-ledger show` invocation                                                                                                  |

## Commits

| Operation    | Called by                                       | Inputs | The file states                                                                                         |
| ------------ | ----------------------------------------------- | ------ | ------------------------------------------------------------------------------------------------------- |
| Attribution  | every role that commits or writes a change body | none   | that no AI-attribution string appears                                                                   |
| Granularity  | implementer                                     | none   | how commits are grouped and what the merge does with them                                               |
| Version bump | implementer, final rebase or release change     | none   | whether the repository bumps per change or per release, when the bump is made, and which policy sets it |

## Forbidden

| Operation         | Called by  | Inputs | The file states                                                                                                                                                                                                                                                           |
| ----------------- | ---------- | ------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Forbidden actions | every role | none   | at least: moving a non-trunk ref onto the trunk; force or delete pushes of the trunk; a merge by anyone but the tpm; a reviewer commenting on, closing, or approving a change; editing the ledger, hooks, or CI inside a slice; deleting outside the workspace under work |

## Repository-specific constraints

| Operation   | Called by  | Inputs | The file states                                  |
| ----------- | ---------- | ------ | ------------------------------------------------ |
| Constraints | every role | none   | what this repository does differently, or "None" |

## Models

Optional; the first file with an unfenced `## Models` section wins whole, with no harness merging
across tiers (see Resolution).

Each harness has a `### <harness>` subsection (for example `claude-code`, `antigravity`, `pi`,
`codex`, or a custom name), matched case-insensitively, containing a 4-column Markdown table
`| Role | Model | Effort | Backend |`. Headings inside fenced code blocks are ignored.

Canonical roles (matched case-insensitively): `orchestrator`, `trivial`, `low`, `medium`, `high`,
`standard-gates`, `top-gates`, and `cold-reader`.

| Column    | Rule                                                                                                                                                  |
| --------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Model`   | Required non-empty harness alias, provider/model id, or `inherit`                                                                                     |
| `Effort`  | Optional reasoning effort (`off`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`, `ultra`) or blank for the harness default                       |
| `Backend` | Optional; defaults to the normalized lowercase active harness when blank. Cross-harness delegation runs only when it explicitly names another harness |
