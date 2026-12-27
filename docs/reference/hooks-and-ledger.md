# Hooks, verdict guard, and gate ledger

Reference for the deterministic hooks under
[`plugins/dev-team/hooks/`](../../plugins/dev-team/hooks/), the verdict validator, and
[`plugins/dev-team/bin/gate-ledger`](../../plugins/dev-team/bin/gate-ledger).

## Merge gate and attribution guard

### `merge-gate.sh`

[`plugins/dev-team/hooks/merge-gate.sh`](../../plugins/dev-team/hooks/merge-gate.sh) is a
`PreToolUse` hook that exits `2` (denying the call) when a guarded command fails verification. Every
command that does not invoke `gh pr merge`, `gh api`, `git merge`, `git pull`, or `git push` (or a
redirected form with `-C`, `--git-dir`, or `--work-tree`) passes straight through with exit `0`.

| Command form                                   | Check performed                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| ---------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `gh pr merge <n\|url> ...`                     | Checks `gate-ledger` at the PR head (extracting repo `DEV_PROCESS.md` only from committed `origin/main` or `origin/master` when `origin` matches the repo, else falling back through user-tier `DEV_PROCESS.md` to default `shipped`; `profile: spike` with no explicit override logs a stderr notice and skips the ledger check), then requires `gh pr checks` to report every check `pass` or `skipping` (a PR with no reported checks passes).                                                 |
| `gh api ... repos/<o>/<r>/pulls/<n>/merge`     | Same ledger and `gh pr checks` verification, with repo and PR parsed from the path.                                                                                                                                                                                                                                                                                                                                                                                                               |
| `gh api graphql ... mergePullRequest`          | Always denied; merge through `gh pr merge`.                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `git merge <branch>` on `main` or `master`     | Checks `gate-ledger` for `<branch>` extracting repo `DEV_PROCESS.md` only from committed `HEAD:DEV_PROCESS.md` (else falling back through user-tier `DEV_PROCESS.md` to default `shipped`; `profile: spike` with no override logs a stderr notice and skips the ledger check; `-` resolves `@{-1}`). Bare `git merge` passes only when `@{upstream}` is a remote `main` or `master`. A `git merge` without `-C` from a non-repo cwd is always denied.                                             |
| `git -C <dir> merge <branch>`                  | Gated the same as running in `<dir>`. Denied if `<dir>` is not a git repository, `-C` repeats, or git options before `merge` cannot be parsed.                                                                                                                                                                                                                                                                                                                                                    |
| `git pull` on `main` or `master`               | Allowed only with no positional args and a remote `main` or `master` upstream, or `git pull <remote> main\|master` (`refs/heads/main\|master` accepted; `<remote>` must be a configured remote; optional `--ff-only`, `--rebase`, `--no-rebase`, or `-s`/`--strategy`/`-X`/`--strategy-option` as separate words, not `--strategy=<val>`). `git -C <dir> pull` is always denied.                                                                                                                  |
| Redirected or compound merge/pull              | Denied when combined with `cd`, `pushd`, `git worktree add`, `checkout`/`switch` to `main`/`master`/`-`/`@{-N}`, `rebase <branch> main\|master`, `--git-dir`, `--work-tree`, `GIT_DIR`, `GIT_WORK_TREE`, `env -C`, `env --chdir`, subshells, or `$(...)`.                                                                                                                                                                                                                                         |
| Multiple merge/pull/push or multi-branch merge | Denied whenever a command contains more than one `git merge`, `git pull`, or `git push`, or merges more than one branch.                                                                                                                                                                                                                                                                                                                                                                          |
| `git push` (standard)                          | Denies `<src>:main` (`heads/main`, `refs/heads/main`, and `master` equivalents) unless `<src>` is `main` or `master`, `--mirror`, empty source onto `main` or `master`, force or delete of `main` or `master` (`HEAD`/`@` resolved first), forced `--all` (`--branches`/`--b*` counts as `--all`), bare force push from `main` or `master`, and pattern (`*`), matching (`:`, `+:`), or two-colon refspecs. Long options match from the shortest prefix git accepts (`--prune` counts as delete). |
| `git push` (redirected or compound)            | Allowed only when it names a remote and literal refspecs with a non-empty source and a destination other than `main`, `master`, `HEAD`, or `@`, with no delete, `--all`, or `--mirror`.                                                                                                                                                                                                                                                                                                           |

