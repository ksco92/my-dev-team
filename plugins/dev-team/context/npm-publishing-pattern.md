# npm Publishing Pattern (CI/CD)

A CI/CD setup for TypeScript packages published to npm through trusted publishing, binding for any
repo that publishes an npm package unless the repo's own CLAUDE.md overrides. This document is
self-contained: replicate it on any new npm package.

## Repo layouts

- **Single package** at the repo root: badges in `README.md`, CI in `.github/workflows/ci.yml`,
  publish in `.github/workflows/publish.yml`.
- **Monorepo** with the npm package in a subdirectory (e.g. `packages/core`): the same three files,
  with each workflow run in the package directory, plus `.github/workflows/release.yml` when the
  repo also ships tagged full releases (section 6).

## 1. README badges

Place under the H1 title. Substitute `<owner>/<repo>` and `<pkg>` (the npm package name). The
coverage badge uses `codecov.io`; the rest use `shields.io`.

```markdown
[![CI](https://img.shields.io/github/actions/workflow/status/<owner>/<repo>/ci.yml?branch=main&label=CI)](https://github.com/<owner>/<repo>/actions/workflows/ci.yml)
[![coverage](https://codecov.io/gh/<owner>/<repo>/branch/main/graph/badge.svg)](https://codecov.io/gh/<owner>/<repo>)
[![npm](https://img.shields.io/npm/v/<pkg>.svg)](https://www.npmjs.com/package/<pkg>)
[![types](https://img.shields.io/npm/types/<pkg>.svg)](https://www.npmjs.com/package/<pkg>)
[![downloads](https://img.shields.io/npm/dw/<pkg>.svg)](https://www.npmjs.com/package/<pkg>)
[![last commit](https://img.shields.io/github/last-commit/<owner>/<repo>.svg)](https://github.com/<owner>/<repo>/commits/main)
[![license](https://img.shields.io/npm/l/<pkg>.svg)](LICENSE)
```

The npm and coverage badges read "not found / unknown" until the first publish and first Codecov
upload. That is expected for a new repo, not a defect.

## 2. CI workflow (`ci.yml`)

Triggers on push and pull_request to `main`. One job: checkout, `setup-node@v4` (Node 22,
`cache: npm`), `npm ci`, `npm run lint`, `npm test`, upload `lcov` coverage to Codecov,
`npm run build`, then `npm pack --dry-run`. Codecov upload uses `fail_ci_if_error: false` and
`token: ${{ secrets.CODECOV_TOKEN }}` (the token is required because `main` is a protected branch —
tokenless upload is disabled there).

For a monorepo, set `defaults.run.working-directory` to the package directory and
`cache-dependency-path` to that package's `package-lock.json`. Extra jobs (a self-validation job, a
separate `python` job for a sibling PyPI package) are project-specific additions on top of this
base.

## 3. Publish workflow (`publish.yml`) — the core pattern

Continuous delivery to npm: every push to `main` (every PR merge) publishes **only if** the version
in `package.json` is newer than what is on the registry, so a forgotten bump is a harmless no-op.

- Triggers: `push: branches: [main]` plus `workflow_dispatch`, with both jobs gated on
  `github.ref == 'refs/heads/main'` so `workflow_dispatch` cannot publish from another branch.
- Auth: **npm trusted publishing via GitHub OIDC — no `NPM_TOKEN` secret.** Set workflow-level
  `permissions: {}`, isolate lint, tests, build, and the registry version check in a read-only
  `verify` job (`contents: read`), and grant `id-token: write` only to a separate `publish` job that
  runs `npm ci --ignore-scripts` and `npm publish --access public --provenance --ignore-scripts`.
  Use Node 24 (which bundles `npm >= 11.5.1`) and omit floating `npm install -g npm@latest` inside
  the `id-token: write` job; if a repo must stay on Node 22, pin an exact npm version instead of
  `@latest`.
- A `concurrency` group prevents overlapping publishes.

The verify and publish jobs:

```yaml
permissions: {}

concurrency:
  group: publish
  cancel-in-progress: false

jobs:
  verify:
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    permissions:
      contents: read
    outputs:
      skip: ${{ steps.check.outputs.skip }}
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 24
          cache: npm
      - run: npm ci
      - run: npm run lint
      - run: npm test
      - run: npm run build
      - name: Compare package.json version against the registry
        id: check
        run: |
          local_version=$(node -p "require('./package.json').version")
          registry_version=$(npm view <pkg> version 2>/dev/null || echo "0.0.0")
          if [ "$local_version" = "$registry_version" ]; then
            echo "skip=true"  >> "$GITHUB_OUTPUT"
          else
            echo "skip=false" >> "$GITHUB_OUTPUT"
          fi

  publish:
    needs: verify
    if: needs.verify.outputs.skip == 'false' && github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 24
          cache: npm
          registry-url: https://registry.npmjs.org
      - run: npm ci --ignore-scripts
      - run: npm run build
      - name: Publish
        run: npm publish --access public --provenance --ignore-scripts
```

For a monorepo, add `defaults.run.working-directory: <package-dir>` (e.g. `packages/core`) and
`cache-dependency-path: <package-dir>/package-lock.json`; then `require('./package.json')` resolves
to the package's manifest.

