---
difficulty: low
priority: p2
status: done
---

## Context

Five candidates surfaced during a Rust/Python audit and multi-PR delivery run (one `pr-reviewer`
proposal and four orchestrator-observed candidates). All 27 plugin lesson lists are currently at or
under their `lesson-lint` budgets, and the lesson outbox is empty. This ticket records the `lessons`
skill's decisions and evidence for all five candidates (2 folds, 1 keep, 2 drops) so one change
lands the verified rules cleanly without pushing any list over budget or exceeding the 18 KB Phase
4/5 unconditional context ceiling.

## Requirements

Each row is applied verbatim; no neighbour bullet or section is reworded in passing.

- [x] Candidate 1 (`pr-reviewer` proposal: shared `CARGO_TARGET_DIR` under parallel
      `cargo-mutants -j N`): **fold** into `plugins/dev-team/context/rust-coding-guide.md`,
      `## 4. Testing Conventions`, immediately after the ``**`cargo-mutants` TIMEOUT.**`` bullet: "-
      **`cargo-mutants` parallel isolation.** Never share one `CARGO_TARGET_DIR` across parallel
      `cargo-mutants -j N` scratch builds: concurrent workers racing on one target directory can
      turn an unviable mutant into a false `CaughtMutant` test failure, so omit `CARGO_TARGET_DIR`
      or pass `-j 1` when isolating mutant builds."
- [x] Candidate 2 (orchestrator-observed: feature-gated modules in `cargo-mutants`): **fold** into
      `plugins/dev-team/context/rust-coding-guide.md`, `## 2. Quality Gates`, updating the
      `**Mutation testing (\`cargo mutants\`) is the coverage-quality
      check\*\*`bullet from     "Too slow for every check; run it per milestone as its own`make
      mutants`target and triage     every missed mutant (fix or explicitly justify)." to "Too slow for every check; run it per     milestone as its own`make
      mutants`target (and`--in-diff`on PRs), exclude feature-gated     modules not compiled under default features in`.cargo/mutants.toml`(or test them with    `--features`,
      since default runs report uncompiled modules as missed), and triage every missed mutant (fix
      or explicitly justify)."
- [x] Candidate 3 (orchestrator-observed: `git -C <dir> pull` blocked by `merge-gate.sh`): **drop**
      — ground 2 (hook-enforced: `plugins/dev-team/hooks/merge-gate.sh:17,115-118` deterministically
      rejects `git -C <dir> pull` with exit 2 and prints the exact remediation).
- [x] Candidate 4 (orchestrator-observed hypothesis: concurrent `gate-ledger record` race on a new
      head): **drop** — ground 3 (not true: `plugins/dev-team/bin/gate-ledger:161-189` holds
      `fcntl.flock(fd, fcntl.LOCK_EX)` and writes atomically via `tempfile.mkstemp` + `os.replace`;
      resetting on a different head is already stated in
      `plugins/dev-team/context/tpm/gates.md:12-14`, ground 1).
- [x] Candidate 5 (orchestrator-observed: post-merge publish workflow failures after green PR
      checks): **keep**, new bullet at the end of `plugins/dev-team/context/tpm/gates.md`:
      `After merging a version-bumping change in a repository whose merge triggers a publish workflow, inspect the publish workflow run and its annotations before treating the release as live; a retired runner or OIDC failure blocks publishing even when every PR check passed.`
- [x] Bump `version` from `0.34.6` to `0.34.7` in `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, and `README.md` (status line).
- [x] Commit this ticket file (`docs/plan/lessons-rust-mutants-and-publish.md`) with `status: done`
      and every requirement checked.
- [x] The PR body carries the full `lessons` skill section 6 report: inventory table of all 27
      lists, candidates table, decision table (first words, decision, destination, evidence,
      trigger-word `git grep` hits, and before/after quotes for both folds), count per decision (2
      fold, 1 keep, 2 drop; total 5), and Phase 4/5 byte totals.

## Acceptance Criteria

- [x] Both folds and the keep land verbatim in `plugins/dev-team/context/rust-coding-guide.md` and
      `plugins/dev-team/context/tpm/gates.md` without altering unrelated bullets or sections.
- [x] Resulting bullet counts: `context/rust-coding-guide.md` 23/25 (unchanged),
      `context/tpm/gates.md` 24/30; Phase 4 unconditional load remains 17,013 bytes and Phase 5
      unconditional load remains under 18,000 bytes.
- [x] Every non-eval local check listed in `AGENTS.md` passes (`claude plugin validate` strict on
      marketplace and plugin, `shellcheck`, `py_compile`, `prettier@3.6.2 --check` on all tracked
      `*.md`, all 11 Bash test scripts under `plugins/dev-team/tests/`, full-tree
      `plugins/dev-team/bin/lesson-lint`, and `preflight-scan --scope=full`).
- [x] `plugins/dev-team/.claude-plugin/plugin.json`, `plugins/dev-team/.codex-plugin/plugin.json`,
      `package.json`, and `README.md` all report `0.34.7`.
- [x] Zero AI-attribution strings exist in commits, files, or the PR body.

## Implementation Plan

1. Edit `plugins/dev-team/context/rust-coding-guide.md` (fold C1 into §4 and C2 into §2) and
   `plugins/dev-team/context/tpm/gates.md` (append C5).
2. Bump version `0.34.6` → `0.34.7` in `plugins/dev-team/.claude-plugin/plugin.json`,
   `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, and `README.md`.
3. Update `docs/plan/lessons-rust-mutants-and-publish.md` to `status: done` and check off all
   requirements.
4. Format touched Markdown files with `npx --yes prettier@3.6.2 --write`, then run every non-eval
   check in `AGENTS.md`.
5. Verify trigger-word `git grep -n -i` hits, commit, push `chore/lessons-rust-mutants-and-publish`,
   and open the PR against `main` with the full section 6 report in the PR body.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Changing hooks, scripts, or eval cases.
- Rewording unrelated bullets in any lesson list.
