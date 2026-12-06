---
difficulty: medium
priority: p1
status: done
---

## Context

The five LLM review gates (`readme-reviewer`, `oss-reviewer`, `code-health-reviewer`, `pr-reviewer`,
`security-reviewer`) still spend review turns catching mechanical defects — license/manifest
mismatches, README status/version drift, description misalignment, README structure rules, em-dash
density in docs, repo-local public-surface leaks, persuasion/evidence phrases in source comments,
and copy-pasted Python test helpers across test files. Moving those checks into the zero-dependency
Python stdlib `plugins/dev-team/bin/preflight-scan` and adding a pre-gate
`preflight-scan --scope=diff` short-circuit to `/tpm` Phase 5.1 catches mechanical defects before
any LLM gate is spawned.

## Requirements

- [ ] Extend `plugins/dev-team/bin/preflight-scan` (pure Python 3 stdlib, every function `<= 60`
      code lines, clean Sphinx docstrings, comment ratio well below 40%):
  - **`DOC003` (extended):** map standard `LICENSE` SPDX bodies (`MIT`, `Apache-2.0`, `GPL-2.0` /
    `GPL-3.0`, `BSD-3-Clause`, `BSD-2-Clause`, `ISC`, `MPL-2.0`, `BSL-1.0`, `Unlicense`) and verify
    every manifest declaring a `license` field (`package.json`, `pyproject.toml`, `Cargo.toml`,
    `.claude-plugin/plugin.json`, `plugins/*/.claude-plugin/plugin.json`,
    `.claude-plugin/marketplace.json`) agrees with `LICENSE` (handling SPDX `OR`/`AND` expressions
    and GPL `-only`/`-or-later` suffixes). Emit `DOC003` (`BLOCKER`) on mismatch. Trigger when
    `scope == "full"`, `LICENSE` is in scope, or any manifest is in scope.
  - **`DOC005`:** check root `README.md` (outside code fences) for `Status (<Month> <YYYY>): ...`
    when `scope == "full"`, `README.md` is in scope, or any version-bearing manifest is in scope.
    - Emit `DOC005` (`MEDIUM`) if the last day of `<Month> <YYYY>` is more than 90 days before
      today.
    - When the status line contains a semver token (`vX.Y.Z` with optional prerelease/build),
      compare it against the `version` field in every version-bearing manifest (`package.json`,
      `pyproject.toml` `[project].version`, `Cargo.toml` `[package].version`,
      `.claude-plugin/plugin.json`, `plugins/*/.claude-plugin/plugin.json`); emit `DOC005` (`HIGH`)
      on mismatch.
  - **`DOC006`:** description alignment between root `README.md` and description-bearing manifests
    (`package.json`, `pyproject.toml`, `Cargo.toml`, `.claude-plugin/plugin.json`,
    `plugins/*/.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`). Trigger when
    `scope == "full"`, `README.md` is in scope, or any description-bearing manifest is in scope.
    Extract normalized prose paragraphs before the first `## ` heading in root `README.md` (skipping
    H1, badges/images, HTML comments, and blockquotes; collapsing wrapped whitespace and stripping
    surrounding `**` / `*`), and emit `DOC006` (`HIGH`) for any manifest `description` that matches
    none of them.
  - **`DOC007`:** root `README.md` structure when `scope == "full"` or `README.md` is in scope:
    - Table of contents required when root `README.md` has `>= 100` lines (`## Contents` /
      `## Table of Contents` heading or at least 3 list items linking to `#` anchors) — `MEDIUM`.
    - When a `## License` heading is present, it must be the last `## ` heading — `MEDIUM`.
    - Badge image count before the first `## ` heading must be `<= 7` — `MEDIUM`.
  - **`AI010`:** optional repo-local public-surface denylist at `.claude/public-surface-deny.txt`
    (one literal term per line, blank lines and `#` comments ignored; silently skipped when absent).
    Scan all in-scope tracked text files (excluding `.claude/public-surface-deny.txt` itself)
    case-insensitively with token boundaries for identifier-like terms and substring match for terms
    containing `/` or whitespace; emit `AI010` (`CRITICAL`) on match.
  - **`AI011`:** em-dash (`—`) density in in-scope non-test Markdown docs (`README.md` or
    `docs/**/*.md` / `doc/**/*.md`, outside code fences and inline code spans, minimum 100 words):
    `> 1.5` per 100 words is `HIGH`, `> 0.8` per 100 words is `INFO`.
  - **`CH003` (extended) & `CH007`:**
    - Extend `CH003` (`INFO`, non-test source comments) with Part B10 persuasion/defense phrases:
      `genuinely`, `precisely`, `perfectly`, `faithful`, `faithfully reproduced`, `exactly like`,
      `not a gap`, `rare in practice`, `accepted, documented limitation`.
    - Add `CH007`: non-test source comments containing Part B8 test-evidence phrases
      (`confirmed empirically`, `verified against`) emit `CH007` (`HIGH`); any source comment
      (including tests) containing Part B17 ordinal sibling references (`the previous test`,
      `the test above`, `the test below`) emits `CH007` (`MEDIUM`).
  - **`CH008`:** cross-file duplicate Python test helper detection across tracked Python test files
    (excluding `conftest.py`). Run when `scope == "full"` or at least one Python test file is in
    scope. For top-level `def`/`async def` functions not starting with `test_` that have `>= 4`
    statements (excluding a leading docstring) and span `>= 8` lines, hash the normalized AST
    arguments + body (`include_attributes=False`); when identical bodies appear in 2+ distinct test
    files and at least one file is in scope, emit `CH008` (`HIGH`) on each in-scope duplicate.