Shell redirections (`&N`, `&>`, `>&`, `>!`, fd numbers, `{fd}`) are stripped with their targets
before matching and again when reading subcommand arguments. The match is textual, so a command that
quotes a guarded phrase is also refused.

**Not gated (classes of forms):** shell constructs the textual matcher does not expand (quoting,
escapes, variables, `eval`, command wrappers, argument-supplying commands such as `xargs`), `git` or
`gh` invoked via non-bare or case-varied names, and branch-ref updates without merge or push (such
as `reset --hard` or `update-ref`). Because the ledger and `.bypass` file are writable by the model,
both are accepted risks: the gate protects against mistakes rather than a hostile model.

### `attribution-guard.sh`

[`plugins/dev-team/hooks/attribution-guard.sh`](../../plugins/dev-team/hooks/attribution-guard.sh)
intercepts `git commit`, `git merge`, `git tag`, `gh pr create|edit|comment|merge|review`,
`gh issue create|comment|edit`, and `gh api`. It blocks AI-attribution trailers and footers
(`Co-Authored-By:` naming AI tools, `Claude-Session:`, `Generated with ...`) inline or inside files
supplied via `-F`, `--field`, `--file`, `--body-file`, or `--input` (including `-F key=@path`). All
other commands pass straight through with exit `0`.

## Verdict guard

Review-gate subagents must end their final message with a verdict block:

```
GATE: <canonical-gate-name>
VERDICT: PASS | FAIL | BLOCKED
HEAD: <7-40 hex sha>
FINDINGS: <non-negative integer>
```

### Blocking findings vs. `UNREPRODUCED` and `NITS`

`FINDINGS` counts blocking defects only (`PASS` requires `FINDINGS: 0`); `## UNREPRODUCED`
(unreproduced added-code requests, filed as follow-ups) and `## NITS` (subjective polish, never
triggering a standalone fix round) are optional non-blocking headings excluded from `FINDINGS`. See
[`plugins/dev-team/context/reviewer-baseline.md`](../../plugins/dev-team/context/reviewer-baseline.md)
for the strict non-downgrade boundary.

[`plugins/dev-team/hooks/verdict-guard.sh`](../../plugins/dev-team/hooks/verdict-guard.sh) validates
that block for the five review-gate agent types (stripping an optional `dev-team:` prefix):

| Agent type               | Required `GATE:` value |
| ------------------------ | ---------------------- |
| `pr-reviewer`            | `pr-reviewer`          |
| `code-health-reviewer`   | `code-health`          |
| `oss-readiness-reviewer` | `oss-reviewer`         |
| `security-reviewer`      | `security-review`      |
| `readme-reviewer`        | `readme-writer`        |

### Enforcement by harness

| Harness     | Mechanism                                                                                                                                                                                         |
| ----------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Claude Code | `SubagentStop` hook runs `verdict-guard.sh`; exit `2` requests one resend before `stop_hook_active` ends the retry.                                                                               |
| Codex       | `install-codex` registers `SubagentStop` via `codex-hook.sh verdict-guard`; when hooks are inactive or untrusted, the orchestrator checks the block manually before calling `gate-ledger record`. |
| Antigravity | No `SubagentStop` hook; the orchestrator verifies the verdict block manually before calling `gate-ledger record`.                                                                                 |
| Pi          | `run_agent` runs `verdict-guard.sh` on exit code `0`, reports `details.verdictValid`, and prepends `[VERDICT GUARD FAILED: ...]` when invalid.                                                    |

### Failure-mode matrix