## 4. npm trusted publishing setup (one-time, per package)

For a brand-new package, publish the initial version once manually so the package exists on
npmjs.com before configuring a trusted publisher.

Configure the trusted publisher on npmjs.com (package **Settings → Trusted publishing**), reading
the live vendor form rather than recalling field names: match the GitHub owner, repository, workflow
filename (`publish.yml`), and optional GitHub Actions `Environment name` (not a git branch), and
tick **`Allow npm publish`** under Allowed actions when the workflow runs `npm publish` directly
(stage-only connections reject `npm publish` with `403 OIDC permission denied for this action`).

Existing trusted publisher connections cannot edit their fixed repository or workflow fields —
delete and recreate the connection to change them. A new connection must complete its first
successful publish within two days or it expires, so add or recreate a connection right before a
release. Until configured, the publish step fails without harm while CI and the version check still
run.

## 5. Version-bump rules

- **Where the repository bumps per change, every PR to `main` bumps the `version` field.** The bump
  size (`x` / `y` / `z`, and the special `0.y.z` experimental rule) is defined canonically in the
  root `CLAUDE.md` "Versioning (semver `x.y.z`)" section — follow that. In short: breaking /
  architectural → major (but on `0.y.z` it stays minor, and never go to `1.0.0` without the user's
  explicit say-so); features / significant fixes → minor; everything else → patch.
- `publish.yml` is a no-op unless the version is newer than the registry, so a forgotten bump does
  not error but does not ship. Where the repository bumps per change, reviewers reject PRs that
  forget to bump; a repository that batches follows `${CLAUDE_PLUGIN_ROOT}/context/tpm/releases.md`.
- When a repo ships sibling packages (e.g. an npm package and a PyPI package), keep their versions
  in lockstep and bump them together. Regenerate the lockfile (`npm install --package-lock-only`) so
  `package-lock.json` name/version match `package.json` — a stale lockfile is a common miss.

## 6. Optional: tagged full releases (`release.yml`)

When a repo also ships standalone binaries and/or PyPI wheels, keep npm continuous (`publish.yml` on
`main`) and put the heavier artifacts on a `v*` tag in `release.yml`: cross-compile per-platform
binaries (`bun build src/cli.ts --compile --target=...`), attach them to the GitHub release, and
publish the PyPI wheels. Do **not** also publish npm from the tag workflow — it would double-publish
the version that `publish.yml` already shipped from `main`.

## 7. Replicate on a new repo

1. Add the badge block to `README.md` (substitute owner / repo / package).
2. Add `.github/workflows/ci.yml` as section 2 describes (for a monorepo, set the package
   `working-directory`).
3. Add `.github/workflows/publish.yml` as section 3 describes; substitute the package name in the
   version check and, for a monorepo, set the package `working-directory`.
4. Configure npm trusted publishing for the package (section 4).
5. Where the repository bumps per change, adopt the version-bump-per-PR rule (section 5).
6. Set the `CODECOV_TOKEN` repo secret if `main` is protected.

## Self-mutation rule

Maintained by the orchestrating session only, never by a delegated subagent or headless worker, even
one instructed to read this file; a subagent that notices something worth adding reports it under
`Proposed learned pattern:` in its own output. Lessons here are stack-specific and true in any repo
of this stack; repo-specific facts go to that repo's `.claude/rules/`. Append an imperative bullet
under `## Learned patterns` (one sentence, two at most; no date, no repo name, no "added after"
tail), refine near-duplicates in place, keep the section under ~25 entries, and open a PR against
the plugin repository (`ksco92/my-dev-team`).

## Learned patterns

- For a jsii construct that also publishes to PyPI, keep `package.json` `repository.url` a plain
  `https://` URL with no `git+` prefix; jsii-pacmak copies it into the wheel's `Project-URL` and
  PyPI rejects `git+` with a 400 while npm accepts it. Fix at the same version: npm skips, PyPI
  publishes, the per-registry version gate keeps them aligned.
- At intake of a dependency upgrade, run `npm view <pkg>@<target> deprecated stability` for every
  package whose range moves; a `deprecated` message or a `stability` of `deprecated` turns the bump
  into a migration and changes the slice's scope before the first gate finds it.
- `npm install` leaves a `file:` dependency's `node_modules/<pkg>` lockfile entry at its old
  version, peer ranges and `bin`; after bumping the linked package, run
  `npm install <pkg>@file:<path>` and prove the consumer path, a new bin included, with a scratch
  install.
- A `file:../<lib>` entry takes the sibling checkout's version, so a lockfile at an unmerged branch
  version is made with `npm install --package-lock-only` in a scratch copy whose `../<lib>` symlinks
  the worktree, then copied back.
- After a publish succeeds, poll the registry for the new version with a timeout before dispatching
  dependents; the registry can lag the publish notice by about twenty minutes.
- An optional runtime package stays unloaded on the paths that do not need it: the module every
  entry point imports names it in type-only imports and loads it with a dynamic `import()` inside
  the function that uses it, proven by a test that makes each optional package throw on load and
  runs the unaffected path.
- A non-jsii runtime package that a construct library already treats as optional goes in
  `optionalDependencies`, pinned exactly, since consumers resolve a range at install; the CDK guide
  states which dependency kinds survive the jsii build and a consumer install.
