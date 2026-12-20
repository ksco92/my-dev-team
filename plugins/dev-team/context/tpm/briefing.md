# tpm briefing rules

Binding rules for every implementer, reviewer, fix-round, and headless brief the `tpm` orchestrator
writes. Read with `fix-briefs.md` before the first brief of a run (Phase 4) and again before each
fix brief (5.2).

- Brief the `pr-reviewer` to simulate the pre-fix code path against the exact fixture literals
  whenever a change consolidates or reshapes a regression fixture — a merged fixture can pass a
  count-based guard under both the bug and the fix. When inline fixtures are replaced by one shared
  constant, require each replaced literal compared field by field with the constant and the guard
  mutated wherever a field differs; a swap that resets a deliberately inconsistent flag silently
  drops that test's coverage.
- Every gate and subagent brief forbids deleting outside the repo under work — no `/tmp` sweeps, no
  `*.log` sweeps; a sibling gate's `-p` report is written only at exit.
- Every headless `claude -p` brief states that the entire report goes in the single final message,
  forbids backgrounding anything to wait for a notification (a headless session never receives one),
  runs long commands in the foreground with a generous timeout, launches from a cwd with no Stop
  hook, and opens with a sanity check (`git log -1` shows the expected head and the diff holds the
  expected symbols, else stop). A buried report is recoverable from
  `~/.claude/projects/<cwd-slug>/<session>.jsonl`.
- Headless `claude -p`: `--allowedTools` is variadic and swallows a trailing prompt, so pass the
  prompt on stdin; a PreToolUse hook parsing a number out of a compound line takes the first match
  before stripping whitespace.
- Every cross-repo implementer brief opens with explicit workspace creation in the target repo
  (Create workspace operation) and states the process file's Primary checkout rule for the target. A
  repo that gitignores `.claude/*` follows the Gitignored `.claude` operation: verify `.git`
  resolves before any git op and keep runner scripts and logs inside the workspace, not the reapable
  scratchpad.
- Reviewer briefs name a uniquely named reviewer probe per gate, PR, and round (Reviewer probe
  operation), kept in a shell variable or a file named the same way, never the scratchpad root and
  never the live checkout; never detach, move, or remove a reviewer's probe, or a sibling gate's,
  while it may be running. After removing any workspace or probe, full-line `ps` scan for its path
  and kill what remains.
- When a required gate command outlasts a subagent's foreground cap, brief the hand-back up front
  (return pid and log path; the orchestrator watches and resumes with fast-ops-only instructions)
  instead of demanding a foreground run that cannot happen.
- Never write `\b` into an acceptance grep; specify substrings with plain `grep -rniE` and have the
  reviewer re-run the command as written.
- When the permission classifier denies a subagent the same benign edit three times, hand the step
  to a fresh implementer in the same workspace; never let the blocked agent route around the denial.
- Fix-loop validation scales to the delta (fast suite plus `max-lint mutate --diff main` or
  file-scoped `cargo mutants` on touched files each round, and only the targeted test file for
  manual semantic probes; full mutation run, largest parity case, and memory measurements once on
  the merging head), and never hold a push for pending verdicts because reviewers verify the final
  head once. No pre-push self-check list for standard implementers (owner decision); local/non-SOTA
  `trivial` runs follow the local pre-flight in `policy.md` before opening a PR for review gates.
- When briefing a recurring mechanical chore (version bump, release prep, changelog roll), derive
  the file checklist from the previous instance's actual commit (`git show <sha> --stat`), never
  from the documented convention alone; the precedent commit shows every real touch-point. A brief
  that names the files copies that `--stat` list verbatim.
- When an implementer defers half a slice citing environment limits, check the claim against the
  machine and the repo's own history before accepting it (memory, disk, what earlier slices ran
  here); a wrong capacity claim is a stopping-short signal, and the answer is "proceed, here is the
  evidence", not a re-plan. Accept a scope split only when the shipped half is mergeable on its own
  and the second half starts immediately.
- A numeric per-file target in an issue (a comment ratio, a line count) is recomputed at current
  main with the issue's own counting method at dispatch, the brief has the implementer reproduce
  that baseline with its counter before editing, and it states whether the target is reachable
  through the issue's in-scope edits alone; an unreachable target is amended before the implementer
  starts, not argued in the PR body.
- Every brief that touches a shared local resource (a database, a port) names a value unique to that
  agent, PR and round and forbids running any script whose default targets the owner's own resource;
  two gates for different PRs briefed with the same port collide.
- Implementer briefs push from a worktree as
  `git -C <wt> push --force-with-lease=<branch>:<sha> origin <branch>`, with `<sha>` the last SHA
  pushed (plain `-u origin <branch>` on the first push): the merge gate refuses a `-C` push that
  names no remote and literal non-trunk refspec, and its refusal reads as a permission error.
- Every rebase brief says: run the full `make check` (all targets, clippy included) and any CI leg
  that main added on the rebased head before the push, and re-derive at that head every line-number
  cite and pasted diff stat in the PR body; where the squash message is built from the commit
  messages, the final rebase leaves one commit whose subject is the PR title.
- Brief every mutation run to check the mutant for undefined names, and that it compiles under the
  project's own settings, before trusting a failure, and to rerun a mutant that no longer compiles
  with the test runner's type diagnostics off before counting the site covered or dead; a mutant
  that swaps in an unimported symbol or fails the compile fails every test and reads as killed.
- Send a change you already know you will ask for (an implementer's open question, a stale test
  name) before dispatching gates on that head; a round on a head you will change is spent twice.
- When an acceptance grep over the test tree must return nothing for a name that a test has to prove
  absent from the output, brief the test to match a distinctive substring the grep pattern misses;
  otherwise the test file itself fails the grep.
- A brief's claim about a vendor's product carries the page URL, and the implementer quotes the page
  rather than the brief's paraphrase.
- A fact a gate brief states about the PR body or the head (a block that is present, a command that
  is shown) is printed from the host's copy before the brief goes out; gates build on a brief's
  context, and a false statement there comes back as a finding against the brief.
- Brief a live proof to name its evidence logs in the PR body by a directory name relative to the
  author's workspace, never an absolute local path.