| Condition                                         | `verdict-guard.sh` (Claude Code / Codex `SubagentStop`) | Pi `run_agent` (`verdictValid`)                    |
| ------------------------------------------------- | ------------------------------------------------------- | -------------------------------------------------- |
| Non-review-gate agent type                        | Exits `0` (not checked).                                | Not called (`verdictValid` omitted).               |
| Missing or mismatched `GATE:`                     | Exits `2`, lists missing `GATE: <expected>`.            | `verdictValid: false`, violation banner prepended. |
| Missing or invalid `VERDICT:`                     | Exits `2`, lists `VERDICT: PASS\|FAIL\|BLOCKED`.        | `verdictValid: false`, violation banner prepended. |
| Missing or malformed `HEAD:`                      | Exits `2` unless `VERDICT: BLOCKED`.                    | `verdictValid: false` unless `VERDICT: BLOCKED`.   |
| Missing or non-integer `FINDINGS:`                | Exits `2` unless `VERDICT: BLOCKED`.                    | `verdictValid: false` unless `VERDICT: BLOCKED`.   |
| `VERDICT: PASS` with `FINDINGS != 0`              | Exits `2` (`PASS requires zero findings`).              | `verdictValid: false`, violation banner prepended. |
| `VERDICT: FAIL` with `FINDINGS == 0`              | Exits `2` (`FAIL requires at least one finding`).       | `verdictValid: false`, violation banner prepended. |
| `VERDICT: BLOCKED` without `HEAD:` or `FINDINGS:` | Exits `0` (`GATE:` and `VERDICT:` suffice).             | `verdictValid: true`.                              |
| `stop_hook_active == true`                        | Exits `0` (allows stop after one retry).                | Not applicable (Pi always passes `false`).         |
| Empty final output                                | Exits `0`.                                              | `verdictValid: false` (fails closed).              |
| `jq` missing on `PATH`                            | Exits `0` (hook does nothing).                          | `verdictValid: false` (fails closed).              |
| Unreadable JSON stdin                             | Exits `0`.                                              | Not applicable (Pi serializes JSON).               |
| Hook timeout or spawn error                       | Harness-governed.                                       | `verdictValid: false` (fails closed).              |

## Gate ledger

[`plugins/dev-team/bin/gate-ledger`](../../plugins/dev-team/bin/gate-ledger) stores review-gate
verdicts per change with `fcntl.flock` locking and atomic temp-file replacement (`os.replace`).

### Commands

```
gate-ledger record <repo-key> <id> <gate> <PASS|FAIL|BLOCKED> <findings> <head-sha> <model> [--repo-dir <dir>]
gate-ledger carry  <repo-key> <id> <old-head> <new-head> --repo-dir <dir> [--base <ref>]
gate-ledger check  <repo-key> <id> <head-sha> [--repo-dir <dir>]
gate-ledger show   <repo-key> <id>
gate-ledger reset  <repo-key> <id>
gate-ledger stats  [<repo-key>]
```

- `<repo-key>` is `owner/name` on GitHub, or the absolute repository path for a local no-remote
  repository. `<id>` is the PR number or local branch name.
- `<gate>` is one of `pr-reviewer`, `code-health`, `oss-reviewer`, `security-review`, or
  `readme-writer`.
- `<findings>` is a non-negative integer.
- `<model>` matches `<model>` or `<model>@<effort>`, where `<effort>` is one of `off`, `minimal`,
  `low`, `medium`, `high`, `xhigh`, `max`, or `ultra`.
- Recording a verdict directly at a different `head-sha` than the ledger's stored `head` resets all
  other gates in `<id>.json`. Every recorded gate stores `"reviewed_head": <head-sha>`. Optional
  `--repo-dir <dir>` resolves the repo's `profile` via `dev-process profile` (defaulting to
  `$CLAUDE_PROJECT_DIR`, git-toplevel, and cwd fallback when omitted) and stores `profile` in both
  the ledger JSON and `.history.jsonl` when available.
- `check` exits `0` when every required gate is `PASS` with `0` findings at `<head-sha>` (or when
  `dev-process gates` returns `NONE` for `profile: spike`, printing
  `profile=spike: no review gates required` with no ledger required), `1` when missing, stale, or
  unclean, and `2` on invalid usage, missing `--repo-dir`, invalid/empty `profile`, empty roster, or
  unknown gate name.

### Path-aware verdict carry

`gate-ledger carry <repo-key> <id> <old-head> <new-head> --repo-dir <dir> [--base <ref>]` runs under
the same `fcntl.flock` lock, verifies the ledger's current `head` matches `<old-head>` and both SHAs
are valid distinct commits in `--repo-dir` (self-carry fails closed), resolves `--base` (defaulting
to the first valid ref among `origin/main`, `origin/master`, `main`, `master`), and advances the
ledger to `<new-head>` (preserving any stored `profile`) while keeping only eligible clean verdicts
(`PASS` with `findings == 0`; `FAIL`, `BLOCKED`, and `findings > 0` are never carried).

