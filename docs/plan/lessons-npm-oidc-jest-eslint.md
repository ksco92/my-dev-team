---
difficulty: low
priority: p2
status: done
---

## Context

Six verified candidates from a TypeScript/npm publishing and Jest/ESLint wrapper run wait in the
lesson outbox. No plugin lesson list is currently over its `lesson-lint` budget. This ticket records
the `lessons` skill's decisions and evidence for those six candidates (3 folds, 3 keeps) so one
change lands them cleanly without growing Phase 4 or Phase 5 unconditional orchestrator context.

## Requirements

Each row is applied exactly; no neighbour bullet or section is reworded in passing.

- [x] Candidate 1 (outbox: registry listing lag on release confirmation): **fold** into
      `plugins/dev-team/context/tpm/releases.md` bullet 7 (currently:
      `"After the release change     merges, record its merge commit. Where the merge publishes, confirm on the registry that the     version exists and, where the registry records a source commit, that it names that commit,     before tagging; where the tag publishes, tag first and confirm after."`).
      Replace with:
      `"After the release change merges, record its merge commit. Where the merge publishes, poll     the registry's metadata with a timeout before treating a missing version as failed and confirm     that the version exists (and, where the registry records a source commit, that it names that     commit) before tagging; where the tag publishes, tag first and confirm after."`
      (still 2 sentences; passes `lesson-lint`).
- [x] Candidate 2 (outbox: npm Trusted Publisher immutability, 2-day expiry, and
      `Allow npm publish`): **fold** into `plugins/dev-team/context/npm-publishing-pattern.md`
      Section 4 (`## 4. npm trusted publishing setup (one-time, per package)`). Update Section 4 to
      state: 1. For a brand-new package, publish the initial version once manually so the package
      exists on npmjs.com before configuring the trusted publisher. 2. Configure the trusted
      publisher on npmjs.com (package **Settings → Trusted publishing**), reading the live vendor
      form rather than recalling field names: match the GitHub owner, repository, workflow filename
      (`publish.yml`), and optional GitHub Actions `Environment name` (not a git branch), and tick
      **`Allow npm publish`** under Allowed actions when the workflow runs `npm publish` directly
      (stage-only connections reject `npm publish` with
      `403 OIDC permission denied for this action`). 3. Existing trusted publisher connections
      cannot edit their fixed repository/workflow fields (delete and recreate to change them), and a
      new connection must complete its first successful publish within two days or it expires — so
      add or recreate a connection right before a release. Until configured, the publish step fails
      without harm while CI and the version check still run.
- [x] Candidate 3 (outbox: Node 24+ OIDC publish workflow hardening): **fold** into
      `plugins/dev-team/context/npm-publishing-pattern.md` Section 3
      (`## 3. Publish workflow (\`publish.yml\`) — the core
      pattern`). Update the Auth bullet and     YAML example so: 1. Workflow-level `permissions:
      {}`with a read-only`verify` job     (`contents:
      read`) and a separate `publish`job holding`id-token: write`(both gated on    `github.ref ==
      'refs/heads/main'`so`workflow_dispatch`cannot publish off another branch).     2. Use Node 24 (which bundles`npm >=
      11.5.1`) and omit floating `npm install -g npm@latest`    inside an`id-token:
      write`job (if a repo must stay on Node 22, pin an exact npm version     instead of`@latest`). 3. The `publish`job uses`npm
      ci --ignore-scripts`and    `npm publish --access public --provenance
      --ignore-scripts`. 4. Preserve the monorepo note     (`defaults.run.working-directory`and`cache-dependency-path`), the `concurrency`
      group, and the registry version-comparison gate.
- [x] Candidate 4 (outbox: `node -e` + `jest-worker` fork storm): **keep**, new bullet under
      `## Learned patterns` in `plugins/dev-team/agents/implementer.md`:
      `"Never invoke Jest or any runner that forks child workers with inherited \`process.execArgv\`
      from \`node -e\`; write a temporary \`.js\` file or pass \`--runInBand\`, because \`-e
      <script>\` propagates into every forked worker and triggers a recursive fork storm."`
