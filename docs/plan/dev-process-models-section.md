---
difficulty: medium
priority: p0
status: done
---

# Add Optional `## Models` Section, Resolver Subcommands, and SessionStart Models Block

## Context

`dev-team` currently hardcodes Claude-centric model names and cross-harness calls in policy and
skill files, causing agents in one harness (Claude Code, Antigravity, Pi) to invoke other harnesses
and preventing machine-local or per-repo model and effort customization. Adding an optional
`## Models` section to `DEV_PROCESS.md`, resolver subcommands to `bin/dev-process`, and a dedicated
`session-context.sh models --harness <name>` SessionStart block lets each harness stay inside its
own model/effort table with clean repo -> machine -> plugin-default inheritance.

## Requirements

- [ ] Extend `plugins/dev-team/context/dev-process-contract.md` with an optional `## Models` section
      contract:
  - Update the intro/scope paragraph so `## Models` is documented as the section that sets
    per-harness model, effort, and optional cross-harness backend routing (while decomposition, tier
    semantics, and gate criteria remain in `policy.md`).
  - Document section-level inheritance: if `<repo>/DEV_PROCESS.md` omits `## Models`, resolve
    `## Models` from `~/.claude/DEV_PROCESS.md`, then
    `${CLAUDE_PLUGIN_ROOT}/context/dev-process.default.md` (a symlinked `<repo>/DEV_PROCESS.md` is
    still ignored).
  - Document the format: `### <harness>` subsections (e.g., `claude-code`, `antigravity`, `pi`,
    `codex`, or custom harness names), each containing a 4-column Markdown table
    `| Role | Model | Effort | Backend |` covering the 8 canonical roles: `orchestrator`, `trivial`,
    `low`, `medium`, `high`, `standard-gates`, `top-gates`, `cold-reader`.
  - State the column rules: `Model` is a harness alias, provider/model id, or `inherit`; `Effort` is
    optional (`off|minimal|low|medium|high|xhigh|max` or blank); `Backend` is optional and defaults
    to the active harness when blank (cross-harness delegation happens ONLY when `Backend`
    explicitly names another harness).
  - Document the new `bin/dev-process` subcommands (`models`, `model`) and that `session-context.sh`
    injects `models --harness <name>` as its own SessionStart block (stripped from the `process`
    block so other harnesses' rows never leak into the prompt and `process` retains its full
    character budget).
- [ ] Extend `plugins/dev-team/bin/dev-process`:
  - `dev-process models [--harness <name>] [--repo <dir>]`: walks the tier list
    (`<repo>/DEV_PROCESS.md` non-symlink -> `~/.claude/DEV_PROCESS.md` -> default), selects the
    first file containing an unfenced `## Models` section, and prints either the entire `## Models`
    section or (with `--harness <name>`, matched case-insensitively on `### <name>`) only that
    harness's subsection. Exits 1 with a clear stderr message if no file has `## Models` or if the
    requested harness subsection is absent from the winning `## Models` section.
  - `dev-process models-path [--repo <dir>]`: prints the path of the file that `dev-process models`
    resolves to (exits 1 if none contains `## Models`).
  - `dev-process model <harness> <role> [--repo <dir>]`: resolves the winning `## Models` section,
    finds `### <harness>` (case-insensitive) and the table row whose first column matches `<role>`
    (case-insensitive), and prints three lines: `model=<val>`, `effort=<val>`, `backend=<val>`
    (trimming whitespace; `backend` defaults to the normalized `<harness>` when the cell is blank;
    `effort` is empty when blank). Exits 1 with a clear stderr message if the harness, role, or
    non-empty model is missing.
  - Preserve existing `path`, `show`, `get` behavior and usage-exit-1 handling for invalid flags or
    extra arguments.
