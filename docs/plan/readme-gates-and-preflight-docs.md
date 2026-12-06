---
difficulty: low
priority: p2
status: done
---

## Context

`README.md` currently mentions "five review gates" in its opening description and lists rule-code
ranges (`AI001`–`AI011`, `CH001`–`CH008`, `DOC001`–`DOC007`) under `## Preflight scan`, without
naming each gate, explaining what each gate owns, or explaining what each preflight rule code
checks. Adding a concise `## Review gates` section and a plain-English rule table under
`## Preflight scan` makes the repository self-explanatory on a first read while staying under the
250-line README budget.

## Requirements

- [ ] Add a `## Review gates` section to root `README.md` (with a matching ToC entry in
      `## Contents`, placed between `## DEV_PROCESS.md` and `## Verdict guard`) containing a short
      intro sentence (noting parallel execution, per-repo `gates:` override in `DEV_PROCESS.md`, and
      that findings block merge) and a 5-row table naming each gate (`pr-reviewer`, `code-health`,
      `oss-reviewer`, `security-review`, `readme-writer`), linking its agent file in
      `plugins/dev-team/agents/`, and stating what it checks (and that `security-review` always runs
      on Opus).
- [ ] Expand `## Preflight scan` in root `README.md` with a compact table explaining in plain
      English what every emitted rule code checks (`AI001`–`AI011`, `CH001`–`CH008`,
      `DOC001`–`DOC007`), matching the exact behavior of `plugins/dev-team/bin/preflight-scan`, and
      noting that `/tpm` runs `--scope=diff` before launching the five gates.
- [ ] Keep all example literal tokens that would trip `AI004`/`AI008`/`CH004` inside inline code
      spans (e.g., `` `TODO` ``, `` `WIP` ``, `` `Coming soon` ``, `` `<placeholder>` ``,
      `` `delve` ``, ` `[`crate::...`]` `), avoid em-dashes in `README.md`, and keep total
      `README.md` length `<= 250` lines.
- [ ] Bump `version` from `0.22.0` to `0.22.1` across `plugins/dev-team/.claude-plugin/plugin.json`,
      root `package.json`, and `README.md` (`Status (December 2026): active development (v0.22.1)`).
- [ ] Commit `docs/plan/readme-gates-and-preflight-docs.md` with `status: done`.

## Acceptance Criteria

- [ ] Root `README.md` is `<= 250` lines, has a ToC entry for every `##` heading in order, keeps
      `## License` last, and preserves the exact triple-match description.
- [ ] Every gate name and linked agent path in `## Review gates` matches `plugins/dev-team/agents/`
      and `plugins/dev-team/skills/tpm/SKILL.md`.
- [ ] Every one of the 26 rule codes (`AI001`–`AI011`, `CH001`–`CH008`, `DOC001`–`DOC007`) appears
      in `## Preflight scan` with an accurate plain-English summary matching
      `plugins/dev-team/bin/preflight-scan`.
- [ ] `plugins/dev-team/bin/preflight-scan --scope=full --repo .` and
      `--scope=diff --base origin/main --repo .` both exit `0`.
- [ ] All local checks in `CLAUDE.md` pass (`claude plugin validate --strict` on both manifests,
      `prettier@3.6.2 --check`, `lesson-lint`, and `*.test.sh`).

## Implementation Plan

1. Edit `README.md` to add `- [Review gates](#review-gates)`, `## Review gates`, the 26-rule
   reference table under `## Preflight scan`, and `v0.22.1` on the status line.
2. Bump `version` to `0.22.1` in `package.json` and `plugins/dev-team/.claude-plugin/plugin.json`,
   and mark `docs/plan/readme-gates-and-preflight-docs.md` `status: done`.
3. Run Prettier, `preflight-scan`, `lesson-lint`, and manifest validation.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Changing `preflight-scan` behavior or adding new rule codes.
- Changing skill or agent prompts.
