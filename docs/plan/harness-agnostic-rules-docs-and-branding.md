---
difficulty: medium
priority: p1
status: done
---

## Context

Slices #1 (`v0.30.0`, PR #97) and #2 (`v0.31.0`, PR #98) moved runtime global config/ledger lookup
to `~/.config/dev-team/` and `preflight-scan` denylist lookup to `.dev-team/public-surface-deny.txt`
(both with legacy `.claude/` fallback). Complete the harness-agnostic migration by moving this
repository's own `.claude/rules/` to `.dev-team/rules/` (closing the deferred PR #95 §5.13
solo-maintainer branch-protection rule), updating plugin agents, skills, and guides to prefer
`.dev-team/` and `~/.config/dev-team/` (with legacy `.claude/` fallback), documenting the Codex
plugin update workflow in `README.md`, and updating the one-line description across all manifests
and READMEs while keeping `.claude-plugin/` and `CLAUDE.md` as equal-footing Claude Code adapter
shims and keeping `Apache-2.0` unchanged.

## Requirements

### 1. Move `.claude/rules/` -> `.dev-team/rules/` and record solo-maintainer §5.13 rule

- [x] Move all 7 tracked files from `.claude/rules/` to `.dev-team/rules/` (`ci-security.md`,
      `docs.md`, `evals.md`, `merge-gate.md`, `process-files.md`, `public-surface.md`, `skills.md`)
      via `git mv` so `.claude/rules/` no longer exists.
- [x] In `.dev-team/rules/ci-security.md`, add the solo-maintainer `main` branch protection rule
      (deferred PR #95 `oss-reviewer` candidate): this solo-maintainer repository enforces required
      status check `validate` on `main` without `required_pull_request_reviews`, matching
      `DEV_PROCESS.md`; treat this as an intentional §5.13 exemption.
- [x] Add `- \`.dev-team/rules/\`, repository-local review and hygiene rules.`to`AGENTS.md`     `##
      Layout`.

### 2. Update plugin agents, skills, and context guides to `.dev-team/` and `~/.config/dev-team/`

- [x] Agents (`plugins/dev-team/agents/`): - `code-health-reviewer.md`, `oss-readiness-reviewer.md`,
      `pr-reviewer.md`, `security-reviewer.md`: read `<repo>/.dev-team/rules/` (or legacy
      `<repo>/.claude/rules/`) and `./AGENTS.md` / `./CLAUDE.md`; read
      `./.dev-team/agents/<name>.md` (or legacy `./.claude/agents/<name>.md`); direct repo-specific
      rules to `.dev-team/rules/`. - `implementer.md`: override at
      `./.dev-team/agents/implementer.md` (or legacy `./.claude/agents/implementer.md`);
      repo-specific rules to `.dev-team/rules/` (or legacy `.claude/rules/`). - `cold-reader.md`:
      exclude anything under `.dev-team/` as well as `.claude/` when cold reading.
- [x] Skills (`plugins/dev-team/skills/`): - `code-health/SKILL.md`: load `<repo>/AGENTS.md`,
      `<repo>/CLAUDE.md`, and `<repo>/.dev-team/rules/` (or legacy `.claude/rules/`); direct
      repo-specific rulings to `.dev-team/rules/`. - `oss-reviewer/SKILL.md`: load
      `<repo>/AGENTS.md` / `<repo>/CLAUDE.md` and `<repo>/.dev-team/rules/` (or legacy
      `.claude/rules/`); treat documented conventions in `AGENTS.md`, `CLAUDE.md`, or
      `.dev-team/rules/` as legitimate exemptions. - `lessons/SKILL.md`: read the lesson outbox from
      `~/.config/dev-team/lesson-outbox.md` (or `$DEV_TEAM_HOME/lesson-outbox.md`, falling back to
      legacy `~/.claude/lesson-outbox.md` when `DEV_TEAM_HOME` is unset or empty). - `pm/SKILL.md`:
      project override at `./.dev-team/skills/pm/SKILL.md` (or legacy
      `./.claude/skills/pm/SKILL.md`). - `tpm/SKILL.md`: load `./AGENTS.md`, `./CLAUDE.md`,
      `./.dev-team/skills/tpm/SKILL.md` (or legacy `./.claude/CLAUDE.md`,
      `./.claude/skills/tpm/SKILL.md`); keep line count `<= 382`.
- [x] Context guides (`plugins/dev-team/context/`): - `agent-baseline.md`: steps 2-3 read
      `./.dev-team/agents/<your-name>.md` (or legacy `./.claude/agents/<your-name>.md`) and
      `./.dev-team/rules/*.md` (or legacy `./.claude/rules/*.md`); `## Learned patterns` lead-in
      directs repo-specific lessons to `.dev-team/rules/`. Keep bullet count unchanged (24/25). -
      `policy.md`: update `## Where lessons go` to direct repo-specific lessons to
      `.dev-team/rules/<topic>.md` (or legacy `.claude/rules/<topic>.md` / agent project memory).
      Keep `policy.md <= 9,500` chars and verify `session-context.sh policy` inlines without
      truncation. - All 7 stack guides (`cdk-coding-guide.md`, `django-coding-guide.md`,
      `npm-publishing-pattern.md`, `python-bindings-coding-guide.md`, `python-coding-guide.md`,
      `react-coding-guide.md`, `rust-coding-guide.md`): update `## Self-mutation rule` from
      `.claude/rules/` to `.dev-team/rules/`.
- [x] Keep `.claude-plugin/`, `CLAUDE.md` (`@AGENTS.md`), `AI005` transcript patterns
      (`.claude/projects/**/*.jsonl`), and `Apache-2.0` `LICENSE` + `NOTICE` intact.

### 3. Harness-agnostic description, Codex update docs, version bump, and verification

- [x] Update the one-line description across all 7 local locations (`README.md`,
      `plugins/dev-team/README.md`, `package.json`, `.claude-plugin/marketplace.json` top-level and
      plugin entry, `plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`) to:
      `Multi-harness AI development workflow: TPM orchestration, tiered implementers, five review gates, and stack guides; tracker, host, and workspace commands read from DEV_PROCESS.md`
      (The orchestrator will sync the live GitHub repo description to the exact same string before
      gating.)
- [x] In `README.md` (`### Codex`), add one concise sentence explaining the update workflow: after
      `git pull`, re-run `install-codex` to refresh the versioned plugin cache, `agents/*.toml`, and
      `hooks.json`. Keep `README.md <= 250` lines and `0` em-dashes.
- [x] Bump version `0.31.0` -> `0.32.0` (minor: `.dev-team/` repo convention and harness-agnostic
      branding) across all 4 version files (`plugins/dev-team/.claude-plugin/plugin.json`,
      `plugins/dev-team/.codex-plugin/plugin.json`, `package.json`, `README.md` status line).
- [x] Commit this ticket (`docs/plan/harness-agnostic-rules-docs-and-branding.md`) with
      `status: done`.
- [x] Run all local non-eval checks (`claude plugin validate`, `shellcheck`, `py_compile`,
      `prettier@3.6.2 --check`, `lesson-lint`, `preflight-scan --scope=full` and `--scope=diff`,
      `session-context.sh` inlining check, and all 11 Bash test suites).