- [ ] Extend `plugins/dev-team/hooks/session-context.sh`:
  - Support `session-context.sh models [--harness <name>]`: resolves the `## Models` file via
    `dev-process models-path` and content via `dev-process models${harness:+ --harness "$harness"}`.
    When `--harness <name>` is passed, prints header
    `# Model routing (active harness: <name>, resolved from <path>)` followed by a one-line
    stay-in-harness rule ("Stay strictly inside `<name>`; only invoke another harness when a row's
    `Backend` explicitly names it.") and the active harness's table. Without `--harness`, prints
    `# Model routing (resolved from <path>)` and the full `## Models` section. Subject to the same
    10,000-character limit and fail-open exit 0 behavior on resolution failure.
  - In `session-context.sh process`, strip any unfenced `## Models` section from the printed process
    text before checking the 10,000-character limit (so `## Models` is never duplicated or leaked
    across harnesses via `process`, while files without `## Models` remain byte-identical).
- [ ] Wire the 3rd SessionStart block in Claude Code and Antigravity:
  - `plugins/dev-team/hooks/hooks.json`: add
    `"${CLAUDE_PLUGIN_ROOT}/hooks/session-context.sh" models --harness claude-code` to
    `SessionStart`.
  - `plugins/dev-team/hooks/agy-hook.sh`: forward optional extra args on `session-context` (e.g.,
    `agy-hook.sh session-context models --harness antigravity`).
  - `plugins/dev-team/bin/install-agy`: add
    `./hooks/agy-hook.sh session-context models --harness antigravity` to
    `HOOKS_MANIFEST["dev-team-guards"]["SessionStart"]`.
- [ ] Populate built-in default `## Models` in `plugins/dev-team/context/dev-process.default.md`
      covering `claude-code`, `antigravity`, and `pi` with the owner-approved defaults:
  - `claude-code`: `orchestrator=fable`, `trivial=haiku`, `low=haiku`, `medium=sonnet`, `high=opus`,
    `standard-gates=sonnet`, `top-gates=opus`, `cold-reader=fable` (`effort=high`).
  - `antigravity`: `orchestrator=inherit`, `trivial=flash_lite`, `low=flash`, `medium=pro`,
    `high=inherit`, `standard-gates=pro`, `top-gates=inherit`, `cold-reader=inherit`.
  - `pi`: `orchestrator=inherit`, `trivial=inherit` (`low`), `low=inherit` (`low`), `medium=inherit`
    (`medium`), `high=inherit` (`high`), `standard-gates=inherit` (`medium`), `top-gates=inherit`
    (`high`), `cold-reader=inherit` (`high`), all with blank `Backend` (staying inside `pi`).
  - Keep `plugins/dev-team/context/dev-process.default.md` under 9,500 UTF-8 characters (trimming
    only redundant wording if needed without removing any contract operation or rule).
- [ ] Add an optional `## Models` stub to `plugins/dev-team/templates/DEV_PROCESS.md` (keeping it
      under 9,500 UTF-8 characters).
- [ ] Update `plugins/dev-team/tests/dev-process.test.sh` and
      `plugins/dev-team/tests/agy-adapter.test.sh` to thoroughly test:
  - `dev-process models`, `models-path`, and `model` across repo -> `~/.claude` -> default
    inheritance, symlink refusal at repo tier, fenced `## Models` / `### <harness>` ignored, missing
    harness/role/empty model errors, explicit vs blank `Backend` default, explicit vs blank
    `Effort`, and invalid-argument usage exits.
  - `session-context.sh models --harness <name>` (active-harness header, filtering out other
    harnesses, graceful exit 0 when harness missing, oversized pointer fallback) and
    `session-context.sh process` stripping `## Models` while preserving files without `## Models`.
  - `agy-hook.sh session-context models --harness antigravity` and `install-agy` generating the 3rd
    `SessionStart` entry in `hooks.json`.
  - Contract conformance check verifying `dev-process.default.md` has all 8 canonical roles for
    `claude-code`, `antigravity`, and `pi` and stays under 9,500 UTF-8 characters.
- [ ] Bump version from `0.22.4` to `0.23.0` in `plugins/dev-team/.claude-plugin/plugin.json` and
      root `package.json`, and update `README.md` status line to `v0.23.0`.

## Acceptance Criteria

- [ ] All requirements verifiable from code and tests.
- [ ] `claude plugin validate .claude-plugin/marketplace.json --strict`,
      `claude plugin validate plugins/dev-team --strict`, `shellcheck`, `python3 -m py_compile`,
      `prettier@3.6.2 --check`, full-tree `lesson-lint`, and all 9 test scripts pass.
- [ ] `dev-process.default.md` and `templates/DEV_PROCESS.md` stay under 9,500 UTF-8 characters and
      `session-context.sh process` and `session-context.sh models --harness <name>` both inline
      cleanly under a 120-character plugin root.
- [ ] `DEV_PROCESS.md` (repo root) continues to omit `## Models` and resolves `## Models` from
      `~/.claude/DEV_PROCESS.md` or plugin default.
- [ ] Zero em-dashes introduced in added/modified lines, and comment/doc lines stay well under code
      lines in touched source files.

## Implementation Plan

1. Update `plugins/dev-team/bin/dev-process` with `models`, `models-path`, and `model` subcommands
   using POSIX/GNU-compatible `awk` (matching existing style in `bin/dev-process`, ignoring lines
   inside fenced code blocks).
2. Update `plugins/dev-team/hooks/session-context.sh` to support `models [--harness <name>]` and to
   strip `## Models` from `process` output.
3. Wire `models --harness claude-code` in `plugins/dev-team/hooks/hooks.json`, update
   `plugins/dev-team/hooks/agy-hook.sh` to pass through extra `session-context` args, and wire
   `models --harness antigravity` in `plugins/dev-team/bin/install-agy`.
4. Update `plugins/dev-team/context/dev-process-contract.md`,
   `plugins/dev-team/context/dev-process.default.md` (verifying `wc -m < 9500`), and
   `plugins/dev-team/templates/DEV_PROCESS.md`.
5. Expand `plugins/dev-team/tests/dev-process.test.sh` and
   `plugins/dev-team/tests/agy-adapter.test.sh` covering all new subcommands, inheritance tiers,
   stripping, filtering, and error cases.
6. Bump version to `0.23.0` in `plugins/dev-team/.claude-plugin/plugin.json` and `package.json`,
   update `README.md` status line to `v0.23.0`, commit this plan with `status: done`, and run all
   local checks from `CLAUDE.md`.

## Dependencies

- Blocked by: none · Blocks: pi-adapter-models-and-effort, harness-agnostic-model-policy

## Out of Scope

- Pi extension adapter (`plugins/dev-team/pi/dev-team.ts`) changes (tracked in
  `pi-adapter-models-and-effort`).
- Refactoring `policy.md`, `tpm/SKILL.md`, agent prose, examples, and README documentation for
  `## Models` (tracked in `harness-agnostic-model-policy`).
- Adding a Codex adapter or modifying `gate-ledger` JSON schema.
