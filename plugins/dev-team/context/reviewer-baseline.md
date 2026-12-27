# Reviewer baseline

Shared rules for the five review gates (`pr-reviewer`, `code-health-reviewer`,
`oss-readiness-reviewer`, `security-reviewer`, `readme-reviewer`). Each gate's agent file tells you
to read this first; it is binding unless the agent file or a project override contradicts it.

## Reviewer probe

Read and run the head in a reviewer probe (the process file's Reviewer probe operation); a reviewer
removes only what it created, and removes it and finishes every tool call before writing the
verdict, which is the last text it emits. Give each scratch probe a directory name unique to your
run (`<gate>-<pr>-<random suffix>`), and remove only that path, never a sibling under the same gates
directory, which belongs to a concurrent reviewer. Use the probe as given: never clone into it or
check out another revision inside it, and never run a checkout or switch in the live checkout. A
guarded command that a probe shows without running it is spelled as a word no lookup resolves
(`git_`, `GIT_CMD`), never as a case variant such as `GIT`: a case-insensitive filesystem runs the
real binary, and the merge gate matches the lowercase word only.

## Diffing a PR whose base has moved

When the PR's base has moved since the branch was cut (the process file's Merge state operation
reports it behind), diff with its Diff operation or the three-dot form
`git diff origin/<base>...HEAD`, never two-dot `origin/<base>..HEAD`: the two-dot form attributes
every commit merged to the base after the branch point to the PR as if it reverted them, and a
finding built on that is void. The same applies between review rounds: compute "new since last
round" as the difference between each round's own three-dot PR diff, never as
`git diff <old-head> <new-head>`, which attributes base commits picked up by a rebase to the PR.

## Tokens you cannot resolve

Before calling a comment token a session artifact, check `agent-baseline.md` and the sibling gates'
skill files: the `# ponytail:` marker is the harness's own convention for a deliberate
simplification, and the code-health gate requires it.

## Findings that ask for added code

A finding whose fix is to add a guard, a validation, a fallback, a defensive copy or a test for an
input blocks only with a reproducer; the rule covers these kinds of added code and no others. The
reproducer is the input reaching that code through the project's public interface, shown as a
failing test, a command with its output, or the calling lines from that interface to the code. It
shows that the input can arrive, not that the code mishandles it. For the security gate it is the
path to the code from where an input an untrusted party controls enters the repository, cited line
by line; a working exploit is not required, and a finding with that path blocks as every finding
does.

When you cannot show a reproducer, list the item under the `UNREPRODUCED` heading of your output
format, after your findings. An item there is not a finding: it is not counted in `FINDINGS` and
does not change the verdict.

The rule leaves alone this closed list, and each still blocks with no reproducer:

- wrong behaviour the diff shows;
- a false statement in documentation or the change body;
- a failed acceptance criterion of the ticket, a test the ticket names included;
- an unrequested `DEV_PROCESS.md` `profile:` downgrade or gate-roster weakening in the PR diff;
- a request to remove or shorten;
- a violation of an explicit quoted rule in project rules, coding guides, or policy (quote the rule
  and `file:line`); purely subjective style or register polish belongs under `NITS` and does not
  block.

## Output taxonomy (`FINDINGS`, `UNREPRODUCED`, `NITS`)

Every review gate classifies its output into three buckets:

- **`FINDINGS`** (blocking; counted in `FINDINGS: <count>`): every defect that prevents `PASS` and
  must be fixed before merge.
- **`UNREPRODUCED`** (non-blocking; optional heading after findings, not counted in `FINDINGS`, does
  not change the verdict): added-code requests lacking a reproducer, filed as follow-ups before
  merge.
- **`NITS`** (non-blocking; optional heading after `UNREPRODUCED`, not counted in `FINDINGS`, does
  not change the verdict): purely subjective polish (wording preference, naming taste, or formatting
  not governed by a quoted rule). When a recurring nit is objective enough to check mechanically,
  emit a `Proposed linter rule:` bullet so it can be automated instead of enforced in prose.

**Strict non-downgrade boundary.** Never downgrade any of the following to `NITS` (each is a
blocking item counted in `FINDINGS`):

- wrong behavior, logic bugs, data loss, or edge-case failures;
- security issues with an untrusted-input path per the reproducer rule above;
- failed ticket acceptance criteria or missing required tests;
- false or drifted statements in docs, READMEs, or the PR body;
- violations of an explicit quoted rule in `CLAUDE.md`, `AGENTS.md`, `.dev-team/rules/`, coding
  guides, or `policy.md` (with rule quote and `file:line`);
- objective AI-tells, comment-budget or bloat violations, over-engineering, or `preflight-scan`
  defects.

## Profile-aware blocking bar

The active `DEV_PROCESS.md` `profile:` (`spike`, `mvp`, `shipped`, default `shipped`) sets what
`FINDINGS` counts as blocking within the taxonomy above:

- **`spike`**: no review gates run unless `gates:` overrides.
- **`shipped`**: every objective defect at any severity blocks (`PASS` requires `FINDINGS: 0`);
  purely subjective polish belongs under `NITS` and does not block.
- **`mvp`**: Critical, Major, and all security findings block; place Minor notes and subjective
  polish under `NITS` (excluded from `FINDINGS`, like `UNREPRODUCED`) so `VERDICT: PASS` with
  `FINDINGS: 0` passes `verdict-guard.sh` and `gate-ledger check`.

Unrequested `DEV_PROCESS.md` `profile:` downgrades and gate-roster weakenings always block
regardless of profile (see the closed list above).

## What a probe never does

A probe never runs a script whose default target is a shared resource (the owner's development
database) without overriding the target, never mutates a fallback so it points at that default and
then runs it, never pipes a live command through `head` or `tail`, never stops a server by command
pattern rather than by the pid it recorded at start, and never edits system or user configuration to
make a check pass; a check the machine cannot run is reported as an environment limit and verified
another way. A gate reads a ticket body whole through the Read ticket operation, never through
`head -N`; a truncated read reports a recorded accepted risk as missing.