For each clean gate, `carry` evaluates the cumulative delta from that gate's stored `reviewed_head`
(defaulting to `<old-head>` for legacy entries) to `<new-head>` fail-closed using git plumbing
(`git diff-tree -r --no-renames -z`):

- **`REBASE_IDENTICAL`** (`carry_reason: "rebase-identical"`): `diff-tree` entries for
  `old_base..reviewed_head` equal `new_base..<new-head>` (matching path, modes, blob SHAs, and
  status without passing filenames as CLI pathspecs), and `old_base..new_base` does not overlap any
  PR-touched path or touch `**/.github/**`, `**/DEV_PROCESS.md`, or CI config files (matched
  case-insensitively). Carries all five gates.
- **Same-base path classification** (`old_base == new_base`, `git diff-tree -r --no-renames -z`):
  non-regular modes (symlinks `120000`, gitlinks `160000`) and executable `PURE_DOCS` (`100755`)
  classify as `CODE_OR_CONFIG`. Regular paths classify fail-closed into `PURE_DOCS` (`README.md`,
  `CHANGELOG.md`, `CONTRIBUTING.md`, non-code license files `LICENSE`, `LICENSE.md`, `LICENSE.txt`,
  `LICENSE-<suffix>` where `<suffix>` matches `[A-Za-z0-9_-]+`, and `docs/**/*.md`, optionally
  narrowed — never widened — by `doc_paths:` in `DEV_PROCESS.md` frontmatter), `TESTS_ONLY`
  (`**/tests/**/*`, `**/test/**/*`, `**/*_test.*`, `**/*.test.*`, `**/*.spec.*`, `**/test_*.*`,
  excluding docs, manifests, lockfiles, configs, workflows, and hooks case-insensitively), or
  `CODE_OR_CONFIG` (everything else, including all control-plane files matched case-insensitively:
  `**/DEV_PROCESS.md`, `**/CLAUDE.md`, `**/AGENTS.md`, `**/SKILL.md`, `**/skills/**`,
  `**/agents/**`, `**/context/**`, `**/hooks/**`, `**/.github/**`, `**/.dev-team/**`,
  `**/.claude/**`).
- **Different base without `REBASE_IDENTICAL`**: fails closed (`CODE_OR_CONFIG`, invalidates).

| Gate              | `REBASE_IDENTICAL` | `PURE_DOCS` | `TESTS_ONLY` | `CODE_OR_CONFIG` |
| ----------------- | ------------------ | ----------- | ------------ | ---------------- |
| `pr-reviewer`     | carry              | carry       | invalidate   | invalidate       |
| `code-health`     | carry              | carry       | invalidate   | invalidate       |
| `security-review` | carry              | carry       | carry        | invalidate       |
| `readme-writer`   | carry              | invalidate  | carry        | invalidate       |
| `oss-reviewer`    | carry              | invalidate  | invalidate   | invalidate       |

A gate carries on a same-base delta only when every changed path in `reviewed_head..<new-head>`
falls in its allowed set (`carry_reason`: `"pure-docs"`, `"tests-only"`, or
`"pure-docs+tests-only"`). Carried entries preserve `reviewed_head`, record `carried_from` and
`carry_reason`, and log `"carried": true` in `<id>.history.jsonl`. Invalidated gates are dropped and
printed so only they re-run on `<new-head>`.

### Roots, slugging, and legacy fallback

The ledger root resolves from `GATE_LEDGER_ROOT`, else `$DEV_TEAM_HOME/gate-ledger`, else
`${XDG_CONFIG_HOME:-$HOME/.config}/dev-team/gate-ledger` (`~/.config/dev-team/gate-ledger` by
default; non-absolute overrides ignored). Reads, `reset`, and `stats` fall back to legacy
`~/.claude/gate-ledger` when neither `GATE_LEDGER_ROOT` nor `DEV_TEAM_HOME` is absolute.

Each change's current state lives at `<ledger-root>/<repo-slug>/<id>.json`, where `<repo-slug>` is
`<repo-key>` with any leading `/` removed and every `/` or `:` replaced by `__`.

