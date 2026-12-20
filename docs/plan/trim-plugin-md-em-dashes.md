---
difficulty: low
priority: p2
status: done
---

# Trim Pre-Existing Em-Dash Density and Land CLI-Validation Lesson

Originating PRs: https://github.com/ksco92/my-dev-team/pull/87 and
https://github.com/ksco92/my-dev-team/pull/88

## Context

A full-scope `oss-reviewer` pass during PR #87 surfaced five pre-existing plugin Markdown files
whose prose em-dash density exceeds the 0.8/100-word target (with one file above 1.5/100 words), and
PR #88 returned one cross-repo learned pattern for `implementer.md` (currently 12/20 bullets)
covering CLI argument validation regex sync when documenting new CLI formats.

## Requirements

- [ ] Reduce prose em-dash density below 0.8/100 words (replacing em-dashes with commas, colons,
      periods, or parentheses without changing meaning or breaking links/code spans) in:
  - `plugins/dev-team/skills/pm/SKILL.md` (currently 24 em-dashes in 955 prose words, 2.51/100w)
  - `plugins/dev-team/skills/readme-writer/SKILL.md` (currently 27 in 2,385 prose words, 1.13/100w)
  - `plugins/dev-team/agents/implementer.md` (currently 9 in 863 prose words, 1.04/100w)
  - `plugins/dev-team/skills/oss-reviewer/references/beyond-source.md` (currently 40 in 4,167 prose
    words, 0.96/100w)
  - `plugins/dev-team/skills/oss-reviewer/SKILL.md` (currently 7 in 857 prose words, 0.82/100w)
- [ ] Land the single candidate lesson from PR #88 into `plugins/dev-team/agents/implementer.md`
      under `## Learned patterns` (decision: `keep`, budget 13/20, trigger words: `CLI argument`,
      `validation regex`):
  - `When documenting a new accepted format for a CLI argument in usage prose or policy docs, check the argument's validation regex in the script and add accept/reject tests in the same change so documented formats do not fail at runtime.`
- [ ] Bump patch version from `0.25.0` to `0.25.1` in `plugins/dev-team/.claude-plugin/plugin.json`,
      root `package.json`, and `README.md` status line (`v0.25.1`). Decided merge order: this PR
      merges FIRST at `0.25.1`, before `agents-md-and-repo-dev-process-models` rebases to `0.25.2`.

## Acceptance Criteria

- [ ] Each of the five files has prose em-dash density strictly below 0.8/100 words (excluding
      frontmatter, fenced code blocks, and inline code spans).
- [ ] `plugins/dev-team/bin/lesson-lint $(git ls-files 'plugins/dev-team/*.md')` exits 0 with zero
      warnings; `implementer.md` bullet count is 13 (budget 20).
- [ ] `claude plugin validate` (both manifests `--strict`), `shellcheck`, `python3 -m py_compile`,
      `prettier@3.6.2 --check`, `preflight-scan --scope=diff`, `git diff --check`, and all 9 test
      scripts pass.
- [ ] One-line plugin description matches byte-for-byte across all 5 synced files (6 repo
      description fields, plus the live GitHub repo description).

## Implementation Plan

1. Replace excess prose em-dashes in the five listed files with clean punctuation (commas, colons,
   parentheses, or sentence breaks), preserving exact semantics and code/headings.
2. Append the single `implementer.md` learned pattern bullet under `## Learned patterns`.
3. Measure prose em-dash density on all five files to confirm every file is `< 0.8/100 words`.
4. Bump version `0.25.0` -> `0.25.1` in `plugin.json`, `package.json`, and `README.md` status line,
   commit this plan with `status: done`, and run every local check in `CLAUDE.md`.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Eval fixtures under `plugins/dev-team/evals/`.
- `AGENTS.md` / `CLAUDE.md` / `DEV_PROCESS.md` updates (tracked in
  `agents-md-and-repo-dev-process-models`).