- [x] Candidate 5 (outbox: programmatic Jest `roots: ['<rootDir>']` under symlinks): **keep**, new
      bullet under `## Learned patterns` in `plugins/dev-team/agents/implementer.md`:
      `"When generating a Jest config programmatically for a directory that may sit behind a symlink     (such as macOS \`/var/folders\`),
      set \`roots: ['<rootDir>']\` rather than the raw path because Jest normalizes \`rootDir\` with
      \`tryRealpath\` while leaving literal \`roots\` entries unresolved, causing
      \`collectCoverageFrom\` to omit untested files."`
- [x] Candidate 6 (outbox: `@typescript-eslint/parser` `disallowAutomaticSingleRunInference` under
      `CI=true`): **keep**, new bullet under `## Learned patterns` in
      `plugins/dev-team/agents/implementer.md`:
      `"Programmatic wrappers around \`@typescript-eslint/parser\` with \`parserOptions.project\`
      and multi-pass autofix set \`disallowAutomaticSingleRunInference: true\` and test under
      \`CI=true\`, because \`typescript-estree\` infers \`singleRun: true\` when \`CI=true\` without
      \`--fix\` in \`process.argv\` and breaks type resolution on pass 2."`
- [x] Bump `version` from `0.22.3` to `0.22.4` in both `package.json` and
      `plugins/dev-team/.claude-plugin/plugin.json`.
- [x] Commit this ticket file (`docs/plan/lessons-npm-oidc-jest-eslint.md`) with `status: done` and
      every requirement checked.
- [x] The PR body carries the full `lessons` skill section 6 report: the inventory table of lists
      (file, bullets, budget), the candidates table (text, source), the decision table (first words,
      decision, destination, evidence, trigger-word `git grep` hits, and before/after quotes for the
      three folds), the count per decision (3 fold, 3 keep; total 6), and confirmation that zero
      lists exceed their bullet budget and Phase 4 / Phase 5 byte counts are unchanged.

## Acceptance Criteria

- [x] All 3 folds and 3 keeps land verbatim in `plugins/dev-team/context/tpm/releases.md`,
      `plugins/dev-team/context/npm-publishing-pattern.md`, and
      `plugins/dev-team/agents/implementer.md` without altering unrelated bullets or sections.
- [x] Resulting bullet counts: `context/tpm/releases.md` 13/30, `context/npm-publishing-pattern.md`
      7/25, `agents/implementer.md` 12/20; Phase 4 and Phase 5 unconditional byte totals are
      unchanged.
- [x] Every local check listed in `CLAUDE.md` passes: `claude plugin validate` (marketplace +
      plugin, `--strict`), `shellcheck`, `py_compile`, `prettier@3.6.2 --check` on all tracked
      `*.md`, all 9 Bash test scripts under `plugins/dev-team/tests/`, and full-tree
      `plugins/dev-team/bin/lesson-lint`.
- [x] `package.json` and `plugins/dev-team/.claude-plugin/plugin.json` both report `0.22.4`.
- [x] `preflight-scan --scope=diff` reports 0 findings and zero AI-attribution strings exist in
      commits, files, or the PR body.

## Implementation Plan

1. Edit `plugins/dev-team/context/tpm/releases.md`,
   `plugins/dev-team/context/npm-publishing-pattern.md`, and
   `plugins/dev-team/agents/implementer.md` per the Requirements above.
2. Bump `version` to `0.22.4` in `package.json` and `plugins/dev-team/.claude-plugin/plugin.json`.
3. Update this plan file to `status: done` and check off all requirements.
4. Format touched Markdown files with `npx --yes prettier@3.6.2 --write`, then run every check in
   `CLAUDE.md` (including `plugins/dev-team/bin/lesson-lint` and `preflight-scan --scope=diff`).
5. Run trigger-word `git grep -n -i` checks and record exact counts + before/after quotes in the PR
   body, push `chore/lessons-npm-oidc-jest-eslint`, and open the PR against `main`.

## Dependencies

- Blocked by: none · Blocks: none

## Out of Scope

- Redistributing the remaining 40 older entries in the lesson outbox (deferred to a separate full
  redistribution and Phase 4/5 context-budget pruning run).
- Changing hooks, scripts, or eval cases.