### `GATE_LEDGER_GATES`, `gates:`, and `profile:` precedence

`gate-ledger check` delegates roster resolution to `dev-process gates`, applying precedence:

1. `GATE_LEDGER_GATES` environment variable (comma-separated or `[a, b]`). Empty or unknown gate
   exits `2`.
2. Explicit `gates:` key in `DEV_PROCESS.md` frontmatter (passed via `--repo-dir <dir>` to override
   `$CLAUDE_PROJECT_DIR`, git-toplevel, and cwd fallback). An empty explicit `gates:` key or unknown
   gate exits `2`.
3. `profile:` in `DEV_PROCESS.md` frontmatter: `spike` resolves to `NONE` (zero gates), `mvp`
   resolves to `pr-reviewer` and `security-review`, and `shipped` (or omitted `profile:`) resolves
   to all five gates. An empty or unknown `profile:` exits `2`.

For `gh pr merge` and `gh api .../pulls/<n>/merge`, `merge-gate.sh` extracts `DEV_PROCESS.md` only
from committed `origin/main` or `origin/master` when `origin` matches the target repository, never
from an unmerged PR branch or working-tree edit; for local `git merge` on `main` or `master`,
`merge-gate.sh` extracts only committed `HEAD:DEV_PROCESS.md`. If committed `main`/`master` has no
`DEV_PROCESS.md`, `dev-process` falls back to user-tier `DEV_PROCESS.md` and then the plugin default
(`shipped`).

### History and `stats`

Every `record` appends one compact JSON line (`repo`, `id`, `head`, `gate`, `verdict`, `findings`,
`model`, `at`, `reviewed_head`, `carried: false`, plus `profile` when resolved) to
`<ledger-root>/<repo-slug>/<id>.history.jsonl`; every carried gate from `carry` appends a line with
`carried: true`, `reviewed_head`, `carried_from`, `carry_reason` (plus `profile` when set). Neither
a new `head-sha` nor `reset` deletes history lines.

`gate-ledger stats [<repo-key>]` scans `*.history.jsonl` under the active ledger root (plus the
legacy fallback root; see
[Roots, slugging, and legacy fallback](#roots-slugging-and-legacy-fallback)) and prints two
tab-separated tables (treating legacy rows without `carried` as fresh):

1. Per gate: `gate`, `records`, `fresh`, `carried`, `not_clean` (records where `verdict != "PASS"`
   or `findings != 0`), `findings`.
2. Per change: `repo`, `id`, `heads` (distinct heads), `records`, `fresh`, `carried`, `findings`.

Prints `no history` when no history files exist.

### Owner-only bypass

Create `<ledger-root>/.bypass` to bypass all `merge-gate.sh` checks (including ledger, CI,
`main`/`master` push protections, GraphQL `mergePullRequest`, and redirected/compound merge/pull
guards), and delete it immediately afterwards. `merge-gate.sh` checks `.bypass` in the active ledger
root and the legacy fallback root (see
[Roots, slugging, and legacy fallback](#roots-slugging-and-legacy-fallback)).

## Harness hook adapters

| Harness     | Adapter                                                             | Behavior                                                                                                                                              |
| ----------- | ------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| Claude Code | [`hooks/hooks.json`](../../plugins/dev-team/hooks/hooks.json)       | Runs `merge-gate.sh`, `attribution-guard.sh`, `verdict-guard.sh`, and `session-context.sh` directly.                                                  |
| Antigravity | [`hooks/agy-hook.sh`](../../plugins/dev-team/hooks/agy-hook.sh)     | Translates camelCase `PreToolUse` and `SessionStart` payloads; fails closed on `PreToolUse` if `jq` is absent.                                        |
| Codex       | [`hooks/codex-hook.sh`](../../plugins/dev-team/hooks/codex-hook.sh) | Adapts `PreToolUse`, `SubagentStop`, and `SessionStart`; fails closed on `PreToolUse` if `jq` is absent.                                              |
| Pi          | [`pi/dev-team.ts`](../../plugins/dev-team/pi/dev-team.ts)           | Runs `session-context.sh` on `before_agent_start`, bash guards on `tool_call` (fails closed without `jq`), and `verdict-guard.sh` inside `run_agent`. |
