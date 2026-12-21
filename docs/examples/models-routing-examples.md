# Model Routing Examples

Ready-to-copy `## Models` sections for `DEV_PROCESS.md` (either at the repository root or in
`${DEV_TEAM_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/dev-team}/DEV_PROCESS.md`, defaulting to
`~/.config/dev-team/DEV_PROCESS.md` with legacy `~/.claude/DEV_PROCESS.md` fallback). Each
subsection matches the active harness name case-insensitively and follows the contract in
`plugins/dev-team/context/dev-process-contract.md`.

By default, every row stays inside the active harness. Set `Backend` only when you explicitly want
cross-harness delegation.

Note: `fable`, `neon`, and `litellm/kimi-k3` below are example alias or placeholder model IDs.
Replace them with models configured and enabled in your harness (`haiku`, `sonnet`, `opus`, and
`fable` are Claude Code alias examples; `neon` and `litellm/kimi-k3` are placeholder Pi IDs).

## 1. Claude Code (alias-tiered)

Uses Claude Code aliases only (`haiku`, `sonnet`, `opus`, `fable`), never versioned Claude IDs:

```markdown
## Models

### claude-code

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | fable | | |
| trivial | haiku | | |
| low | haiku | | |
| medium | sonnet | | |
| high | opus | | |
| standard-gates | sonnet | | |
| top-gates | opus | | |
| cold-reader | fable | high | |
```

## 2. Pi mixed-model (stays on `pi`)

Pairs a fast model for `trivial` and `low` slices with a stronger model for `medium`, `high`, and
all review gates while keeping every role inside `pi`:

```markdown
## Models

### pi

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | neon | | |
| trivial | litellm/kimi-k3 | | |
| low | litellm/kimi-k3 | | |
| medium | neon | | |
| high | neon | | |
| standard-gates | neon | | |
| top-gates | neon | | |
| cold-reader | neon | high | |
```

## 3. Pi single-model multi-effort (stays on `pi`)

Uses one model across every role and differentiates tiers strictly by reasoning effort:

```markdown
## Models

### pi

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | neon | medium | |
| trivial | neon | low | |
| low | neon | low | |
| medium | neon | medium | |
| high | neon | high | |
| standard-gates | neon | high | |
| top-gates | neon | xhigh | |
| cold-reader | neon | xhigh | |
```

## 4. Optional cross-harness opt-in (Pi implementer, Claude Code gates)

Runs `trivial` locally on Pi and routes authoritative gates (and higher tiers, if desired) to
`claude` explicitly via `Backend`:

```markdown
## Models

### pi

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | neon | | |
| trivial | litellm/kimi-k3 | | |
| low | sonnet | | claude |
| medium | sonnet | | claude |
| high | opus | | claude |
| standard-gates | sonnet | | claude |
| top-gates | opus | | claude |
| cold-reader | neon | high | |
```

## 5. Codex (effort-tiered `inherit` default)

Codex exposes no floating model aliases, so the built-in default uses `inherit` with `Effort` tiers:

```markdown
## Models

### codex

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | inherit | | |
| trivial | inherit | low | |
| low | inherit | low | |
| medium | inherit | medium | |
| high | inherit | high | |
| standard-gates | inherit | medium | |
| top-gates | inherit | high | |
| cold-reader | inherit | high | |
```

## 6. Codex mixed-model override (stays on `codex`)

Replace `<fast-codex-model>` and `<strong-codex-model>` with model slugs enabled in your Codex
account:

```markdown
## Models

### codex

<!-- prettier-ignore -->
| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| orchestrator | inherit | | |
| trivial | <fast-codex-model> | low | |
| low | <fast-codex-model> | low | |
| medium | <strong-codex-model> | medium | |
| high | <strong-codex-model> | high | |
| standard-gates | <strong-codex-model> | medium | |
| top-gates | <strong-codex-model> | high | |
| cold-reader | <strong-codex-model> | high | |
```
