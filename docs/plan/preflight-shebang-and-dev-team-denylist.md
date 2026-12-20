---
difficulty: medium
priority: p1
status: done
---

## Context

Two gaps exist in `plugins/dev-team/bin/preflight-scan`:

1. `AI010` hardcodes `.claude/public-surface-deny.txt` for the repo-local denylist. As repos migrate
   off `.claude/`, `preflight-scan` should prefer `.dev-team/public-surface-deny.txt` while falling
   back to legacy `.claude/public-surface-deny.txt`.
2. `SOURCE_EXTS` checks gate purely on `Path(rel).suffix.lower()`, silently skipping extensionless
   executable scripts under `bin/` (such as `bin/install-codex`, `bin/preflight-scan`,
   `bin/gate-ledger`, `bin/dev-process`, `bin/lesson-lint`). Detecting Python and shell scripts by
   their `#!` first-line shebang closes that blind spot (deferred PR #94 `oss-reviewer` candidate).

## Requirements

### 1. Generic repo denylist with legacy fallback (`plugins/dev-team/bin/preflight-scan`)

- [x] Prefer `.dev-team/public-surface-deny.txt` when loading the `AI010` denylist, falling back to
      legacy `.claude/public-surface-deny.txt` when `.dev-team/public-surface-deny.txt` is absent.
- [x] Skip both denylist paths (`.dev-team/public-surface-deny.txt` and
      `.claude/public-surface-deny.txt`) when scanning tracked files against the denylist so a
      denylist file never flags itself.

### 2. Extensionless `#!` shebang source detection (`plugins/dev-team/bin/preflight-scan`)

- [x] When a tracked file has no suffix (`Path(rel).suffix == ""`), inspect its first line for a
      `#!` shebang targeting Python (`python`, `python3`, `python3.X`, directly or via `env` with
      optional flags such as `-S`) or shell (`sh`, `bash`, `zsh`, directly or via `env`), resolving
      its effective source extension to `.py` or `.sh` respectively.
- [x] Pass the resolved effective extension into `_check_source_file` (instead of re-reading only
      `Path(rel).suffix.lower()`) so Python- and shell-specific rules (`CH001`-`CH007` with `CH001`,
      `CH004`, and `CH006` Python-only, `AI002`, `AI007`, etc.; `CH008` remains `.py`-only) actually
      run on extensionless scripts.
- [x] Do NOT misclassify non-script extensionless files (`LICENSE`, `NOTICE`, `Makefile`,
      `Dockerfile`, plain text) or files with unrecognized suffixes.
- [x] Confirm `plugins/dev-team/bin/preflight-scan --scope=full` exits `0` on this repository after
      enabling shebang scanning (fix any real hygiene violation in `plugins/dev-team/bin/` if one
      surfaces, or confirm zero hits).

### 3. Tests, version bump, and ticket closure

- [x] Add focused tests in `plugins/dev-team/tests/preflight-scan.test.sh` covering:
  - `.dev-team/public-surface-deny.txt` loading and self-exclusion.
  - Legacy `.claude/public-surface-deny.txt` fallback when `.dev-team/` denylist is absent.
  - Precedence when both `.dev-team/public-surface-deny.txt` and `.claude/public-surface-deny.txt`
    exist (`.dev-team/` wins).
  - Extensionless `#!/usr/bin/env python3` and `#!/usr/bin/env bash` scripts triggering source
    checks (e.g., personal path `AI007` or Python-specific check such as duplicate `def` `CH006`).
  - Non-script extensionless files (`LICENSE`, `Makefile`, plain text) not misclassified as source
    files.
- [x] Bump version `0.30.0` -> `0.31.0` (minor: new `.dev-team/` denylist path and `#!` shebang
      scanning; re-bumped after Slice #1 merged as `0.30.0`) across all 4 version files
      (`plugins/dev-team/.claude-plugin/plugin.json`, `plugins/dev-team/.codex-plugin/plugin.json`,
      `package.json`, `README.md` status line).
- [x] Commit this ticket (`docs/plan/preflight-shebang-and-dev-team-denylist.md`) with
      `status: done`.
- [x] Run all local non-eval checks (`claude plugin validate`, `shellcheck`, `py_compile`,
      `prettier@3.6.2 --check`, `lesson-lint`, `preflight-scan`, and all 11 Bash test suites).
