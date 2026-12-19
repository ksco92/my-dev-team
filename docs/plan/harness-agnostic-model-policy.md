---
difficulty: medium
priority: p1
status: done
---

# Make Policy, TPM Skill, Agent Docs, Examples, and READMEs Harness-Agnostic via `## Models`

## Context

Even with `## Models` resolved and injected per active harness, `policy.md`, `tpm/SKILL.md`,
`briefing.md`, and agent docs still hardcode Claude-only model names (`sonnet`, `opus`, `fable`) and
cross-harness delegation defaults (`trivial` -> local Pi, Pi gates -> `claude`/`agy`). Updating
these documents to defer model, effort, and backend selection to the resolved `## Models` section
eliminates conflicting instructions and documents mixed-model and effort-tiered workflows.

## Requirements

- [ ] Update `plugins/dev-team/context/policy.md` (staying well under 9,500 UTF-8 characters):
  - Replace hardcoded Claude/Pi routing in `Tiered delegation` and `Model policy` with
    harness-agnostic tier rules resolved from `## Models` (injected at SessionStart for the active
    harness):
    - Stay strictly inside the active harness by default; call another harness ONLY when a row's
      `Backend` in `## Models` explicitly names one.
    - Difficulty tiers (`trivial`, `low`, `medium`, `high`) set spec depth and look up
      `(model, effort, backend)` in `## Models`; review gates look up `standard-gates` and
      `top-gates` (`pr-reviewer` on `high` or top-tier-implemented PRs, and `security-review` at
      every tier).
    - Reviewer tier >= implementer tier always; auto-escalate up the tier ladder
      (`trivial -> low -> medium -> high`) using each tier's resolved `(model, effort, backend)`
      (covering both model-tiered and single-model effort-tiered setups).
    - Keep the two-step `trivial` local pre-flight handoff scoped specifically to local/non-SOTA
      `trivial` runners (when `trivial` runs on a local model different from the gate tier).
    - Keep the alias-only rule for harnesses that use model aliases (explicitly including `haiku`
      alongside `sonnet`, `opus`, `fable` on Claude Code, while noting provider/model IDs like
      `litellm/kimi-k3` are valid in harnesses such as Pi).
    - Record `<model>` in `gate-ledger` as `<model>@<effort>` when effort is set (plain `<model>`
      otherwise) so reviewer-tier auditing works even when all tiers share one model.
- [ ] Update `plugins/dev-team/skills/tpm/SKILL.md`:
  - Frontmatter `description`: replace hardcoded
    `(trivial -> local Pi with Sonnet fallback, low/medium -> Sonnet, high -> Opus)` with tier
    routing resolved from `DEV_PROCESS.md`'s `## Models` for the active harness.
  - Phase 2 (Decomposition): remove parenthetical `(Sonnet)` / `(Opus)` from tier definitions and
    replace `"clean Sonnet PR"` with tier-agnostic wording (`low`/`medium` tier PR).
  - Phase 4 (Delegation):
    - Replace the hardcoded Claude-only implementer table with a tier table pointing to `## Models`
      (`trivial`, `low`, `medium`, `high` -> active harness's `Model`, `Effort`, `Backend`).
    - State the stay-in-harness rule explicitly and how to handle unsupported effort parameters
      (pass `model`, ignore `effort` cleanly, never cross harnesses just to set effort).
    - Update `Under Pi` and `Under Antigravity` paragraphs so both read `(model, effort, backend)`
      from `## Models` (noting `run_agent`'s `effort` and `selfCheck` parameters under Pi, and
      config-driven authoritative Pi gates vs `selfCheck: true` pre-flight).
  - Phase 5.1 (The five gates) and 5.2 (Fix until clean):
    - Map gates to `standard-gates` vs `top-gates` from `## Models` instead of hardcoded
      Sonnet/Opus.
    - Document `<model>@<effort>` in `gate-ledger record`.
    - Rewrite escalation in 5.2 in terms of tiers (`trivial` local pre-flight -> `low`, any
      non-`high` tier after two failed fix attempts -> next higher tier up to `high`, hand to user
      after three failed attempts at `high`).
- [ ] Update `plugins/dev-team/context/tpm/briefing.md`:
  - Line 44: replace `"Sonnet/Opus implementers"` with tier-agnostic wording (e.g.,
    `"standard implementers; trivial local-model runs follow the local pre-flight in policy.md"`).
- [ ] Update prose (not valid CC frontmatter) in `plugins/dev-team/agents/*.md`:
  - `implementer.md`, `pr-reviewer.md`, `code-health-reviewer.md`, `oss-readiness-reviewer.md`,
    `readme-reviewer.md`, `security-reviewer.md`: remove claims that the agent only ever runs on
    Sonnet or Opus across all harnesses; state that frontmatter carries the Claude Code default and
    the orchestrator routes per `DEV_PROCESS.md`'s `## Models` for the active harness (keeping
    `security-reviewer` pinned to `top-gates` and never downgraded).
