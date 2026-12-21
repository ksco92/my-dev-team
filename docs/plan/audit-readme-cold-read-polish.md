---
difficulty: medium
priority: p2
status: done
---

## Context

Address the remaining adoption friction surfaced by the post-restructure cold read of `README.md`:
make global guard-hook scope explicit, surface `dev-process.default.md` defaults and `/tpm` human
checkpoints, split detailed per-harness installer flags and adapter options into
`docs/reference/harness-setup.md`, label `lessons` as maintainer-only, clarify `fable` override
guidance for Claude Code adopters, and close the remaining cross-harness parity ambiguities.

## Requirements

- [x] State explicitly in `README.md` (`## Guard hooks`) that `merge-gate.sh` and
      `attribution-guard.sh` run on every matching shell command across all repositories while the
      plugin is enabled (not only during `/tpm`), and that `<ledger-root>/.bypass` or disabling the
      plugin is the escape hatch (no per-repo opt-out).
- [x] Move detailed per-harness installer flags, symlink layouts, `install-agy --source`,
      `install-codex --codex-bin` / `CODEX_BIN` / `--source` / `--skip-plugin`, and Pi `run_agent` /
      `manage_agents` parameters into `docs/reference/harness-setup.md`, keeping
      `## Setup and     usage` in `README.md` scannable (~35–45 lines) with install,
      update/uninstall, invocation syntax, and a link to `docs/reference/harness-setup.md`.
- [x] In `README.md` (`### First run` and `## How it works`), clarify `/tpm` human checkpoints
      (confirms scope and assumptions before writing code, then runs implementation, gates, and
      merge autonomously unless configured or instructed to pause before merge) and surface
      `dev-process.default.md` defaults (95% new-code coverage target and per-change version bump).
- [x] Keep `fable` in `plugins/dev-team/context/dev-process.default.md` (Option a), and note in
      `README.md` (under Claude Code setup / `## Configuring DEV_PROCESS.md`) that Claude Code users
      without `fable` should override `## Models` in `~/.config/dev-team/DEV_PROCESS.md`.
- [x] Label `lessons` as plugin-maintainer-only (`lessons` in the skills table and drop `/lessons`
      from the adopter quick-invoke lists under Claude Code, Antigravity, and Pi; note it under
      `## Contributing`).
- [x] Close parity ambiguities: list all five adopter skills for Codex (`$dev-team:tpm`,
      `$dev-team:pm`, `$dev-team:deep-research`, `$dev-team:audit`, `$dev-team:oss-reviewer`), and
      state clearly in the `security-review` row that `fable` is avoided because its classifiers can
      refuse security analysis and that Antigravity, Pi (`backend: "pi"`), and Codex audit the
      explicit diff directly without Claude Code's built-in `security-review` skill.
- [x] Break the `DEV_PROCESS.md` lookup order in `README.md` into a concise 3-item numbered list
      (preserving `non-absolute overrides ignored` and legacy `~/.claude/DEV_PROCESS.md` accuracy),
      add a one-clause explanation of `## Experiment` (`experiment/<topic>` branches skipping
      tickets/gates until merged back), and explain `ponytail:` simplification comments briefly when
      linking `docs/reference/preflight-rules.md`.
- [x] Bump `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, and `README.md` status version by one patch
      (`0.34.5` -> `0.34.6`) and commit this plan file with `status: done`.

## Implementation Plan

- Create `docs/reference/harness-setup.md` holding per-harness install/update/uninstall flags,
  symlink layouts, `CODEX_BIN`, `--source`, and Pi `run_agent`/`manage_agents` details moved from
  `README.md`.
- Refine `README.md` to stay <= 250 lines with 0 em-dashes while keeping `## Setup and usage` ahead
  of `## Guard hooks` per `plugins/dev-team/skills/readme-writer/SKILL.md` §2.
- Verify all links, anchors, descriptions, manifest validations, `preflight-scan --scope=full`, and
  Prettier formatting.

## Acceptance Criteria

- [x] Root `README.md` is <= 250 lines, 0 em-dashes, passes `preflight-scan --scope=full` and all
      `readme-writer` review checks (`DOC001`–`DOC007`, exact 8-way description alignment, valid
      links/anchors, verified commands, `## License` last).
- [x] `docs/reference/harness-setup.md` carries every moved flag/env-var/adapter detail cleanly with
      zero cross-file prose duplication and valid links/anchors.
- [x] All non-eval local checks in `AGENTS.md` (`claude plugin validate --strict`, `shellcheck`,
      `py_compile`, `prettier --check`, all 11 `.test.sh` suites, `lesson-lint`, and
      `preflight-scan --scope=full`) exit `0`.
- [x] `docs/plan/audit-readme-cold-read-polish.md` is committed with `status: done`.

## Dependencies

- Blocked by: audit-readme-restructure · Blocks: none

## Out of Scope

- Changes to `plugins/dev-team/context/dev-process.default.md`, hook scripts, installers, or test
  suites.
