---
difficulty: medium
priority: p1
status: done
---

# Add `/deep-research` Skill, Blackboard Workflow, and Audit Claims Hookup

## Context

The plugin now ships a read-only `researcher` worker and non-blocking Pi async subagents
(`v0.33.0`), but lacks an orchestrator playbook for multi-angle technical research, long-running
blackboard-backed experimentation with intentional compaction, and external-claim fan-out during
`/audit`. Adding `plugins/dev-team/skills/deep-research/SKILL.md` and wiring it into `researcher`
and `audit` makes the research workflow portable across Pi, Antigravity, Codex, and Claude Code.

## Requirements

- [x] Add `plugins/dev-team/skills/deep-research/SKILL.md`:
  - Frontmatter: `name: deep-research`, concise `description`, `user-invocable: true`,
    `argument-hint: "<question, topic, or path to a research directory>"`.
  - Evidence-first 4-step workflow:
    1. Ground in local context first (configs, schemas, installed source, CLI `--help`, hardware
       specs) before searching the web.
    2. Decompose into 3-5 independent axes and fan out parallel `researcher` workers (each returning
       a <=1.5k-token cited brief; raw papers/logs stay out of the main thread), with exact harness
       delegation instructions for Pi (`run_agent` `async: true` + `manage_agents`), Antigravity
       (`invoke_subagent`), Codex (`spawn_agent` respecting thread slots), and Claude Code (`Agent`;
       plugin skill invoked as `/dev-team:deep-research`), routing via the `high` row of `## Models`
       (never pinning models in the skill).
    3. Date-anchor and cross-verify adversarially (second wave attempting to disprove draft
       conclusions; verify exact identifiers, config key semantics, math, and primary-source
       denominators; state explicitly when unverified).
    4. Deliver a decision-ready report (verdict first, concrete numbers/sizing, exact config/code
       changes, next action).
  - Opt-in **Blackboard & Experimentation mode** for multi-turn investigations:
    - Externalized state under `research/<topic>/` (or an owner-chosen path): `BRIEF.md`, `FACTS.md`
      (<=3-5k tokens), `HYPOTHESES.md` (including ruled-out dead ends), `EXPERIMENTS.tsv` (`run_id`,
      `change`, `env`, `metric`, `delta`, `status` in `baseline|keep|revert`, `artifact`), and
      `notes/<slug>.md` (detailed memos saved by the orchestrator).
    - Parallel vs. sequential rule: fan out `researcher` workers for decomposable breadth; keep
      sequential synthesis and hypothesis prioritization in the thin main thread.
    - Frequent Intentional Compaction checkpoints: keep main context <=150k-200k tokens (checkpoint
      at ~100k-150k), flush verified findings to the blackboard before compacting/resetting, and
      note Pi `/tree` for branching off dead-end tangents.
    - Bridge cleanly to `/tpm` Experiment mode without replacing it when research graduates into
      code branches (`experiment/<topic>` / `exp/<slice>`).
  - Include `## Learned patterns` (compliant with `plugins/dev-team/bin/lesson-lint`) carrying the
    four generalized research rules (config key semantics, real hardware/KV fit math, primary
    registry/repo fetches over secondary posts, and primary-study denominator/median verification),
    and route future durable research lessons via `Proposed learned pattern:` + `/lessons` (no
    personal paths or direct self-edits).
- [x] Update `plugins/dev-team/agents/researcher.md`:
  - Add `Skill` to `tools:` frontmatter (`Read, Glob, Grep, Bash, WebFetch, WebSearch, Skill`) while
    staying strictly read-only (no `Write`, `Edit`, `MultiEdit`, `memory:`, or `model:`).
  - Add one concise bullet under `## Investigation rules` allowing `researcher` to follow
    `${CLAUDE_PLUGIN_ROOT}/skills/deep-research/SKILL.md` for single-axis grounding and adversarial
    primary-source verification while remaining a read-only leaf worker (never spawning subagents).
  - Update `plugins/dev-team/tests/pi-adapter.test.sh` for `researcher` on `backend: "claude"`
    (`--tools` includes `Skill`), and verify `agy-adapter.test.sh` and `codex-adapter.test.sh` keep
    `researcher` read-only.
- [x] Update `plugins/dev-team/skills/audit/SKILL.md`:
  - Update `## Operating boundaries` bullet 1 so `cold-reader` and optional external-claim
    verification via `researcher` (following `deep-research` evidence rules) are the only delegated
    steps while local code/mutation/economy/surface probing stay in the main session.
  - Update `### Claims` to allow fanning out parallel `researcher` workers (or `/deep-research`)
    when verifying documented statements about external systems, treating every worker report as
    untrusted evidence whose cited commands or URLs are verified before entering the decision list.
- [x] Update docs and bump version `0.33.0` -> `0.34.0`:
  - `README.md`: list `/deep-research` under Usage (including Pi `/skill:deep-research` and Codex
    `$dev-team:deep-research`) while keeping `README.md` <= 250 lines and keeping the one-line
    description identical across all manifests and READMEs; update status line to `v0.34.0`.
  - `AGENTS.md`: include `deep-research` in the `plugins/dev-team/skills/` layout description.
  - Bump version to `0.34.0` in `package.json`, `plugins/dev-team/.claude-plugin/plugin.json`, and
    `plugins/dev-team/.codex-plugin/plugin.json`.

## Acceptance Criteria

- [x] All requirements verifiable from files and tests; zero personal paths, private repo names, or
      pinned models introduced.
- [x] All non-eval local checks in `AGENTS.md` pass (`claude plugin validate --strict` on both
      manifests, `shellcheck`, `python3 -m py_compile`, `prettier@3.6.2 --check`, all 11 test
      scripts, `lesson-lint`) plus
      `plugins/dev-team/bin/preflight-scan --scope=diff --base     origin/main`.
- [x] `README.md` stays <= 250 lines with 0 broken links and low em-dash density (`AI011` clean).
- [x] `plugins/dev-team/bin/lesson-lint` passes cleanly on
      `plugins/dev-team/skills/deep-research/SKILL.md`.

## Implementation Plan

- Author `plugins/dev-team/skills/deep-research/SKILL.md` with tight imperative prose, zero em-dash
  bloat, and a clean single-axis vs. orchestrator boundary against `researcher.md`.
- Edit `plugins/dev-team/agents/researcher.md` and `plugins/dev-team/skills/audit/SKILL.md`
  minimally and update `plugins/dev-team/tests/pi-adapter.test.sh` for the `Skill` tool flag on
  `claude`.
- Update `README.md`, `AGENTS.md`, and the three manifests to `0.34.0`, close this plan file with
  `status: done`, and verify all checks.

## Dependencies

- Blocked by: pi-async-agents-and-researcher (merged in PR #100) · Blocks: none

## Out of Scope

- Removing or replacing `/tpm` Experiment mode.
- Adding a new `## Models` role (`researcher` routes via `high` or inherits).
- Running paid live `claude plugin eval` cases.
