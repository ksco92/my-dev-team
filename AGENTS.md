# my-dev-team

See the root README for what this repo is.

## Layout

- `AGENTS.md`, repository instructions for all harnesses (`CLAUDE.md` imports it with `@AGENTS.md`).
- `.claude-plugin/`, the marketplace manifest.
- `.agents/plugins/`, the Codex marketplace catalog.
- `.dev-team/rules/`, repository-local review and hygiene rules.
- `package.json`, the native Pi package manifest exposing the Pi extension and skills.
- `plugins/dev-team/.claude-plugin/`, the plugin manifest.
- `plugins/dev-team/.codex-plugin/`, the Codex plugin manifest.
- `plugins/dev-team/skills/`, the TPM, PM, deep-research, audit, lessons, and three review-gate
  skills.
- `plugins/dev-team/agents/`, the implementer, reviewer, cold-reader, and researcher agent
  definitions.
- `plugins/dev-team/context/`, the stack guides, TPM procedure references, harness policy,
  `DEV_PROCESS.md` contract, and built-in default process.
- `plugins/dev-team/hooks/`, the merge-gate, attribution-guard, verdict-guard, session-context,
  Antigravity adapter (`agy-hook.sh`), and Codex adapter (`codex-hook.sh`) Bash hooks and
  `hooks.json`.
- `plugins/dev-team/pi/`, the Pi extension adapter (`dev-team.ts`) and background job manager
  (`job-manager.ts`) delegating hooks and registering `run_agent` and `manage_agents`.
- `plugins/dev-team/bin/`, the gate-ledger, dev-process, lesson-lint, preflight-scan, Antigravity
  installer (`install-agy`), and Codex installer (`install-codex`) scripts.
- `plugins/dev-team/lib/`, internal Python helper library shared by the installers.
- `plugins/dev-team/templates/`, the blank `DEV_PROCESS.md`.
- `plugins/dev-team/tests/`, the Bash tests for the scripts and hooks.
- `plugins/dev-team/evals/`, the `claude plugin eval` suite for the implementer, the `tpm` skill,
  the five review gates, the `lessons` skill, and the `audit` skill.
- `plugins/dev-team/README.md`, the plugin's README.
- `.github/workflows/ci.yml`, the validation CI workflow.
- `docs/examples/`, example `DEV_PROCESS.md` files; the plugin never reads them.
- `DEV_PROCESS.md`, this repository's own development process.

## Local checks

The checks need Node 22.6+ with `npx`, `python3`, `shellcheck`, `jq`, and the `claude` CLI.

```
claude plugin validate .claude-plugin/marketplace.json --strict
claude plugin validate plugins/dev-team --strict
shellcheck plugins/dev-team/hooks/*.sh plugins/dev-team/bin/dev-process plugins/dev-team/bin/gate-ledger plugins/dev-team/bin/lesson-lint plugins/dev-team/tests/*.sh
python3 -m py_compile plugins/dev-team/lib/_installer_common.py plugins/dev-team/bin/preflight-scan plugins/dev-team/bin/install-agy plugins/dev-team/bin/install-codex
git ls-files -z '*.md' | xargs -0 npx --yes prettier@3.6.2 --check
bash plugins/dev-team/tests/dev-process.test.sh
bash plugins/dev-team/tests/lesson-lint.test.sh
bash plugins/dev-team/tests/merge-gate.test.sh
bash plugins/dev-team/tests/gate-ledger.test.sh
bash plugins/dev-team/tests/verdict-guard.test.sh
bash plugins/dev-team/tests/preflight-scan.test.sh
bash plugins/dev-team/tests/agy-adapter.test.sh
bash plugins/dev-team/tests/codex-adapter.test.sh
bash plugins/dev-team/tests/pi-adapter.test.sh
bash plugins/dev-team/tests/codex-manifest.test.sh
bash plugins/dev-team/tests/evals.test.sh
plugins/dev-team/bin/lesson-lint $(git ls-files 'plugins/dev-team/*.md')
python3 plugins/dev-team/bin/preflight-scan --scope=full
claude plugin eval plugins/dev-team --case readme-writer-doc-drift --scaffold --runs 1 --ablation none --trust-plugin --max-cost-usd 2
claude plugin eval plugins/dev-team --case implementer-date-range-filter --scaffold --allow-tools Bash Write Edit --runs 1 --ablation none --trust-plugin --max-cost-usd 2
```

Add `--write` in place of `--check` to reformat.

## Conventions

Every PR bumps `plugins/dev-team/.claude-plugin/plugin.json`,
`plugins/dev-team/.codex-plugin/plugin.json`, root `package.json`, and the `README.md` status
`version` together per semver, with the major-zero rule: a breaking change or a feature bumps minor,
everything else bumps patch. Never bump to `1.0.0` without the owner's explicit say-so.

Markdown prose in skills, agents, and guides states the rule, not the incident: one imperative
sentence, two at most, no dates, no repo or PR names. On Claude Code, models are named by alias only
(`haiku`, `sonnet`, `opus`, `fable`), never a versioned Claude id; other harnesses use their
`DEV_PROCESS.md` `## Models` ids or `inherit`.
