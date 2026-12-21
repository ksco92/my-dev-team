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
  echo '<a href="https://example.com"><img src="https://example.com/b.svg" alt="b"></a>'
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

    return b
PY
cat >"$ext_repo/tests/test_alpha.py" <<'PY'
"""Alpha tests."""


def build_fixture(root):
    """
    Alpha docstring.
    """
    a = root / "a"
    a.mkdir()
    b = root / "b"
    return b


def short_helper(x):
    a = x + 1
    b = a + 2
    return b


def span_short_helper(x):
    """Only three statements even across eight lines."""
    a = x + 1

    b = a + 2


    return b


def four_stmt_short_span(x):
    """Four statements across seven lines."""
    a = x + 1
    b = a + 2

    c = b + 3
    return c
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
org/secret
secret
DENY
cat >"$ext_repo/src/mod.py" <<'PY'
"""Module."""

SECRETPROJ_OK = "secretproj_suffix"
HIT_ONE = "uses SecretProj token"
HIT_TWO = "path internal/codename here"
HIT_THREE = "org/secretx org/secret "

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

    return b


def short_helper(x):
    a = x + 1
    b = a + 2
    return b


def span_short_helper(x):
    """Only three statements even across eight lines."""
    a = x + 1

    b = a + 2


    return b


def four_stmt_short_span(x):
    """Four statements across seven lines."""
    a = x + 1
    b = a + 2

    c = b + 3
    return c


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
  printf "\`inline—dash\` "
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
check "AI010 hits identifier boundary, slash substring, and overlapping terms" \
  "$(grep -c '\[AI010\] (CRITICAL)' <<<"$ext_out")" "4"
check "AI010 overlapping org/secret and secret both fire on same line" \
  "$(grep -cE "denylist term '(org/)?secret'" <<<"$ext_out")" "2"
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

bound_repo="$TMP/boundaries"
mkdir -p "$bound_repo/docs" "$bound_repo/tests"
git_clean "$bound_repo" init -q -b main
cat >"$bound_repo/LICENSE" <<'LIC'
Mozilla Public License Version 2.0

