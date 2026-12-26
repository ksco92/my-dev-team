---
difficulty: low
priority: p2
status: done
---

## Context

Five candidates surfaced across a six-PR Rust/Arrow/Python performance delivery series
(`oss-reviewer`, `code-health`, `pr-reviewer`, and `security-review` proposals). All existing plugin
lesson lists are at or under their `lesson-lint` budgets, and the lesson outbox is empty. This
ticket records the `lessons` skill's decisions and evidence for all five candidates (2 keeps, 1
fold, 1 merge, 1 drop) so one change lands the four cross-repository rules cleanly without pushing
any list over budget or increasing Phase 4/5 unconditional context load.

## Requirements

Each row is applied verbatim; no neighbour bullet or section is reworded in passing.

- [x] Candidate 1 (`oss-reviewer` proposal: GIL-release test rigor for native Python extensions):
      **keep**, new bullet under `## Learned patterns` in
      `plugins/dev-team/context/python-bindings-coding-guide.md`:
      `A test proving a native extension releases the GIL verifies that a sibling Python thread records interior ticks and a bounded maximum pause during a call lasting tens of milliseconds, not merely that a counter incremented between entry and return.`
- [x] Candidate 2 (`code-health` repo-rule proposal: single home for `FxHasher` DoS posture and
      table inventory): **drop** — ground 4 (repo-specific; landed in the target repository's local
      `.claude/rules/ignore-order-hashing.md`, which is gitignored under `.git/info/exclude` per
      that repository's local-rules policy).
- [x] Candidate 3 (`oss-reviewer` proposal: private review-harness tool names and rule codes in
      public PR bodies): **fold** into
      `plugins/dev-team/skills/oss-reviewer/references/beyond-source.md`, `### 5.23`, extending the
      existing attribution-ban check and regex to flag `preflight-scan`, `gate-ledger`,
      `AI001`–`AI011`, `CH001`–`CH008`, and `DOC001`–`DOC007` when the repository itself does not
      define them, while excluding repositories that ship or document those tools.
- [x] Candidate 4 (`pr-reviewer` proposal: never classify a fast-path guard mutant as equivalent
      without a boundary reproducer): **merge** into the existing
      `A surviving mutant argued "equivalent"` bullet in `plugins/dev-team/agents/pr-reviewer.md`
      (`## Learned patterns`), preserving the exact trigger phrase and cost-control rule while
      requiring a minimal boundary reproducer that flips the mutated guard true before accepting a
      fast-path guard survivor as equivalent.
- [x] Candidate 5 (`security-review` proposal: sharded `take` + `concat` on Arrow byte-view arrays):
      **keep**, new bullet under `## Learned patterns` → `### Arrow, buffers and spill files` in
      `plugins/dev-team/context/rust-coding-guide.md`:
      `Sharding an Arrow byte-view array (\`Utf8View\` or \`BinaryView\`) with
      \`arrow_select::take\` and rejoining with \`arrow_select::concat\` clones \`data_buffers\`
      into every shard and appends them without deduplication, multiplying IPC bytes and reported
      memory by the shard count while logical equality still passes. Always test byte-view sharding
      with out-of-line values longer than 12 bytes and assert \`data_buffers().len()\` or IPC byte
      size parity against the unsharded path.`
- [x] Bump `version` from `0.34.7` to `0.34.8` in `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, and `README.md` (status line).
- [x] Commit this ticket file (`docs/plan/lessons-gil-hygiene-mutants-byteview.md`) with
      `status: done` and every requirement checked.
- [x] The PR body carries the full `lessons` skill section 6 report: inventory table of all lists,
      candidates table, decision table (first words, decision, destination, evidence, trigger-word
      `git grep` hits, and before/after quotes for the fold and merged bullet), count per decision
      (2 keep, 1 fold, 1 merge, 1 drop; total 5), and Phase 4/5 byte totals.

## Acceptance Criteria

- [x] The two keeps, one fold, and one merge land verbatim in
      `plugins/dev-team/context/python-bindings-coding-guide.md`,
      `plugins/dev-team/skills/oss-reviewer/references/beyond-source.md`,
      `plugins/dev-team/agents/pr-reviewer.md`, and `plugins/dev-team/context/rust-coding-guide.md`
      without altering unrelated bullets or sections.
- [x] Resulting bullet counts: `context/python-bindings-coding-guide.md` 1/25,
      `agents/pr-reviewer.md` 19/20 (unchanged), `context/rust-coding-guide.md` 24/25; Phase 4
      unconditional load remains 17,013 bytes and Phase 5 unconditional load remains 17,928 bytes
      (both unchanged and under 18,000 bytes).
- [x] Every non-eval local check listed in `AGENTS.md` passes (`claude plugin validate` strict on
      marketplace and plugin, `shellcheck`, `py_compile`, `prettier@3.6.2 --check` on all tracked
      `*.md`, all 11 Bash test scripts under `plugins/dev-team/tests/`, full-tree
      `plugins/dev-team/bin/lesson-lint`, and `preflight-scan --scope=full`).
- [x] `plugins/dev-team/.claude-plugin/plugin.json`, `plugins/dev-team/.codex-plugin/plugin.json`,
      `package.json`, and `README.md` all report `0.34.8`.
- [x] Zero AI-attribution strings exist in commits, files, or the PR body.

## Implementation Plan

1. Edit `plugins/dev-team/context/python-bindings-coding-guide.md` (keep C1),
   `plugins/dev-team/skills/oss-reviewer/references/beyond-source.md` (fold C3 into §5.23),
   `plugins/dev-team/agents/pr-reviewer.md` (merge C4 into the equivalent-mutant bullet), and
   `plugins/dev-team/context/rust-coding-guide.md` (keep C5 under Arrow, buffers and spill files).
2. Bump version `0.34.7` → `0.34.8` in `plugins/dev-team/.claude-plugin/plugin.json`,
   `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, and `README.md`.
3. Format touched Markdown files with `npx --yes prettier@3.6.2 --write`, then run every non-eval
   check in `AGENTS.md`.
4. Verify trigger-word `git grep -n -i` hits, commit, push
   `chore/lessons-gil-hygiene-mutants-byteview`, and open the PR against `main` with the full
   section 6 report in the PR body.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Changing hooks, scripts, or eval cases.
- Rewording unrelated bullets in any lesson list.
