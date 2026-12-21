---
difficulty: medium
priority: p1
status: done
---

## Context

Restructure root `README.md` to resolve adoption blockers found during the repository cold read,
document previously undocumented CLI and environment options (`GATE_LEDGER_GATES`, `CODEX_BIN`,
`install-agy --source`), split internal reference tables into `docs/reference/`, and clarify
placeholder model names in `docs/examples/models-routing-examples.md`.

## Requirements

- [x] Explain what happens when you invoke each user-facing skill (`/tpm`, `/pm`, `/deep-research`,
      `/audit`, `/lessons`, and `/oss-reviewer`).
- [x] Clearly separate the 6 user-invocable skills from the 2 internal skills (`code-health`,
      `readme-writer`) and the 8 agents (`implementer`, `pr-reviewer`, `code-health-reviewer`,
      `oss-readiness-reviewer`, `readme-reviewer`, `security-reviewer`, `cold-reader`, `researcher`)
      invoked by workflows and gates.
- [x] Give each harness (**Claude Code**, **Antigravity**, **Pi**, **Codex**) a dedicated Setup and
      Usage subsection covering install, update, uninstall, invocation syntax, and harness-specific
      options/env vars (`install-agy --source`, `CODEX_BIN`, Pi's `run_agent`/`manage_agents`
      tools).
- [x] Restructure root `README.md` (<= 250 lines, <= 0.8 em-dashes/100w) preserving title, CI badge,
      bold exact one-line description (`DOC006`), dated status line, `## Contents` ToC (`DOC007`),
      `## Setup and usage` (runtime floor with `python3` `3.11+`, four harness subsections, and
      `### First run`) ahead of `## How it works` (built-in default `DEV_PROCESS.md` behavior and
      all 8 stack guides), `## Guard hooks` (hook blast radius and owner-only `.bypass`),
      `## Configuring DEV_PROCESS.md` (single lookup-order block with
      `non-absolute overrides ignored`, clickable links, minimal `gates:` YAML snippet,
      `GATE_LEDGER_GATES`, `## Models` and `## Experiment`), `## Review gates and preflight checks`
      (5-gate table covering `security-review` across all four harnesses), `## Contributing`, and
      `## License` last.
- [x] Create `docs/reference/preflight-rules.md` with the 26-row `preflight-scan` table, CLI flags
      and exit codes, `.dev-team/public-surface-deny.txt` details, and `ponytail:` (`CH005`) marker
      definition.
- [x] Create `docs/reference/hooks-and-ledger.md` with `merge-gate.sh` and `attribution-guard.sh`
      tables, the `verdict-guard.sh` / Pi `verdictValid` failure-mode matrix, `gate-ledger` CLI,
      `.history.jsonl`, `stats`/`reset`, slugging, `GATE_LEDGER_GATES`, and `.bypass` mechanics.
- [x] Clarify in `docs/examples/models-routing-examples.md` that `fable`, `neon`, and
      `litellm/kimi-k3` are example alias/placeholder model IDs.
- [x] Bump `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, and `README.md` status version by one patch
      (`0.34.4` -> `0.34.5`) and commit this plan file with `status: done`.

## Implementation Plan

- Restructure `README.md` per `plugins/dev-team/skills/readme-writer/SKILL.md` and move dense
  reference tables into `docs/reference/preflight-rules.md` and
  `docs/reference/hooks-and-ledger.md`.
- Clarify example model IDs in `docs/examples/models-routing-examples.md`.
- Verify all links, anchors, descriptions, manifest validations, and Prettier formatting.

## Acceptance Criteria

- [x] Root `README.md` is <= 250 lines and passes `preflight-scan --scope=full` and `readme-writer`
      review checks (`DOC001`–`DOC007`, exact description alignment, valid links/anchors, verified
      commands, runtime floor, `## License` last).
- [x] Every user-facing skill explains what happens when invoked; user-facing vs internal skills and
      agents are separated; all four harnesses have dedicated Setup and Usage subsections.
- [x] All non-eval local checks in `AGENTS.md` (`claude plugin validate --strict`, `shellcheck`,
      `py_compile`, `prettier --check`, all 11 `.test.sh` suites, `lesson-lint`, and
      `preflight-scan --scope=full`) exit `0`.
- [x] `docs/plan/audit-readme-restructure.md` is committed with `status: done`.

## Dependencies

- Blocked by: audit-packaging-and-config-hygiene · Blocks: none

## Out of Scope

- Changes to production hook/CLI scripts or test suites.