- [ ] Update `plugins/dev-team/bin/gate-ledger` usage comment (line ~30) to document `<model>` or
      `<model>@<effort>` format.
- [ ] Add `## Models` examples in `docs/examples/`:
  - Add `docs/examples/DEV_PROCESS.models.md` (or update existing examples if keeping them under
    9,500 chars; check `dev-process.test.sh` glob `docs/examples/DEV_PROCESS.*.md`! Any
    `DEV_PROCESS.*.md` file in `docs/examples/` is validated by `dev-process.test.sh` for all 8
    sections and <9,500 chars, so either keep a dedicated non-matching filename like
    `docs/examples/models-routing-examples.md` OR make it a complete valid `DEV_PROCESS.*.md` file).
    Include concrete ready-to-copy snippets for:
    1. Claude Code (`fable` / `opus` / `sonnet` / `haiku`)
    2. Pi mixed-model (`neon` orchestrator/high/medium/gates + `litellm/kimi-k3` trivial/low)
    3. Pi single-model multi-effort (`neon` across all tiers with `low`/`medium`/`high`/`xhigh`)
    4. Optional cross-harness opt-in (Pi local implementer with `Backend: claude` for gates)
- [ ] Update root `README.md` (and verify `plugins/dev-team/README.md` points there per
      `.claude/rules/docs.md`, keeping the one-line description byte-identical across all 6 synced
      files) to document `## Models`, `dev-process models` / `dev-process model`, and the
      stay-in-harness rule.
- [ ] Bump version to `0.24.0` initially (and on final rebase after `pi-adapter-models-and-effort`
      merges, set to `(main's current minor + 1).0`, i.e., `0.25.0`) in
      `plugins/dev-team/.claude-plugin/plugin.json` and root `package.json`, and update `README.md`
      status line to match.

## Acceptance Criteria

- [ ] `plugins/dev-team/context/policy.md` stays well under 9,500 UTF-8 characters and inlines
      cleanly via `session-context.sh policy` under a 120-character plugin root.
- [ ] `claude plugin validate` (both manifests), `shellcheck`, `python3 -m py_compile`,
      `prettier@3.6.2 --check`, full-tree `lesson-lint`, `preflight-scan --scope=diff`, and all 9
      test scripts pass.
- [ ] Root `DEV_PROCESS.md` stays untouched (continues inheriting `## Models` from
      `~/.claude/DEV_PROCESS.md` or plugin default) and under 9,500 UTF-8 characters.
- [ ] Operational facts live once in root `README.md` (plugin README points there per
      `.claude/rules/docs.md`), and the one-line description matches byte-for-byte across all 6
      synced files.
- [ ] Zero em-dashes in added/modified lines, no versioned model IDs, and no incident/date wording
      in prose.

## Implementation Plan

1. Refactor `plugins/dev-team/context/policy.md` and verify `wc -m` stays comfortably under 9,500.
2. Refactor `plugins/dev-team/skills/tpm/SKILL.md` and `plugins/dev-team/context/tpm/briefing.md`.
3. Sync agent prose in `plugins/dev-team/agents/*.md` and the usage comment in
   `plugins/dev-team/bin/gate-ledger`.
4. Add `docs/examples/models-routing-examples.md` (with the 4 ready-to-copy `## Models` examples)
   and document `## Models` in root `README.md`.
5. Run every local check in `CLAUDE.md`, bump version in `plugin.json` + `package.json` +
   `README.md` status line, and commit this plan with `status: done`.

## Dependencies

- Blocked by: dev-process-models-section · Blocks: none

## Out of Scope

- Changes to `bin/dev-process`, `hooks/session-context.sh`, `hooks.json`, `agy-hook.sh`,
  `install-agy` (tracked in `dev-process-models-section`).
- Changes to `plugins/dev-team/pi/dev-team.ts` (tracked in `pi-adapter-models-and-effort`).
