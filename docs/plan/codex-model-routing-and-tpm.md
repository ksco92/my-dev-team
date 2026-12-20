---
difficulty: medium
priority: p1
status: done
---

# Codex Model Routing Defaults, TPM Orchestration Rules, and Documentation

## Context

With the Codex marketplace catalog, plugin manifest, hook adapter (`codex-hook.sh`), and installer
(`install-codex`) merged on `main`, the plugin needs built-in `### codex` model routing defaults
(using `inherit` + effort tiers because Codex exposes no floating model aliases), `Under Codex`
orchestration rules in `skills/tpm/SKILL.md`, and complete user documentation in `README.md`.

## Requirements

- [ ] Add `### codex` subsection (all 8 canonical roles using `inherit` + effort tiers `low` /
      `medium` / `high`, matching `### pi` since Codex has no floating model aliases) to:
  - `plugins/dev-team/context/dev-process.default.md`,
  - root `DEV_PROCESS.md` (keeping total character count comfortably under 9,500 UTF-8 chars so
    `session-context.sh process` and `session-context.sh models --harness codex` both inline without
    truncation).
- [ ] Add Codex model-routing examples (effort-tiered `inherit` default + optional mixed-model
      override example) to `docs/examples/models-routing-examples.md`.
- [ ] Add an **`Under Codex`** paragraph to `plugins/dev-team/skills/tpm/SKILL.md` (next to
      `Under Pi` and `Under Antigravity`) covering:
  - Tool mapping: `spawn_agent` for `Agent` (passing `agent_type`, `fork_turns="none"` whenever
    setting `model` or `reasoning_effort`, omitting `model` when `inherit`), `followup_task` for
    `SendMessage` on fix rounds, `wait_agent` to collect results, and injected `Plugin root` for
    `${CLAUDE_PLUGIN_ROOT}`.
  - Concurrency limit note: default 4 slots (orchestrator + 3 active workers), so batch 5 review
    gates (e.g., 3 + 2) unless `[agents] max_threads` is raised.
  - Sandbox & security gate notes: fetch live `gh` branch protection, repo description, and remote
    CI status in the orchestrator once when read-only subagents lack outbound network access; note
    `security-reviewer` runs its diff vulnerability review directly without Claude Code's built-in
    `security-review` skill when on Codex; verify the `GATE / VERDICT / HEAD / FINDINGS` block
    before `gate-ledger record` if `SubagentStop` is not active.
- [ ] Update `plugins/dev-team/tests/dev-process.test.sh` to verify `### codex` resolves cleanly on
      both `dev-process.default.md` and repo root `DEV_PROCESS.md` (all 8 roles) and that
      `session-context.sh process` and `session-context.sh models --harness codex` inline on
      `$REPO_ROOT`.
- [ ] Update `README.md` (following `readme-writer` checklist: keep `README.md` <= 250 lines, ToC
      accurate, `## License` last, description byte-identical across all 8 locations, 0 em-dashes):
  - `Status (December 2026)`: update version to `v0.29.0` and add Codex
    (`supports Claude Code, Antigravity, Pi, and Codex.`).
  - `## Installation`: add `### Codex` documenting `plugins/dev-team/bin/install-codex` (which
    generates `$CODEX_HOME/agents/*.toml`, merges dev-team hooks into `$CODEX_HOME/hooks.json` wired
    through `hooks/codex-hook.sh`, and registers `dev-team@ksco92` in the ChatGPT macOS app / Codex
    Plugins UI via `.agents/plugins/marketplace.json` and
    `plugins/dev-team/.codex-plugin/plugin.json`), plus `--codex-home`, `--skip-plugin`,
    `--uninstall`, and trusting hooks in `/hooks`.
  - `## Usage`: mention invoking skills in Codex / ChatGPT app (`$dev-team:tpm` / `@dev-team`).
  - `## DEV_PROCESS.md`: include `### codex` in the listed harness subsections.
  - `## Verdict guard`: note Codex registers `SubagentStop` via `codex-hook.sh verdict-guard` in
    `$CODEX_HOME/hooks.json` (and orchestrator verifies the block when hooks are not trusted).
- [ ] Bump versions together to `0.29.0` in `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, root `package.json`, and `README.md` status
      line.

## Acceptance Criteria

- [ ] All requirements verifiable from code, docs, and tests.
- [ ] `session-context.sh process` and `session-context.sh models --harness codex` both inline
      without hitting the 10,000-character truncation limit on this repo.
- [ ] `README.md` stays <= 250 lines with 0 em-dashes and 8-way byte-identical description.
- [ ] `bash plugins/dev-team/tests/dev-process.test.sh` and all other 10 test suites pass.
- [ ] `claude plugin validate`, `shellcheck`, `py_compile`, `prettier --check`, `lesson-lint`, and
      `preflight-scan --scope=full` pass.
- [ ] `docs/plan/codex-model-routing-and-tpm.md` committed with `status: done`.

## Implementation Plan

1. Add `### codex` tables to `plugins/dev-team/context/dev-process.default.md` and root
   `DEV_PROCESS.md`, plus examples in `docs/examples/models-routing-examples.md`.
2. Add the `Under Codex` paragraph to `plugins/dev-team/skills/tpm/SKILL.md`.
3. Extend `plugins/dev-team/tests/dev-process.test.sh` to cover all 8 `codex` roles on both
   `dev-process.default.md` and repo root `DEV_PROCESS.md`, plus `session-context.sh` inlining.
4. Update `README.md` (keeping <= 250 lines) and bump versions to `0.29.0` across all 4 files.
5. Run every non-eval check in `AGENTS.md` plus `preflight-scan --scope=full` and `--scope=diff`.

## Dependencies

- Blocked by: codex-plugin-manifest (done, PR #92), codex-hook-and-installer (done, PR #94) ·
  Blocks: none

## Out of Scope

- Modifying the user's real `~/.codex/` directory or Mac setup script.
- Re-documenting `AGENTS.md` layout (already updated by PR #92 and PR #94).
