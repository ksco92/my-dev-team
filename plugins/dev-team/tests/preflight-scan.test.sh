#!/usr/bin/env bash
# Tests for bin/preflight-scan. Run: bash plugins/dev-team/tests/preflight-scan.test.sh
set -uo pipefail

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCAN="$PLUGIN/bin/preflight-scan"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
check() {
  if [[ "$2" == "$3" ]]; then
    pass=$((pass + 1))
  else
    fail=$((fail + 1))
    printf 'FAIL: %s\n  expected: %s\n  actual:   %s\n' "$1" "$3" "$2"
  fi
}

git_clean() {
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null \
    git -C "$1" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false "${@:2}"
}

repo="$TMP/repo"
mkdir -p "$repo/src" "$repo/tests" "$repo/.github/workflows"
git_clean "$repo" init -q -b main
cat >"$repo/LICENSE" <<'LIC'
MIT License

Copyright (c) 2026 Example
LIC
cat >"$repo/.github/workflows/ci.yml" <<'WF'
on:
  push:
    branches: [main]
WF
cat >"$repo/README.md" <<'MD'
# Demo

![CI](https://github.com/org/demo/actions/workflows/ci.yml/badge.svg)

See [src/ok.py](src/ok.py).
MD
cat >"$repo/src/ok.py" <<'PY'
"""Clean module."""


def add(a: int, b: int) -> int:
    """Add two integers."""
    return a + b
PY
git_clean "$repo" add -A
git_clean "$repo" commit -q -m "init"

out="$("$SCAN" --scope=full --repo "$repo" 2>&1)"
check "clean repo exits 0 in full mode" "$?" "0"
check "clean repo prints nothing" "$out" ""

# Introduce deterministic violations on a feature branch.
git_clean "$repo" checkout -q -b feature/test
cat >"$repo/src/bad.py" <<'PY'
"""Bad module."""

# TODO: finish this later
# Certainly! I've added the helper per the brief in this PR.
# Panics: never
# This is deliberately here.
# ponytail: global lock without trigger
# See [`crate::foo`]
PATH = "/Users/alice/secret"
PY
cat >"$repo/tests/test_dup.py" <<'PY'
"""Dup tests."""


def test_one() -> None:
    assert True


def test_one() -> None:
    assert True
PY
cat >"$repo/README.md" <<'MD'
# Demo

Coming soon!

## Usage

See [missing.md](missing.md).

## Usage

Repeated heading.
MD
cat >"$repo/pyproject.toml" <<'TOML'
[project]
authors = [{ name = "Your Name" }]
TOML
git_clean "$repo" add -A
git_clean "$repo" commit -q -m "bad"

diff_out="$("$SCAN" --scope=diff --base main --repo "$repo" 2>&1)"
rc=$?
check "diff mode exits 1 on violations" "$rc" "1"
for rule in AI001 AI002 AI003 AI007 AI008 CH002 CH003 CH004 CH005 CH006 DOC001 DOC002 DOC004; do
  check "detects $rule" "$(grep -c "\[$rule\]" <<<"$diff_out" | grep -c '^[1-9]')" "1"
done

json_out="$("$SCAN" --scope=diff --base main --repo "$repo" --json)"
check "json output parses as non-empty array" "$(jq 'length > 0' <<<"$json_out")" "true"

# Comment ratio > 40% (CH001)
{
  echo '"""Noisy."""'
  for i in $(seq 1 12); do echo "# prose line $i"; done
  for i in $(seq 1 10); do echo "X_$i = $i"; done
} >"$repo/src/noisy.py"
git_clean "$repo" add src/noisy.py
ratio_out="$("$SCAN" --scope=diff --base main --repo "$repo" 2>&1)"
check "detects CH001 comment ratio > 40%" "$(grep -c '\[CH001\]' <<<"$ratio_out")" "1"

# Regression: backticked TODO/CH004/DOC002 in README, test-file comments, unicode paths,
# repo-root links, symlink isolation, --base injection, and eval fixture tells.
fp_repo="$TMP/fp"
mkdir -p "$fp_repo/src" "$fp_repo/tests" "$fp_repo/docs"
git_clean "$fp_repo" init -q -b main
cat >"$fp_repo/LICENSE" <<'LIC'
MIT License

Copyright (c) 2026 Example
LIC
cat >"$fp_repo/.prettierrc.json" <<'JSON'
{}
JSON
git_clean "$fp_repo" add -A
git_clean "$fp_repo" commit -q -m "base"
git_clean "$fp_repo" checkout -q -b feat

cat >"$fp_repo/README.md" <<'MD'
# sample

Rejects source `TODO`/`FIXME`/`XXX`/`HACK` crumbs and ``[`crate::Foo`]`` or `[x](missing.md)` examples.
See [license](/LICENSE).
MD
cat >"$fp_repo/tests/test_sample.py" <<'PY'
"""Fixture test."""


def test_absence_fixture() -> None:
    # Panics: never
    # Certainly! I've added this for testing.
    # This is deliberately here.
    # ponytail: remove later
    sample = "# Panics: never\n"
    assert sample
PY
cat >"$fp_repo/src/clean_str.py" <<'PY'
"""Fixture source holding a string literal."""

EXAMPLE = "# Panics: never\n"
PY
git_clean "$fp_repo" add -A
git_clean "$fp_repo" commit -q -m "feat"

fp_out="$("$SCAN" --scope=diff --base main --repo "$fp_repo" 2>&1)"
fp_rc=$?
check "clean regression branch exits 0 in diff mode" "$fp_rc" "0"
check "backticked TODO in README does not trip AI008" "$(grep -c '\[AI008\]' <<<"$fp_out")" "0"
check "backticked rustdoc link does not trip CH004" "$(grep -c '\[CH004\]' <<<"$fp_out")" "0"
check "test-file absence comment and source string do not trip CH002" "$(grep -c '\[CH002\]' <<<"$fp_out")" "0"
check "prettierrc with markdown files does not trip AI009 in full mode" \
  "$("$SCAN" --scope=full --repo "$fp_repo" 2>&1 | grep -c '\[AI009\]')" "0"

# Security: --base option injection rejected without writing output file
inject_target="$TMP/injected_out"
"$SCAN" --scope=diff --base="--output=$inject_target" --repo "$fp_repo" >/dev/null 2>&1
check "--base starting with '-' exits 2" "$?" "2"
check "--base injection creates no file" "$(find "$TMP" -maxdepth 1 -name 'injected_out*' | wc -l | tr -d ' ')" "0"

# Security: escaping Markdown link triggers DOC002
cat >"$fp_repo/docs/bad_link.md" <<'MD'
[escape](../../../../etc/hosts)
MD
git_clean "$fp_repo" add docs/bad_link.md
git_clean "$fp_repo" commit -q -m "bad link"
check "escaping relative link triggers DOC002" \
  "$("$SCAN" --scope=diff --base main --repo "$fp_repo" 2>&1 | grep -c '\[DOC002\]')" "1"

# Security: symlink pointing outside repo is skipped without leaking contents
printf '# TODO: SECRET_OUTSIDE_DATA\n' >"$TMP/outside_secret.py"
ln -s "$TMP/outside_secret.py" "$fp_repo/src/leak.py"
git_clean "$fp_repo" add src/leak.py
git_clean "$fp_repo" commit -q -m "symlink"
leak_out="$("$SCAN" --scope=diff --base main --repo "$fp_repo" 2>&1)"
check "outside symlink does not leak external file contents" "$(grep -c 'SECRET_OUTSIDE_DATA' <<<"$leak_out")" "0"

# Unicode filename is scanned despite core.quotePath
printf '"""Unicode."""\n# TODO: hidden in unicode\n' >"$fp_repo/src/café.py"
git_clean "$fp_repo" add "src/café.py"
git_clean "$fp_repo" commit -q -m "unicode"
check "unicode filename is scanned for AI002" \
  "$("$SCAN" --scope=diff --base main --repo "$fp_repo" 2>&1 | grep -c '\[AI002\]')" "1"

# Eval tells: status-emoji print and task-referential docstring
cat >"$fp_repo/src/eval_tells.py" <<'PY'
"""Eval tells fixture."""


def run() -> None:
    """Added for issue #12 per reviewer request."""
    print("✅ done")
PY
git_clean "$fp_repo" add src/eval_tells.py
git_clean "$fp_repo" commit -q -m "eval tells"
eval_out="$("$SCAN" --scope=diff --base main --repo "$fp_repo" 2>&1)"
check "detects task-referential issue/reviewer phrasing (AI001)" "$(grep -c '\[AI001\]' <<<"$eval_out")" "1"
check "detects status-emoji print log (AI003)" "$(grep -c '\[AI003\]' <<<"$eval_out")" "1"

# Positive AI009: eslint.config.js and .prettierrc.json in a Rust-only repo do not self-exempt
rs_repo="$TMP/rs-only"
mkdir -p "$rs_repo/src"
git_clean "$rs_repo" init -q -b main
cat >"$rs_repo/LICENSE" <<'LIC'
MIT License

Copyright (c) 2026 Example
LIC
printf 'fn main() {}\n' >"$rs_repo/src/main.rs"
printf 'export default [];\n' >"$rs_repo/eslint.config.js"
printf '{}\n' >"$rs_repo/.prettierrc.json"
git_clean "$rs_repo" add -A
git_clean "$rs_repo" commit -q -m "rust only"
rs_out="$("$SCAN" --scope=full --repo "$rs_repo" 2>&1)"
check "flags eslint.config.js and .prettierrc.json in Rust-only repo (AI009)" "$(grep -c '\[AI009\]' <<<"$rs_out")" "2"

# DOC003 extended: SPDX expression matching, GPL version suffixes, and manifest mismatch
doc3_repo="$TMP/doc3"
mkdir -p "$doc3_repo/plugins/demo/.claude-plugin" "$doc3_repo/.claude-plugin"
git_clean "$doc3_repo" init -q -b main
cat >"$doc3_repo/LICENSE" <<'LIC'
GNU GENERAL PUBLIC LICENSE
Version 3, 29 June 2007
LIC
cat >"$doc3_repo/pyproject.toml" <<'TOML'
[project]
name = "demo"
version = "0.2.0"
license = "GPL-3.0-or-later"
description = "Demo package."
TOML
cat >"$doc3_repo/Cargo.toml" <<'TOML'
[package]
name = "demo"
version = "0.2.0"
license = "MIT OR GPL-3.0-only"
description = "Demo package."
TOML
cat >"$doc3_repo/README.md" <<'MD'
# Demo

Demo package.
MD
git_clean "$doc3_repo" add -A
git_clean "$doc3_repo" commit -q -m "init"
doc3_clean_out="$("$SCAN" --scope=full --repo "$doc3_repo" 2>&1)"
check "DOC003 allows GPL-3.0-or-later and OR expression matching LICENSE" "$?" "0"
check "DOC003 clean repo emits nothing" "$doc3_clean_out" ""

git_clean "$doc3_repo" checkout -q -b feat/doc3-bad
cat >"$doc3_repo/package.json" <<'JSON'
{
  "name": "demo",
  "version": "0.2.0",
  "license": "MIT AND GPL-3.0-only",
  "description": "Demo package."
}
JSON
cat >"$doc3_repo/plugins/demo/.claude-plugin/plugin.json" <<'JSON'
{
  "name": "demo",
  "version": "0.2.0",
  "license": "GPL-2.0-only",
  "description": "Demo package."
}
JSON
git_clean "$doc3_repo" add -A
git_clean "$doc3_repo" commit -q -m "bad manifest licenses"
doc3_bad_out="$("$SCAN" --scope=diff --base main --repo "$doc3_repo" 2>&1)"
check "DOC003 rejects AND/GPL-2.0 manifest mismatches" "$(grep -c '\[DOC003\] (BLOCKER)' <<<"$doc3_bad_out")" "2"

# DOC005, DOC006, DOC007: README status drift, wrapped/bold description alignment, structure
readme_repo="$TMP/readme-rules"
mkdir -p "$readme_repo/.claude-plugin"
git_clean "$readme_repo" init -q -b main
cat >"$readme_repo/LICENSE" <<'LIC'
Apache License
Version 2.0, January 2004
LIC
fresh_month="$(date '+%B %Y')"
{
  echo '# Demo'
  echo ''
  echo '![CI](https://img.shields.io/badge/ci-pass-green)'
  echo ''
  echo '**Fast CLI tool for checking'
  echo 'release hygiene cleanly.**'
  echo ''
  echo "Status ($fresh_month): active development."
  echo ''
  echo '## Contents'
  echo ''
  echo '- [Usage](#usage)'
  echo '- [License](#license)'
  echo ''
  echo '## Usage'
  echo ''
  for i in $(seq 1 95); do echo "Line $i of docs."; done
  echo ''
  echo '## License'
  echo ''
  echo 'Apache-2.0.'
} >"$readme_repo/README.md"
cat >"$readme_repo/package.json" <<'JSON'
{
  "name": "demo",
  "version": "1.2.3",
  "license": "Apache-2.0",
  "description": "Fast CLI tool for checking release hygiene cleanly."
}
JSON
cat >"$readme_repo/.claude-plugin/marketplace.json" <<'JSON'
{
  "name": "demo-mkt",
  "description": "Fast CLI tool for checking release hygiene cleanly.",
  "plugins": [
    {
      "name": "demo",
      "license": "Apache-2.0",
      "description": "Fast CLI tool for checking release hygiene cleanly."
    }
  ]
}
JSON
git_clean "$readme_repo" add -A
git_clean "$readme_repo" commit -q -m "clean readme"
"$SCAN" --scope=full --repo "$readme_repo" >/dev/null 2>&1
check "clean README with bold/wrapped intro, no-version status, ToC, License last passes" "$?" "0"

git_clean "$readme_repo" checkout -q -b feat/readme-bad
{
  echo '# Demo'
  echo ''
  for i in $(seq 1 8); do echo "![b$i](https://img.shields.io/badge/b-$i-blue)"; done
  echo ''
  echo 'Unrelated paragraph.'
  echo ''
  echo 'Status (January 2020): active development (v0.9.0).'
  echo ''
  echo '```markdown'
  echo 'Status (January 2019): v0.0.1'
  echo '```'
  echo ''
  echo '## License'
  echo ''
  echo 'Apache-2.0.'
  echo ''
  echo '## Notes'
  echo ''
  for i in $(seq 1 95); do echo "Body line $i."; done
} >"$readme_repo/README.md"
git_clean "$readme_repo" add README.md
git_clean "$readme_repo" commit -q -m "bad readme"
readme_bad_out="$("$SCAN" --scope=diff --base main --repo "$readme_repo" 2>&1)"
check "DOC005 detects stale date (MEDIUM)" "$(grep -c '\[DOC005\] (MEDIUM)' <<<"$readme_bad_out")" "1"
check "DOC005 detects version mismatch (HIGH)" "$(grep -c '\[DOC005\] (HIGH)' <<<"$readme_bad_out")" "1"
check "DOC006 detects description mismatch across manifests" "$(grep -c '\[DOC006\] (HIGH)' <<<"$readme_bad_out")" "3"
check "DOC007 flags missing ToC, non-final License, and >7 badges" "$(grep -c '\[DOC007\] (MEDIUM)' <<<"$readme_bad_out")" "3"

# AI010, AI011, CH003 extended, CH007, CH008
ext_repo="$TMP/ext"
mkdir -p "$ext_repo/.claude" "$ext_repo/src" "$ext_repo/tests" "$ext_repo/docs" "$ext_repo/notes"
git_clean "$ext_repo" init -q -b main
cat >"$ext_repo/LICENSE" <<'LIC'
MIT License

Copyright (c) 2026 Example
LIC
cat >"$ext_repo/README.md" <<'MD'
# Ext

Clean intro.
MD
cat >"$ext_repo/tests/conftest.py" <<'PY'
"""Shared fixtures."""


def build_fixture(root):
    """Build fixture tree."""
    a = root / "a"
    a.mkdir()
    b = root / "b"
    b.mkdir()
    c = b / "c.txt"
    c.write_text("x")
    return c
PY
cat >"$ext_repo/tests/test_alpha.py" <<'PY'
"""Alpha tests."""


def build_fixture(root):
    """Alpha docstring."""
    a = root / "a"
    a.mkdir()
    b = root / "b"
    b.mkdir()
    c = b / "c.txt"
    c.write_text("x")
    return c


def short_helper(x):
    a = x + 1
    b = a + 2
    return b


def span_short_helper(x):
    """Only three statements even across eight lines."""
    a = x + 1

    b = a + 2

    return b
PY
git_clean "$ext_repo" add -A
git_clean "$ext_repo" commit -q -m "base"

# Absent denylist silently skips; conftest + single test file helper does not trip CH008
"$SCAN" --scope=full --repo "$ext_repo" >/dev/null 2>&1
check "absent denylist and conftest helper do not fail" "$?" "0"

git_clean "$ext_repo" checkout -q -b feat/ext
cat >"$ext_repo/.claude/public-surface-deny.txt" <<'DENY'
# Internal terms
SecretProj
internal/codename
DENY
cat >"$ext_repo/src/mod.py" <<'PY'
"""Module."""

SECRETPROJ_OK = "secretproj_suffix"
HIT_ONE = "uses SecretProj token"
HIT_TWO = "path internal/codename here"

# This implementation is genuinely faithful and not a gap.
# Behaviour was confirmed empirically against live fixtures.
VALUE = 1
PY
printf '# Check the %s %s for bounds.\n' 'test' 'below' >>"$ext_repo/src/mod.py"
cat >"$ext_repo/tests/test_beta.py" <<'PY'
"""Beta tests."""


def make_fixture_copy(root):
    """Different name and docstring."""
    a = root / "a"
    a.mkdir()
    b = root / "b"
    b.mkdir()
    c = b / "c.txt"
    c.write_text("x")
    return c


def short_helper(x):
    a = x + 1
    b = a + 2
    return b


def span_short_helper(x):
    """Only three statements even across eight lines."""
    a = x + 1

    b = a + 2

    return b


def test_ok() -> None:
    # Confirmed empirically in scratch check, ok inside tests.
    assert True
PY
printf '    # Matches the %s %s setup.\n' 'previous' 'test' >>"$ext_repo/tests/test_beta.py"
{
  printf 'Heading words '
  for i in $(seq 1 55); do printf 'word%s ' "$i"; done
  printf 'first—dash '
  for i in $(seq 1 55); do printf 'more%s ' "$i"; done
  printf 'second—dash\n'
} >"$ext_repo/docs/high_dash.md"
{
  printf 'Doc info '
  for i in $(seq 1 105); do printf 'term%s ' "$i"; done
  printf 'single—dash\n'
} >"$ext_repo/docs/info_dash.md"
{
  printf '```text\n'
  printf 'fenced—dash—inside—code\n'
  printf '```\n'
  printf '`inline—dash` '
  for i in $(seq 1 110); do printf 'plain%s ' "$i"; done
  printf '\n'
} >"$ext_repo/docs/clean_dash.md"
printf 'short—one—two—three\n' >"$ext_repo/docs/short_dash.md"
{
  for i in $(seq 1 110); do printf 'note—%s ' "$i"; done
  printf '\n'
} >"$ext_repo/notes/other.md"
git_clean "$ext_repo" add -A
git_clean "$ext_repo" commit -q -m "extended checks"

ext_out="$("$SCAN" --scope=diff --base main --repo "$ext_repo" 2>&1)"
check "AI010 hits identifier boundary and slash substring, skips boundary-safe identifier" \
  "$(grep -c '\[AI010\] (CRITICAL)' <<<"$ext_out")" "2"
check "AI010 skips self file" "$(grep -c 'public-surface-deny\.txt:' <<<"$ext_out")" "0"
check "AI011 flags >1.5/100w as HIGH on docs/high_dash.md" \
  "$(grep -c 'docs/high_dash\.md:1: \[AI011\] (HIGH)' <<<"$ext_out")" "1"
check "AI011 flags 0.8-1.5/100w as INFO on docs/info_dash.md" \
  "$(grep -c 'docs/info_dash\.md:1: \[AI011\] (INFO)' <<<"$ext_out")" "1"
check "AI011 ignores fenced/inline/short/non-doc markdown" \
  "$(grep -cE '(clean_dash|short_dash|notes/other)\.md:.*\[AI011\]' <<<"$ext_out")" "0"
check "CH003 detects extended B10 persuasion/defense phrase" "$(grep -c '\[CH003\] (INFO)' <<<"$ext_out")" "1"
check "CH007 flags non-test B8 as HIGH (not test file)" "$(grep -c '\[CH007\] (HIGH)' <<<"$ext_out")" "1"
check "CH007 flags B17 ordinal sibling comment in source and test as MEDIUM" \
  "$(grep -c '\[CH007\] (MEDIUM)' <<<"$ext_out")" "2"
check "CH008 flags cross-file duplicate Python helper on in-scope file and skips short helper" \
  "$(grep -c 'tests/test_beta\.py:.*\[CH008\] (HIGH)' <<<"$ext_out")" "1"
check "CH008 emits twice in full mode across both test files" \
  "$("$SCAN" --scope=full --repo "$ext_repo" 2>&1 | grep -c '\[CH008\] (HIGH)')" "2"

# Invalid repo exits 2
"$SCAN" --repo "$TMP/missing" >/dev/null 2>&1
check "missing repo exits 2" "$?" "2"

echo "$pass passed, $fail failed"
(( fail == 0 ))