- [ ] Add a pre-gate deterministic short-circuit to `plugins/dev-team/skills/tpm/SKILL.md` under
      `### 5.1 The five gates`: before launching the five review gates on any PR head (first round
      and fix rounds), run `${CLAUDE_PLUGIN_ROOT}/bin/preflight-scan --scope=diff`; if it exits
      non-zero, bounce its findings straight back to the implementer without spawning any LLM review
      gates, and re-run until exit `0`.
- [ ] Update rule lists and delegation notes in:
  - `plugins/dev-team/skills/readme-writer/SKILL.md` (`DOC001`–`DOC007`, `AI008`, `AI011`, `CH004`)
  - `plugins/dev-team/skills/oss-reviewer/SKILL.md` (`AI001`–`AI011`, `DOC003`, `CH008`) and
    `plugins/dev-team/skills/oss-reviewer/references/ai-tells.md`
  - `plugins/dev-team/skills/code-health/SKILL.md` (`CH001`–`CH008`)
  - `README.md` (`## Preflight scan` rule ranges and
    `Status (December 2026): active development (v0.22.0); ...`)
- [ ] Add positive and negative unit/integration tests for every new and extended rule (`DOC003`
      manifest mismatch + SPDX expression match, `DOC005` version mismatch + stale date + clean
      no-version status, `DOC006` match with wrapped/bold paragraph + mismatch, `DOC007` missing ToC
      / license-not-last / >7 badges + clean, `AI010` denylist hit + absent file skip + self-skip,
      `AI011` >1.5 HIGH + 0.8–1.5 INFO + fenced/short/non-doc skip, `CH003` extended phrases,
      `CH007` B8 + B17, `CH008` cross-file duplicate helper + distinct/short helper skip) in
      `plugins/dev-team/tests/preflight-scan.test.sh`.
- [ ] Bump `version` from `0.21.1` to `0.22.0` across `plugins/dev-team/.claude-plugin/plugin.json`,
      root `package.json`, and `README.md` status line.
- [ ] Commit `docs/plan/preflight-scan-expansion.md` with `status: done`.

## Acceptance Criteria

- [ ] `plugins/dev-team/bin/preflight-scan --scope=full --repo .` and
      `--scope=diff --base origin/main --repo .` both exit `0` cleanly on this repository.
- [ ] Every function in `plugins/dev-team/bin/preflight-scan` has `<= 60` code lines and module
      comment/docstring prose ratio stays well below 40%.
- [ ] All local checks in `CLAUDE.md` pass (`claude plugin validate --strict` on both manifests,
      `python3 -m py_compile`, `prettier@3.6.2 --check`, `lesson-lint`, and all `*.test.sh`
      including expanded `preflight-scan.test.sh`).
- [ ] Every rule listed in `README.md`, `readme-writer/SKILL.md`, `oss-reviewer/SKILL.md`,
      `oss-reviewer/references/ai-tells.md`, and `code-health/SKILL.md` matches the exact rule IDs
      emitted by `plugins/dev-team/bin/preflight-scan`.
- [ ] `plugins/dev-team/skills/tpm/SKILL.md` Phase 5.1 specifies running
      `preflight-scan --scope=diff` before spawning the five review gates and bouncing failures
      directly to the implementer.

## Implementation Plan

1. Refactor/extend `plugins/dev-team/bin/preflight-scan` with modular stdlib helper functions
   (`<= 60` code lines each) implementing `DOC003` manifest matching, `DOC005`, `DOC006`, `DOC007`,
   `AI010`, `AI011`, `CH003` extensions, `CH007`, and `CH008`.
2. Add comprehensive positive and negative test cases to
   `plugins/dev-team/tests/preflight-scan.test.sh`.
3. Update `plugins/dev-team/skills/tpm/SKILL.md` (Phase 5.1 pre-gate short-circuit),
   `plugins/dev-team/skills/readme-writer/SKILL.md`,
   `plugins/dev-team/skills/oss-reviewer/SKILL.md`,
   `plugins/dev-team/skills/oss-reviewer/references/ai-tells.md`,
   `plugins/dev-team/skills/code-health/SKILL.md`, and `README.md`.
4. Bump `version` to `0.22.0` in `plugins/dev-team/.claude-plugin/plugin.json`, `package.json`, and
   `README.md`, and mark `docs/plan/preflight-scan-expansion.md` `status: done`.
5. Run all `CLAUDE.md` checks plus `preflight-scan --scope=full` and `--scope=diff` against the
   worktree.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Adding Python AST lint rules to external linters or adding Rust/TypeScript-specific AST checks.
- Adding a `.claude/public-surface-deny.txt` file to this public repository (the file is optional
  and repo-local).
