---
difficulty: medium
priority: p1
status: done
---

## Context

End-of-run `/lessons` distribution after the Codex integration slices (PRs #92–#95). The lesson
outbox (`~/.claude/lesson-outbox.md`) is empty; four candidates surfaced during the run (two
cross-repo technical lessons, two `my-dev-team`-specific items). All 26 plugin lesson lists sit
within their individual `lesson-lint` bullet caps, but three sit at their ceiling (`verification.md`
30/30, `agent-baseline.md` 25/25, `cdk-coding-guide.md` 25/25) and Phase 5's unconditional load
(`gates.md` + `findings.md` + `review-probes.md` + `mutation-probes.md`) is 21,347 bytes, over the
~18 KB total-phase budget in `plugins/dev-team/skills/lessons/SKILL.md`.

The orchestrating session audited all 26 lists (436 existing bullets + 4 candidates = 440 items),
verified every loader line, and linted every source file cleanly with
`plugins/dev-team/bin/lesson-lint` (exit 0, 0 warnings). Every bullet not named below is `keep`.

## Requirements

Apply each row verbatim — moved/folded rules keep their trigger words and substance, and no
neighbouring bullets are reworded.

### 1. Trigger-gate `mutation-probes.md` (Phase 5 total-phase budget)

- [x] `plugins/dev-team/skills/tpm/SKILL.md`: update the Phase 5 opening sentence so `gates.md`,
      `findings.md`, and `review-probes.md` load unconditionally before the first gate, while
      `mutation-probes.md` loads on trigger ("when a PR changes code or tests") alongside
      `server-probes.md`. Keep `tpm/SKILL.md` line count unchanged or lower.
- [x] `plugins/dev-team/context/tpm/mutation-probes.md`: update the header lead-in to
      `Read with \`review-probes.md\` before the first gate of a PR that changes code or tests.`
- [x] `plugins/dev-team/context/tpm/review-probes.md`: update the header lead-in to remove
      `and \`mutation-probes.md\`` (`Read with \`gates.md\` before the first gate of a run.`).
- [x] `plugins/dev-team/skills/lessons/SKILL.md`: update the Phase 5 unconditional-load
      parenthetical to ``Phase 5: `gates.md` + `findings.md` + `review-probes.md` `` so it matches
      `tpm/SKILL.md`.

### 2. Decision table (2 folds, 4 moves, 1 merge, 2 new keeps, 2 deferred; 428 existing bullets unchanged + 1 merge target rewritten in place = 440 total)

- [x] **Fold** `plugins/dev-team/context/tpm/gates.md` ("A gate reads a ticket body whole through
      the Read ticket operation, never through `head -N`; a truncated read reports a recorded
      accepted risk as missing.") into `plugins/dev-team/context/reviewer-baseline.md` section
      `## What a probe never does` (append as the final sentence of that paragraph) and delete the
      bullet from `gates.md`. - Loader lines for destination: `agents/code-health-reviewer.md:12`,
      `agents/oss-readiness-reviewer.md:12`, `agents/pr-reviewer.md:42`,
      `agents/readme-reviewer.md:12`, `agents/security-reviewer.md:10` (all five gates read
      `reviewer-baseline.md` first).
- [x] **Fold** `plugins/dev-team/context/agent-baseline.md` ("A scratch reviewer probe (Reviewer
      probe operation) is yours only if you created it: give it a directory name unique to your run
      (`<gate>-<pr>-<random suffix>`), and remove only that path, never a sibling under the same
      gates directory, which belongs to a concurrent reviewer.") into
      `plugins/dev-team/context/reviewer-baseline.md` section `## Reviewer probe` (insert right
      after the first sentence, keeping the unique `<gate>-<pr>-<random suffix>` naming and
      no-sibling-removal rule) and delete the bullet from `agent-baseline.md`. - Loader lines for
      destination: same five reviewer agent files above.
- [x] **Move** `plugins/dev-team/context/agent-baseline.md` ("After every fix round on a Python test
      file, run a duplicate-definition scan (`grep -E '^def test_' | sort | uniq -d`) and compare
      the collected count with the definition count; a re-appended block silently shadows the fixed
      copy and revives the defective one while the suite stays green.") verbatim to
      `plugins/dev-team/context/python-coding-guide.md` (`## Learned patterns`). - Loader lines:
      `context/policy.md:11`, `context/agent-baseline.md:50-53`, `agents/pr-reviewer.md:44-45`,
      `skills/code-health/SKILL.md:44` (Context Loading step 2), `skills/oss-reviewer/SKILL.md:61`
      (step 4).
- [x] **Move** `plugins/dev-team/context/tpm/review-probes.md` ("For a dependency pin, compare the
      manifest inside the downloaded tarball with the registry metadata and with the source manifest
      at the attested commit, compare the lockfile's `hasInstallScript` with whether the tarball
      carries an install script or a `binding.gyp` in its root, hash the tarball against the
      lockfile's integrity, and check that the provenance attestation's subject digest equals the
      tarball's hash before reading its commit; registry metadata alone can omit an install script
      the tarball carries.") verbatim to `plugins/dev-team/agents/security-reviewer.md`
      (`## Learned patterns`). - Loader line: `skills/tpm/SKILL.md:270` (`security-reviewer` runs
      unconditionally on every PR head at `top-gates`).
- [x] **Move** `plugins/dev-team/context/tpm/verification.md` ("A mutation is applied with an edit
      that fails when its pattern is absent and confirmed with `git diff` before a green run is
      trusted; BSD `sed '0,/re/'` leaves the file unchanged without an error.") and ("A mutant's
      count of failed tests is taken only from a run that ends with no collection or fixture error
      and no deselected test; a `-k` filter that skips the slow tests reports fewer failures than
      the full suite a reviewer runs.") verbatim to
      `plugins/dev-team/context/tpm/mutation-probes.md`, and trim `and mutations` from
      `verification.md`'s lead-in line (`test counts,`). - Loader line:
      `skills/tpm/SKILL.md:242-246` (loads `mutation-probes.md` before the first gate of every PR
      that changes code or tests).
- [x] **Merge** `plugins/dev-team/context/tpm/operations.md` ("In zsh, an ARN built as
      `$ACCT:role/...` loses `:r` to the history modifier; brace every expansion a colon follows, in
      a shipped walk-through's commands as well.") into the preceding bullet ("In zsh, `$SHA:<path>`
      applies a history modifier when the path starts with a modifier letter; write `${SHA}:<path>`
      in every `git show <rev>:<path>` proof command."), yielding one bullet:
      `In zsh, a colon after an unbraced variable (\`$SHA:<path>\`, \`$ACCT:role/...\`) applies a
      history modifier (\`:r\`, \`:h\`, \`:t\`); brace every expansion a colon follows
      (\`${SHA}:<path>\`, \`${ACCT}:role/...\`), in \`git show <rev>:<path>\` proof commands and
      shipped walk-throughs alike.`
- [x] **Keep (new candidate 1)** in `plugins/dev-team/context/agent-baseline.md`
      (`## Learned patterns`):
      `In unit tests for binary-resolution fallback chains that include a real host app-bundle path, inject the fallback path (not only the platform name) and unset override env vars at test startup, so every branch runs deterministically across OSes and a broken \`PATH\`
      lookup cannot spawn the live host binary.`
- [x] **Keep (new candidate 2)** in `plugins/dev-team/context/python-coding-guide.md`
      (`## Learned patterns`):
      `An executable Python script outside an installed package that imports a sibling helper module must add its resolved script directory to \`sys.path\`
      before that import (or run as an installed entry point), because \`PYTHONSAFEPATH=1\` omits
      the script directory from \`sys.path\`.`
- [x] **Deferred (candidates 3 & 4 — repo-specific to `ksco92/my-dev-team`, pending upcoming PR)**:
      do NOT add `preflight-scan` `#!` shebang detection or solo-maintainer `main` branch protection
      to the plugin's cross-repo files; record both in the PR body's decision table as `deferred`
      (excluded from plugin lesson files; pending the upcoming `my-dev-team` code & repo-rules PR,
      after which they close as ground-4 drops per
      `plugins/dev-team/skills/lessons/SKILL.md:103-106`).

### 3. Version bump, ticket closure, and verification

- [x] Bump version `0.29.0` -> `0.29.1` across all 4 files
      (`plugins/dev-team/.claude-plugin/plugin.json`, `plugins/dev-team/.codex-plugin/plugin.json`,
      `package.json`, `README.md` status line).
- [x] Commit this ticket file (`docs/plan/lessons-codex-run-distribution.md`) with `status: done`.
- [x] Verify every kept/moved/folded/merged rule's trigger words via `git grep -n -i` in the
      destination file, verify Phase 4 and Phase 5 unconditional byte totals are both `< 18,432`
      bytes, and verify zero lists are over budget via `plugins/dev-team/bin/lesson-lint`.
- [x] Run all local non-eval checks (`claude plugin validate`, `shellcheck`, `py_compile`,
      `prettier@3.6.2 --check`, `lesson-lint`, `preflight-scan --scope=full` and `--scope=diff`, and
      all 11 Bash test suites).
- [x] Include the full `/lessons` inventory, candidate table, decision table (with trigger-word
      hits), decision counts summing to `440`, and Phase 4 / Phase 5 byte totals in the PR body.
