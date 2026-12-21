---
difficulty: low
priority: p2
status: done
---

## Context

Follow-up filed from PR #97 (`generic-config-and-ledger-paths`) `security-review` `UNREPRODUCED`
item (`9d305e246c8be81f89bff36f0885f6ce35c2d6d2`).

## Items

- `plugins/dev-team/hooks/_config-home.sh:5-22`, `plugins/dev-team/pi/dev-team.ts:651-661`: Ignore
  relative paths in `XDG_CONFIG_HOME` / `DEV_TEAM_HOME` / `GATE_LEDGER_ROOT` (per the XDG Base
  Directory Specification) so a relative environment variable cannot resolve inside an untrusted
  repository working directory without the repo-tier `! -L` symlink check. Resolved in
  `docs/plan/audit-packaging-and-config-hygiene.md`.