1.12. "Secondary License" means either the GNU General Public License, Version 2.0,
the GNU Lesser General Public License, Version 2.1, or any later versions.
LIC
cat >"$bound_repo/package.json" <<'JSON'
{
  "name": "mpl-demo",
  "version": "1.0.0",
  "license": "MPL-2.0",
  "description": "MPL boundary demo."
}
JSON
fresh_90_month="$(python3 -c 'import datetime; c = datetime.date.today() - datetime.timedelta(days=90); print(c.strftime("%B %Y"))')"
stale_90_month="$(python3 -c 'import datetime; c = datetime.date.today() - datetime.timedelta(days=90); p = c.replace(day=1) - datetime.timedelta(days=1); print(p.strftime("%B %Y"))')"
{
  echo '# MPL Demo'
  echo ''
  for i in $(seq 1 7); do echo "![b$i](https://img.shields.io/badge/b-$i-blue)"; done
  echo ''
  echo 'MPL boundary demo.'
  echo ''
  echo "Status ($fresh_90_month): active development."
  echo ''
  echo '## API'
  echo ''
  cat <<'TOC'
- [`func_0`](#func_0)
- [`func_1`](#func_1)
- [`func_2`](#func_2)
TOC
  echo ''
  for i in $(seq 1 86); do echo "Line $i."; done
} >"$bound_repo/README.md"
{
  for i in $(seq 1 98); do printf 'w%s ' "$i"; done
  printf 'a—b—c—d—e\n'
} >"$bound_repo/docs/words_99.md"
{
  for i in $(seq 1 98); do printf 'w%s ' "$i"; done
  printf 'one—dash two—dash\n'
} >"$bound_repo/docs/w100.md"
{
  for i in $(seq 1 124); do printf 'w%s ' "$i"; done
  printf 'one—dash\n'
} >"$bound_repo/docs/exact_080.md"
{
  for i in $(seq 1 197); do printf 'w%s ' "$i"; done
  printf 'd1—a d2—b d3—c\n'
} >"$bound_repo/docs/exact_150.md"
{
  for i in $(seq 1 196); do printf 'w%s ' "$i"; done
  printf 'd1—a d2—b d3—c\n'
} >"$bound_repo/docs/above_150.md"
git_clean "$bound_repo" add -A
git_clean "$bound_repo" commit -q -m "mpl and boundaries"
bound_out="$("$SCAN" --scope=full --repo "$bound_repo" 2>&1)"
check "MPL-2.0, 7 badges, backticked ToC, and 90-day boundary fresh status pass cleanly" \
  "$(grep -cE '\[(DOC003|DOC005|DOC007)\]' <<<"$bound_out")" "0"
check "AI011 skips 99-word doc and <=0.80/100w doc" \
  "$(grep -cE '(words_99|exact_080)\.md:.*\[AI011\]' <<<"$bound_out")" "0"
check "AI011 flags exact 100-word doc with 2 dashes as HIGH" "$(grep -c 'w100\.md:1: \[AI011\] (HIGH)' <<<"$bound_out")" "1"
check "AI011 grades exact 1.50/100w as INFO" "$(grep -c 'exact_150\.md:1: \[AI011\] (INFO)' <<<"$bound_out")" "1"
check "AI011 grades 1.51/100w as HIGH" "$(grep -c 'above_150\.md:1: \[AI011\] (HIGH)' <<<"$bound_out")" "1"

rm -f "$bound_repo/docs/"*.md
{
  echo '# MPL Demo'
  echo ''
  echo 'MPL boundary demo.'
  echo ''
  echo "Status ($stale_90_month): active development."
  echo ''
  echo '## API'
  echo ''
  for i in $(seq 1 91); do echo "Line $i."; done
} >"$bound_repo/README.md"
git_clean "$bound_repo" add -A
git_clean "$bound_repo" commit -q -m "99 lines"
bound_99_out="$("$SCAN" --scope=full --repo "$bound_repo" 2>&1)"
check "DOC007 allows 99-line README without ToC" "$(grep -c '\[DOC007\]' <<<"$bound_99_out")" "0"
check "DOC005 flags month-end >90 days ago as MEDIUM" "$(grep -c '\[DOC005\] (MEDIUM)' <<<"$bound_99_out")" "1"
echo "Line 92." >>"$bound_repo/README.md"
git_clean "$bound_repo" add README.md
git_clean "$bound_repo" commit -q -m "100 lines"
check "DOC007 flags 100-line README without ToC" \
  "$("$SCAN" --scope=full --repo "$bound_repo" 2>&1 | grep -c '\[DOC007\]')" "1"

git_clean "$bound_repo" checkout -q -b feat/mpl-bad
cat >"$bound_repo/package.json" <<'JSON'
{
  "name": "mpl-demo",
  "version": "1.0.0",
  "license": "GPL-2.0",
  "description": "MPL boundary demo."
}
JSON
git_clean "$bound_repo" add package.json
git_clean "$bound_repo" commit -q -m "gpl mismatch"
check "MPL-2.0 LICENSE rejects GPL-2.0 manifest (DOC003)" \
  "$("$SCAN" --scope=diff --base main --repo "$bound_repo" 2>&1 | grep -c '\[DOC003\] (BLOCKER)')" "1"

nest_repo="$TMP/nest"
mkdir -p "$nest_repo/tests" "$nest_repo/src" "$nest_repo/.claude-plugin"
git_clean "$nest_repo" init -q -b main
cat >"$nest_repo/LICENSE" <<'LIC'
MIT License

Copyright (c) 2026 Example
LIC
deep_spdx="$(python3 -c 'print("(" * 400 + "MIT" + ")" * 400)')"
cat >"$nest_repo/package.json" <<JSON
{
  "name": "nest-demo",
  "version": "1.0.0",
  "license": "$deep_spdx"
}
JSON
python3 -c '
import pathlib
pathlib.Path("'"$nest_repo"'/.claude-plugin/plugin.json").write_text("{\"name\": \"nest\", \"big\": " + "9" * 5000 + "}\n")
pathlib.Path("'"$nest_repo"'/Cargo.toml").write_text("[package]\nname = \"nest\"\nversion = \"1.0.0\"\nbig = " + "9" * 5000 + "\n")
pathlib.Path("'"$nest_repo"'/pyproject.toml").write_text("[project]\nname = \"nest-demo\"\nlicense = \"MIT OR\"\ndep = " + "[" * 1500 + "1" + "]" * 1500 + "\n")
pathlib.Path("'"$nest_repo"'/src/peg.py").write_text("(" * 2000 + "1" + ")" * 2000 + "\n# TODO: still scanned\n")
pathlib.Path("'"$nest_repo"'/tests/test_nest.py").write_text(
    "\"\"\"Deep AST.\"\"\"\n\n\ndef make_deep(x):\n    a = 1\n    b = 2\n    c = 3\n    d = 4\n    e = 5\n    f = 6\n    return "
    + " + ".join(["x"] * 1500)
    + "\n\n\ndef test_dup() -> None:\n    assert True\n\n\ndef test_dup() -> None:\n    assert True\n"
)
pathlib.Path("'"$nest_repo"'/tests/test_hex.py").write_text(
    "def make_big_hex():\n    a = 1\n    b = 2\n    c = 3\n    d = 4\n    e = 5\n    f = 6\n    return 0x" + "f" * 5000 + "\n"
)
'
git_clean "$nest_repo" add -A
git_clean "$nest_repo" commit -q -m "deep nest"
nest_out="$("$SCAN" --scope=full --repo "$nest_repo" 2>&1)"
nest_rc=$?
check "deep nesting + oversized ints + PEG overflow returns 1 (never exits 2)" "$nest_rc" "1"
check "deep SPDX triggers DOC003" "$(grep -c 'package\.json:.*\[DOC003\] (BLOCKER)' <<<"$nest_out")" "1"
check "deep TOML and oversized JSON/TOML skip cleanly while test_nest reports CH006" \
  "$(grep -c 'tests/test_nest\.py:.*\[CH006\] (HIGH)' <<<"$nest_out")" "1"
check "PEG-overflowing Python file still scans lines for AI002" \
  "$(grep -c 'src/peg\.py:.*\[AI002\] (CRITICAL)' <<<"$nest_out")" "1"

trail_repo="$TMP/trail-or"
mkdir -p "$trail_repo"
git_clean "$trail_repo" init -q -b main
cp "$nest_repo/LICENSE" "$trail_repo/LICENSE"
cat >"$trail_repo/package.json" <<'JSON'
{
  "name": "trail",
  "version": "1.0.0",
  "license": "MIT OR"
}
JSON
git_clean "$trail_repo" add -A
git_clean "$trail_repo" commit -q -m "trail"
check "trailing OR fails DOC003 even when LHS matches LICENSE" \
  "$("$SCAN" --scope=full --repo "$trail_repo" 2>&1 | grep -c '\[DOC003\] (BLOCKER)')" "1"

# Codex AI001, AI005, and .codex-plugin/plugin.json DOC005/DOC006 checks
codex_repo="$TMP/codex-rules"
mkdir -p "$codex_repo/plugins/demo/.codex-plugin" "$codex_repo/src" "$codex_repo/.codex/sessions"
git_clean "$codex_repo" init -q -b main
cat >"$codex_repo/LICENSE" <<'LIC'
Apache License
Version 2.0, January 2004
LIC
cat >"$codex_repo/README.md" <<MD
# Demo

Codex demo plugin.

Status ($fresh_month): active development (v1.0.0).
MD
cat >"$codex_repo/plugins/demo/.codex-plugin/plugin.json" <<'JSON'
{
  "name": "demo",
  "version": "1.0.0",
  "license": "Apache-2.0",
  "description": "Codex demo plugin."
}
JSON
printf '"""Clean."""\nVALUE = 1\n' >"$codex_repo/src/app.py"
git_clean "$codex_repo" add -A
git_clean "$codex_repo" commit -q -m "clean codex"
"$SCAN" --scope=full --repo "$codex_repo" >/dev/null 2>&1
check "clean .codex-plugin manifest passes preflight-scan" "$?" "0"

git_clean "$codex_repo" checkout -q -b feat/codex-bad
printf '"""Leaked."""\n# generated %s codex\nVALUE = 2\n' "by" >"$codex_repo/src/codex_bad.py"
printf '{}\n' >"$codex_repo/.codex/rollout.jsonl"
printf '{}\n' >"$codex_repo/.codex/sessions/s1.jsonl"
mkdir -p "$codex_repo/.codex/rollout"
printf '{}\n' >"$codex_repo/.codex/rollout/nested.jsonl"
cat >"$codex_repo/plugins/demo/.codex-plugin/plugin.json" <<'JSON'
{
  "name": "demo",
  "version": "1.0.1",
  "license": "Apache-2.0",
  "description": "Drifted codex plugin description."
}
JSON
git_clean "$codex_repo" add -A
git_clean "$codex_repo" commit -q -m "codex violations"
codex_bad_out="$("$SCAN" --scope=diff --base main --repo "$codex_repo" 2>&1)"
check "AI001 detects generated by codex" "$(grep -c '\[AI001\]' <<<"$codex_bad_out")" "1"
check "AI005 detects .codex/rollout.jsonl and .codex/sessions/s1.jsonl only" "$(grep -c '\[AI005\]' <<<"$codex_bad_out")" "2"
check "DOC005 detects version drift in .codex-plugin/plugin.json" "$(grep -c '\[DOC005\] (HIGH)' <<<"$codex_bad_out")" "1"
check "DOC006 detects description drift in .codex-plugin/plugin.json" "$(grep -c '\[DOC006\] (HIGH)' <<<"$codex_bad_out")" "1"

root_codex_repo="$TMP/root-codex"
mkdir -p "$root_codex_repo/.codex-plugin"
git_clean "$root_codex_repo" init -q -b main
cp "$codex_repo/LICENSE" "$root_codex_repo/LICENSE"
cat >"$root_codex_repo/README.md" <<MD
# Root Codex

Root codex plugin.

Status ($fresh_month): active development (v1.0.0).
MD
cat >"$root_codex_repo/.codex-plugin/plugin.json" <<'JSON'
{
  "name": "root-codex",
  "version": "1.0.0",
  "license": "Apache-2.0",
  "description": "Root codex plugin."
}
JSON
git_clean "$root_codex_repo" add -A
git_clean "$root_codex_repo" commit -q -m "clean root codex"
"$SCAN" --scope=full --repo "$root_codex_repo" >/dev/null 2>&1
check "clean root .codex-plugin/plugin.json passes preflight-scan" "$?" "0"

git_clean "$root_codex_repo" checkout -q -b feat/root-codex-bad
cat >"$root_codex_repo/.codex-plugin/plugin.json" <<'JSON'
{
  "name": "root-codex",
  "version": "1.0.1",
  "license": "MIT",
  "description": "Drifted root codex description."
}
JSON
git_clean "$root_codex_repo" add -A
git_clean "$root_codex_repo" commit -q -m "root codex drift"
root_codex_out="$("$SCAN" --scope=diff --base main --repo "$root_codex_repo" 2>&1)"
check "DOC003 detects license mismatch in root .codex-plugin/plugin.json" "$(grep -c '\[DOC003\] (BLOCKER)' <<<"$root_codex_out")" "1"
check "DOC005 detects version drift in root .codex-plugin/plugin.json" "$(grep -c '\[DOC005\] (HIGH)' <<<"$root_codex_out")" "1"
check "DOC006 detects description drift in root .codex-plugin/plugin.json" "$(grep -c '\[DOC006\] (HIGH)' <<<"$root_codex_out")" "1"

# .dev-team/public-surface-deny.txt precedence and dual self-exclusion
deny_repo="$TMP/deny-precedence"
mkdir -p "$deny_repo/.dev-team" "$deny_repo/.claude" "$deny_repo/src"
git_clean "$deny_repo" init -q -b main
cp "$ext_repo/LICENSE" "$deny_repo/LICENSE"
cat >"$deny_repo/README.md" <<'MD'
# Deny Demo

Clean intro.
MD
cat >"$deny_repo/.dev-team/public-surface-deny.txt" <<'DENY'
DevTeamOnly
DENY
cat >"$deny_repo/src/sample.py" <<'PY'
"""Sample."""

ONE = "DevTeamOnly"
TWO = "LegacyOnly"
PY
git_clean "$deny_repo" add -A
git_clean "$deny_repo" commit -q -m "dev-team denylist"
deny_dt_out="$("$SCAN" --scope=full --repo "$deny_repo" 2>&1)"
check "AI010 loads .dev-team/public-surface-deny.txt" "$(grep -c '\[AI010\] (CRITICAL)' <<<"$deny_dt_out")" "1"
check "AI010 skips .dev-team/public-surface-deny.txt self file" \
  "$(grep -c 'public-surface-deny\.txt:' <<<"$deny_dt_out")" "0"

# Add legacy denylist referencing the active term to verify precedence and dual self-exclusion
cat >"$deny_repo/.claude/public-surface-deny.txt" <<'DENY'
LegacyOnly
DevTeamOnly
DENY
git_clean "$deny_repo" add .claude/public-surface-deny.txt
git_clean "$deny_repo" commit -q -m "both denylists"
deny_both_out="$("$SCAN" --scope=full --repo "$deny_repo" 2>&1)"
check "AI010 prefers .dev-team/ over .claude/ when both exist" \
  "$(grep -c "denylist term 'DevTeamOnly'" <<<"$deny_both_out")" "1"
check "AI010 ignores legacy term when .dev-team/ denylist exists" \
  "$(grep -c "denylist term 'LegacyOnly'" <<<"$deny_both_out")" "0"
check "AI010 excludes both denylist paths from self-matching" \
  "$(grep -c 'public-surface-deny\.txt:' <<<"$deny_both_out")" "0"

printf '# empty active denylist\n' >"$deny_repo/.dev-team/public-surface-deny.txt"
git_clean "$deny_repo" add .dev-team/public-surface-deny.txt
git_clean "$deny_repo" commit -q -m "empty dev-team denylist"
deny_empty_out="$("$SCAN" --scope=full --repo "$deny_repo" 2>&1)"
check "empty .dev-team/ denylist overrides legacy .claude/ denylist" \
  "$(grep -c '\[AI010\]' <<<"$deny_empty_out")" "0"

: >"$deny_repo/.dev-team/public-surface-deny.txt"
git_clean "$deny_repo" add .dev-team/public-surface-deny.txt
git_clean "$deny_repo" commit -q -m "zero-byte dev-team denylist"
deny_zero_out="$("$SCAN" --scope=full --repo "$deny_repo" 2>&1)"
check "zero-byte .dev-team/ denylist overrides legacy .claude/ denylist" \
  "$(grep -c '\[AI010\]' <<<"$deny_zero_out")" "0"

# Extensionless shebang detection and negative cases
shebang_repo="$TMP/shebang"
mkdir -p "$shebang_repo/bin" "$shebang_repo/tests"
git_clean "$shebang_repo" init -q -b main
cp "$ext_repo/LICENSE" "$shebang_repo/LICENSE"
cat >"$shebang_repo/README.md" <<'MD'
# Shebang Demo

Clean intro.
MD
cat >"$shebang_repo/bin/py_env" <<'PY'
#!/usr/bin/env python3
"""Python CLI."""

HOME_DIR = "/Users/alice/work"
# See [`crate::foo`]
PY
cat >"$shebang_repo/bin/py_split" <<'PY'
#!/usr/bin/env -S python3 -u
# TODO: split flag
PY
cat >"$shebang_repo/bin/py_unset" <<'PY'
#!/usr/bin/env -u PYTHONPATH python3
# TODO: unset flag
PY
cat >"$shebang_repo/bin/py_c" <<'PY'
#!/usr/bin/env -C /tmp python3
# TODO: -C flag
PY
cat >"$shebang_repo/bin/py_unset_long" <<'PY'
#!/usr/bin/env --unset PYTHONPATH python3
# TODO: --unset flag
PY
cat >"$shebang_repo/bin/py_chdir" <<'PY'
#!/usr/bin/env --chdir /tmp python3
# TODO: --chdir flag
PY
cat >"$shebang_repo/bin/py_dd" <<'PY'
#!/usr/bin/env -- python3
# TODO: double dash
PY
cat >"$shebang_repo/bin/py_abs" <<'PY'
#!/usr/bin/env /usr/bin/python3
# TODO: absolute python path via env
PY
cat >"$shebang_repo/bin/py_direct" <<'PY'
#!/usr/bin/python3.12
# TODO: direct versioned python
PY
cat >"$shebang_repo/tests/py_test_script" <<'PY'
#!/usr/bin/env python3


def test_dup() -> None:
    assert True


def test_dup() -> None:
    assert True
PY
cat >"$shebang_repo/bin/sh_env" <<'SH'
#!/usr/bin/env bash
# TODO: bash crumb
HOME_DIR="/Users/alice/sh"
# See [`crate::not_python`]
SH
cat >"$shebang_repo/bin/sh_direct" <<'SH'
#!/bin/sh
# TODO: sh crumb
SH
cat >"$shebang_repo/bin/zsh_env" <<'SH'
#!/usr/bin/env zsh
# TODO: zsh crumb
SH
for non_script in NOTICE Makefile Dockerfile PLAIN; do
  printf '# TODO: ignored\n/Users/alice/ignored\n' >"$shebang_repo/$non_script"
done
printf '#!/usr/bin/env python3\n# TODO: ignored suffix\n' >"$shebang_repo/bin/notes.txt"
printf '#!/usr/bin/env ruby\n# TODO: ignored interpreter\n' >"$shebang_repo/bin/ruby_tool"
printf '#!\n# TODO: empty shebang\n' >"$shebang_repo/bin/empty_shebang"
printf '#!/usr/bin/env -S\n# TODO: env flag only\n' >"$shebang_repo/bin/env_only"
printf '#!/usr/bin/env -S foo python3\n# TODO: non-python cmd\n' >"$shebang_repo/bin/bad_env"
printf '#!/usr/bin/env -- -foo python3\n# TODO: dash arg after --\n' >"$shebang_repo/bin/bad_dd"
python3 -c '
import pathlib
pathlib.Path("'"$shebang_repo"'/bin/bad_unicode_ver").write_text(
    "#!/usr/bin/env python3.\u0661\n# TODO: non-ascii digit\n",
    encoding="utf-8",
)
'
git_clean "$shebang_repo" add -A
git_clean "$shebang_repo" commit -q -m "shebang cases"
shebang_out="$("$SCAN" --scope=full --repo "$shebang_repo" 2>&1)"
check "shebang python scripts trigger AI007 and CH004" \
  "$(grep -cE '^bin/py_env:.*\[(AI007|CH004)\]' <<<"$shebang_out")" "2"
check "shebang python variants (-S, -u, -C, --unset, --chdir, --, /usr/bin/python3, python3.12) trigger AI002" \
  "$(grep -cE '^bin/py_(split|unset|c|unset_long|chdir|dd|abs|direct):.*\[AI002\]' <<<"$shebang_out")" "8"
check "extensionless python test script triggers CH006" \
  "$(grep -c '^tests/py_test_script:.*\[CH006\] (HIGH)' <<<"$shebang_out")" "1"
check "shebang shell scripts trigger AI002 and AI007 without Python CH004" \
  "$(grep -cE '^bin/(sh_env|sh_direct|zsh_env):.*\[(AI002|AI007)\]' <<<"$shebang_out")" "4"
check "shebang shell script does not trigger Python CH004" \
  "$(grep -c '^bin/sh_env:.*\[CH004\]' <<<"$shebang_out")" "0"
check "non-script extensionless, suffixed, and unrecognized shebang files stay skipped" \
  "$(grep -cE '^(NOTICE|Makefile|Dockerfile|PLAIN|bin/(notes\.txt|ruby_tool|empty_shebang|env_only|bad_env|bad_dd|bad_unicode_ver)):' <<<"$shebang_out")" "0"

# AI004 (README AI-slop prose) and AI006 (tracked build/cache artifacts): positive and negative
hygiene_repo="$TMP/hygiene-guards"
mkdir -p "$hygiene_repo/docs" "$hygiene_repo/src"
git_clean "$hygiene_repo" init -q -b main
cp "$ext_repo/LICENSE" "$hygiene_repo/LICENSE"
cat >"$hygiene_repo/README.md" <<'MD'
# Hygiene Demo

Use `delve` in inline code without triggering the prose rule.

```text
tapestry and vibrant inside a fenced block stay ignored.
```
MD
cat >"$hygiene_repo/docs/guide.md" <<'MD'
# Guide

This non-README page mentions delve and seamless without triggering AI004.
MD
cat >"$hygiene_repo/src/cache_helper.py" <<'PY'
"""Clean helper."""


def run() -> int:
    """Return zero."""
    return 0
PY
cat >"$hygiene_repo/docs/coverage_notes.md" <<'MD'
# Coverage Notes

Notes on coverage without tracked build artifacts.
MD
git_clean "$hygiene_repo" add -A
git_clean "$hygiene_repo" commit -q -m "clean hygiene baseline"
mkdir -p "$hygiene_repo/htmlcov"
printf '<html>untracked</html>\n' >"$hygiene_repo/htmlcov/untracked.html"
hygiene_clean_out="$("$SCAN" --scope=full --repo "$hygiene_repo" 2>&1)"
check "AI004 ignores inline code, fenced blocks, and non-README markdown" \
  "$(grep -c '\[AI004\]' <<<"$hygiene_clean_out")" "0"
check "AI006 ignores untracked artifacts and clean source names" \
  "$(grep -c '\[AI006\]' <<<"$hygiene_clean_out")" "0"

git_clean "$hygiene_repo" checkout -q -b feat/ai004-ai006
cat >>"$hygiene_repo/README.md" <<'MD'

A seamless integration across the codebase.
MD
mkdir -p "$hygiene_repo/src/__pycache__" "$hygiene_repo/node_modules/pkg"
printf 'compiled\n' >"$hygiene_repo/src/__pycache__/mod.cpython-312.pyc"
printf 'module.exports = {};\n' >"$hygiene_repo/node_modules/pkg/index.js"
printf '<html>tracked</html>\n' >"$hygiene_repo/htmlcov/index.html"
git_clean "$hygiene_repo" add -f README.md src/__pycache__/mod.cpython-312.pyc node_modules/pkg/index.js htmlcov/index.html
git_clean "$hygiene_repo" commit -q -m "add AI004 and AI006 violations"
hygiene_bad_out="$("$SCAN" --scope=diff --base main --repo "$hygiene_repo" 2>&1)"
check "AI004 flags AI-slop vocabulary in README prose" \
  "$(grep -c '^README\.md:.*\[AI004\] (INFO)' <<<"$hygiene_bad_out")" "1"
check "AI006 flags tracked __pycache__, node_modules, and htmlcov artifacts" \
  "$(grep -c '\[AI006\] (HIGH)' <<<"$hygiene_bad_out")" "3"

# Malformed SPDX expression parser guards (unclosed paren, unexpected operator, missing exception)
spdx_repo="$TMP/spdx-guards"
mkdir -p "$spdx_repo"
git_clean "$spdx_repo" init -q -b main
cp "$ext_repo/LICENSE" "$spdx_repo/LICENSE"
cat >"$spdx_repo/README.md" <<'MD'
# SPDX Demo

Clean intro.
MD
cat >"$spdx_repo/package.json" <<'JSON'
{
  "name": "spdx-demo",
  "version": "1.0.0",
  "license": "(MIT WITH Classpath-exception-2.0)"
}
JSON
git_clean "$spdx_repo" add -A
git_clean "$spdx_repo" commit -q -m "valid compound spdx"
spdx_ok_out="$("$SCAN" --scope=full --repo "$spdx_repo" 2>&1)"
check "valid parenthesized WITH expression passes DOC003" \
  "$(grep -c '\[DOC003\]' <<<"$spdx_ok_out")" "0"

for bad_spdx in "(MIT foo" "(MIT" "OR OR MIT" "MIT WITH )" "MIT WITH"; do
  python3 - "$spdx_repo/package.json" "$bad_spdx" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
p.write_text(json.dumps({"name": "spdx-demo", "version": "1.0.0", "license": sys.argv[2]}, indent=2) + "\n")
PY
  git_clean "$spdx_repo" add package.json
  git_clean "$spdx_repo" commit -q -m "test bad spdx"
  spdx_bad_out="$("$SCAN" --scope=full --repo "$spdx_repo" 2>&1)"
  check "malformed SPDX '$bad_spdx' triggers DOC003" \
    "$(grep -c '^package\.json:.*\[DOC003\] (BLOCKER)' <<<"$spdx_bad_out")" "1"
done

# Invalid repo exits 2
"$SCAN" --repo "$TMP/missing" >/dev/null 2>&1
check "missing repo exits 2" "$?" "2"

echo "$pass passed, $fail failed"
(( fail == 0 ))
