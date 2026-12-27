#!/usr/bin/env bash
# Tests for bin/dev-process, hooks/session-context.sh, and the process files' conformance to the
# contract's operation tables. Run: bash plugins/dev-team/tests/dev-process.test.sh
set -uo pipefail

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$PLUGIN/../.." && pwd)"
DP="$PLUGIN/bin/dev-process"
DEFAULT="$PLUGIN/context/dev-process.default.md"
HOOK="$PLUGIN/hooks/session-context.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unset DEV_TEAM_HOME XDG_CONFIG_HOME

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

empty_home="$TMP/empty-home"
machine_home="$TMP/machine-home"
repo="$TMP/repo"
bare="$TMP/bare"
mkdir -p "$empty_home" "$machine_home/.claude" "$repo/sub" "$bare"
printf -- '---\ntracker: github\n---\n' >"$machine_home/.claude/DEV_PROCESS.md"
cat >"$repo/DEV_PROCESS.md" <<'MD'
---
tracker: asana
host:  github
---

## Tracker: Asana

```markdown
## Context
```

## Code host: GitHub

host body
MD
git -C "$repo" init -q

# Resolution tiers.
check "repo tier via --repo" "$(HOME="$empty_home" "$DP" path --repo "$repo")" "$repo/DEV_PROCESS.md"
check "repo tier via CLAUDE_PROJECT_DIR" "$(HOME="$empty_home" CLAUDE_PROJECT_DIR="$repo" "$DP" path)" "$repo/DEV_PROCESS.md"
check "repo tier via git toplevel of the cwd" \
  "$(cd "$repo/sub" && HOME="$empty_home" CLAUDE_PROJECT_DIR='' "$DP" path)" "$(cd "$repo" && pwd -P)/DEV_PROCESS.md"
check "--repo wins over CLAUDE_PROJECT_DIR" \
  "$(HOME="$machine_home" CLAUDE_PROJECT_DIR="$repo" "$DP" path --repo "$bare")" "$machine_home/.claude/DEV_PROCESS.md"
check "machine tier" "$(HOME="$machine_home" "$DP" path --repo "$bare")" "$machine_home/.claude/DEV_PROCESS.md"
check "plugin default tier" "$(HOME="$empty_home" "$DP" path --repo "$bare")" "$DEFAULT"
linked="$TMP/linked"
mkdir -p "$linked" && printf -- '---\ntracker: secret-target\n---\n' >"$TMP/outside.md" && ln -s "$TMP/outside.md" "$linked/DEV_PROCESS.md"
check "a symlinked repo file is skipped" "$(HOME="$empty_home" "$DP" path --repo "$linked")" "$DEFAULT"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$linked" "$PLUGIN/hooks/session-context.sh" process </dev/null)"
check "the hook neither prints nor names a symlinked repo file" "$(grep -c -e secret-target -e "$linked" -e outside.md <<<"$out")" "0"

# Arguments: each misuse exits 1 with the usage lines.
usage_text="dev-process path [--repo <dir>]                                 the resolved file
dev-process show [<section>|--without <section>] [--repo <dir>]  the file, one \`## \` section ([a-z]+ prefix, exits 1 if absent), or minus one ([a-z0-9_-]+ word, exits 0)
dev-process get <key> [--repo <dir>]                            one frontmatter value
dev-process profile [--repo <dir>]                              resolved lifecycle profile (spike, mvp, or shipped)
dev-process gates [--repo <dir>]                                effective required gates (one per line, or NONE for spike)
dev-process models [--harness <name>] [--repo <dir>]            the resolved \`## Models\` section, or one harness
dev-process models-path [--repo <dir>]                          the file supplying \`## Models\`
dev-process model <harness> <role> [--repo <dir>]               model, effort, and backend for one role"
for argv in \
  "path --repo $TMP/missing" "path --repo=$repo" "path --bogus" "show --bogus" "get --bogus" \
  "path extra" "show tracker extra" "get tracker host" "get" "" "bogus" \
  "profile extra" "profile --harness claude-code" "profile --without models" \
  "gates extra" "gates --harness claude-code" "gates --without models" \
  "path --harness claude-code" "show --harness claude-code" "get tracker --harness claude-code" \
  "models-path --harness claude-code" "models-path extra" "models extra" "models --harness" \
  "models --bogus" "model" "model claude-code" "model claude-code low extra" \
  "model claude-code low --harness claude-code" \
  "path --without models" "get tracker --without models" "models-path --without models" \
  "models --without models" "model claude-code low --without models" \
  "show tracker --without models" "show --without" "show --without models extra"; do
  read -ra words <<<"$argv"
  err="$(HOME="$empty_home" "$DP" "${words[@]+"${words[@]}"}" 2>&1 >/dev/null)"
  check "'dev-process $argv' exits 1" "$?" "1"
  check "'dev-process $argv' prints the usage" "$err" "$usage_text"
done
err="$(HOME="$empty_home" "$DP" models --harness "" 2>&1 >/dev/null)"
check "empty --harness exits 1" "$?" "1"
check "empty --harness prints usage" "$err" "$usage_text"
err="$(HOME="$empty_home" "$DP" show --without "" 2>&1 >/dev/null)"
check "empty --without exits 1" "$?" "1"
check "empty --without prints usage" "$err" "$usage_text"
err="$(HOME="$empty_home" "$DP" model "" low 2>&1 >/dev/null)"
check "empty model harness exits 1" "$?" "1"
check "empty model harness prints usage" "$err" "$usage_text"
err="$(HOME="$empty_home" "$DP" model claude-code "" 2>&1 >/dev/null)"
check "empty model role exits 1" "$?" "1"
check "empty model role prints usage" "$err" "$usage_text"

# Sections.
fence='```'
check "show one section, fenced headings kept inside it" \
  "$(HOME="$empty_home" "$DP" show tracker --repo "$repo")" \
  "$(printf '## Tracker: Asana\n\n%smarkdown\n## Context\n%s\n' "$fence" "$fence")"
check "show matches the first word case-insensitively" \
  "$(HOME="$empty_home" "$DP" show CODE --repo "$repo")" "$(printf '## Code host: GitHub\n\nhost body')"
check "show without a section prints the file" \
  "$(HOME="$empty_home" "$DP" show --repo "$repo")" "$(cat "$repo/DEV_PROCESS.md")"
check "show the repository section of the default" \
  "$(HOME="$empty_home" "$DP" show repository --repo "$bare" | head -1)" "## Repository-specific constraints"

# Frontmatter.
check "get a key" "$(HOME="$empty_home" "$DP" get tracker --repo "$repo")" "asana"
check "get trims the value" "$(HOME="$empty_home" "$DP" get host --repo "$repo")" "github"
check "get from the default" "$(HOME="$empty_home" "$DP" get workspace --repo "$bare")" "branch-in-place"
bodykey="$TMP/bodykey"
mkdir -p "$bodykey" && printf -- '---\ntracker: none\n---\n\nextra: body\n' >"$bodykey/DEV_PROCESS.md"
HOME="$empty_home" "$DP" get extra --repo "$bodykey" >/dev/null 2>&1
check "get ignores a key after the frontmatter" "$?" "1"
nofm="$TMP/nofm"
mkdir -p "$nofm" && printf -- '# Title\n\ntracker: none\n\n---\n\nhost: body\n' >"$nofm/DEV_PROCESS.md"
HOME="$empty_home" "$DP" get tracker --repo "$nofm" >/dev/null 2>&1
check "get finds nothing without frontmatter" "$?" "1"
HOME="$empty_home" "$DP" get host --repo "$nofm" >/dev/null 2>&1
check "get does not treat a later rule as frontmatter" "$?" "1"

# Errors: exit 1 and one line on stderr.
err="$(HOME="$empty_home" "$DP" show bogus --repo "$repo" 2>&1 >/dev/null)"
check "unknown section exits 1" "$?" "1"
check "unknown section message" "$err" "dev-process: no section 'bogus' in $repo/DEV_PROCESS.md"
err="$(HOME="$empty_home" "$DP" get bogus --repo "$repo" 2>&1 >/dev/null)"
check "unknown key exits 1" "$?" "1"
check "unknown key message" "$err" "dev-process: no frontmatter key 'bogus' in $repo/DEV_PROCESS.md"

# Models resolution, inheritance, filtering, and role lookup.
models_home="$TMP/models-home"
models_repo="$TMP/models-repo"
fenced_models_repo="$TMP/fenced-models-repo"
mid_models_repo="$TMP/mid-models-repo"
mkdir -p "$models_home/.claude" "$models_repo" "$fenced_models_repo" "$mid_models_repo"
cat >"$models_home/.claude/DEV_PROCESS.md" <<'MD'
---
tracker: github
---

## Tracker: GitHub

## Models

### machine-h

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | machine-model | medium | |
| high | machine-high | | pi |
MD
cat >"$models_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Models

```markdown
### fake-harness

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | fake | | |
```

### Custom_H-2

| Role | Model | Effort | Backend |
| :---: | :---: | :---: | :---: |
| :--- | :---: | ---: | --- |
| low | repo-model | high | |
| medium | repo-med | | pi |
| short | two-col |
| blank | | | |
MD
cat >"$fenced_models_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Tracker: none

```markdown
## Models

### ignored

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | ignored | | |
```
MD
cat >"$mid_models_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Tracker: none

tracker body

## Models

### claude-code

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | haiku | | |

## Code host: none

host body

| leaked | bad-model | | |
MD
check "models-path falls back to machine tier when repo omits ## Models" \
  "$(HOME="$models_home" "$DP" models-path --repo "$repo")" "$models_home/.claude/DEV_PROCESS.md"
check "models-path falls back to default when repo and machine omit ## Models" \
  "$(HOME="$machine_home" "$DP" models-path --repo "$repo")" "$DEFAULT"
check "repo root DEV_PROCESS.md supplies its own ## Models" \
  "$(HOME="$empty_home" "$DP" models-path --repo "$REPO_ROOT")" "$REPO_ROOT/DEV_PROCESS.md"
check "models-path picks repo tier when it has unfenced ## Models" \
  "$(HOME="$models_home" "$DP" models-path --repo "$models_repo")" "$models_repo/DEV_PROCESS.md"
check "fenced ## Models in repo is ignored and falls back to machine tier" \
  "$(HOME="$models_home" "$DP" models-path --repo "$fenced_models_repo")" "$models_home/.claude/DEV_PROCESS.md"
out="$(HOME="$empty_home" "$DP" show --without models --repo "$mid_models_repo")"
check "show --without models removes mid-file ## Models" "$(grep -c -e '^## Models$' -e 'haiku' <<<"$out")" "0"
check "show --without models keeps sections after mid-file ## Models" "$(grep -c -e '^## Code host: none$' -e 'leaked' <<<"$out")" "2"
check "show --without models leaves file without ## Models byte-identical" \
  "$(HOME="$empty_home" "$DP" show --without models --repo "$repo")" "$(cat "$repo/DEV_PROCESS.md")"
check "mid-file models stops at next ## heading" \
  "$(HOME="$empty_home" "$DP" models --repo "$mid_models_repo" | grep -c -e '^## Code host: none$' -e 'leaked')" "0"
check "mid-file models --harness stops at next ## heading" \
  "$(HOME="$empty_home" "$DP" models --harness claude-code --repo "$mid_models_repo" | grep -c -e '^## Code host: none$' -e 'leaked')" "0"
HOME="$empty_home" "$DP" model claude-code leaked --repo "$mid_models_repo" >/dev/null 2>&1
check "mid-file model lookup does not read pipe table after next ## heading" "$?" "1"

# Relative --repo paths containing '=' must not be treated as awk variable assignments.
eq_dir="$TMP/eq-test"
mkdir -p "$eq_dir/found=1" "$eq_dir/a=b"
printf -- '---\ntracker: eq-tracker\n---\n\n## Tracker: eq\n\neq body\n' >"$eq_dir/found=1/DEV_PROCESS.md"
printf -- '---\ntracker: ab-tracker\n---\n\n## Tracker: ab\n\n## Models\n\n### eq-h\n\n| Role | Model | Effort | Backend |\n| --- | --- | --- | --- |\n| low | eq-model | | |\n' >"$eq_dir/a=b/DEV_PROCESS.md"
decoy_stdin=$'## Models\n\n### decoy\n\n| Role | Model | Effort | Backend |\n| --- | --- | --- | --- |\n| low | decoy-model | | |\n'
check "relative --repo with = works for get" \
  "$(cd "$eq_dir" && HOME="$empty_home" "$DP" get tracker --repo found=1)" "eq-tracker"
check "relative --repo with = works for show" \
  "$(cd "$eq_dir" && HOME="$empty_home" "$DP" show tracker --repo found=1)" "$(printf '## Tracker: eq\n\neq body')"
out="$(cd "$eq_dir" && HOME="$empty_home" "$DP" show --without models --repo a=b <<< "$decoy_stdin")"
check "relative --repo with = show --without models keeps tracker" "$(grep -c '^## Tracker: ab$' <<<"$out")" "1"
check "relative --repo with = show --without models strips models" "$(grep -c 'eq-model' <<<"$out")" "0"
check "relative --repo found=1 without ## Models does not inject found=1 in awk" \
  "$(cd "$eq_dir" && HOME="$models_home" "$DP" models-path --repo found=1 <<< "$decoy_stdin")" "$models_home/.claude/DEV_PROCESS.md"
out="$(cd "$eq_dir" && HOME="$models_home" "$DP" models --repo found=1 <<< "$decoy_stdin")"
check "relative --repo found=1 models prints machine harness" "$(grep -c '^### machine-h$' <<<"$out")" "1"
check "relative --repo found=1 models ignores stdin decoy" "$(grep -c 'decoy' <<<"$out")" "0"
(cd "$eq_dir" && HOME="$models_home" "$DP" model decoy low --repo found=1 <<<"$decoy_stdin" >/dev/null 2>&1)
check "relative --repo found=1 model ignores stdin decoy" "$?" "1"
check "relative --repo a=b works for models-path" \
  "$(cd "$eq_dir" && HOME="$models_home" "$DP" models-path --repo a=b <<< "$decoy_stdin")" "a=b/DEV_PROCESS.md"
out="$(cd "$eq_dir" && HOME="$models_home" "$DP" models --repo a=b <<< "$decoy_stdin")"
check "relative --repo a=b models prints repo harness" "$(grep -c '^### eq-h$' <<<"$out")" "1"
check "relative --repo a=b models ignores stdin decoy" "$(grep -c 'decoy' <<<"$out")" "0"
check "relative --repo a=b works for model" \
  "$(cd "$eq_dir" && HOME="$models_home" "$DP" model eq-h low --repo a=b <<< "$decoy_stdin")" \
  "$(printf 'model=eq-model\neffort=\nbackend=eq-h')"

# Headings with suffix chars (Models2, Models-legacy) do not match models, while show keeps prefix match.
suffix_repo="$TMP/suffix-repo"
mkdir -p "$suffix_repo"
cat >"$suffix_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Models2

suffix digits body

## Models-legacy

suffix hyphen body

## Repository-specific constraints

repo constraints body
MD
check "models-path ignores ## Models2 and ## Models-legacy" \
  "$(HOME="$models_home" "$DP" models-path --repo "$suffix_repo")" "$models_home/.claude/DEV_PROCESS.md"
out="$(HOME="$models_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$suffix_repo" "$HOOK" process </dev/null)"
check "process hook keeps ## Models2 and ## Models-legacy" \
  "$(grep -c -e '^## Models2$' -e '^## Models-legacy$' <<<"$out")" "2"
check "show repository still matches ## Repository-specific constraints" \
  "$(HOME="$empty_home" "$DP" show repository --repo "$suffix_repo" | head -1)" "## Repository-specific constraints"

# Tilde fences, 4-backtick fences wrapping 3-backtick blocks, and fenced ## Models before unfenced ## Models.
tilde_repo="$TMP/tilde-repo"
quad_repo="$TMP/quad-repo"
preceded_repo="$TMP/preceded-repo"
mkdir -p "$tilde_repo" "$quad_repo" "$preceded_repo"
cat >"$tilde_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Tracker: none

~~~markdown
## Models

### tilde-ignored

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | tilde-model | | |
~~~
MD
cat >"$quad_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Tracker: none

````markdown
```markdown
## Models
```
## Models

### quad-ignored

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | quad-model | | |
````
MD
cat >"$preceded_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Tracker: none

~~~markdown
## Models

### fake
~~~

## Models

### real

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | real-model | | |
MD
check "tilde-fenced ## Models ignored by models-path" \
  "$(HOME="$models_home" "$DP" models-path --repo "$tilde_repo")" "$models_home/.claude/DEV_PROCESS.md"
check "tilde-fenced ## Models ignored by models" \
  "$(HOME="$models_home" "$DP" models --repo "$tilde_repo" | grep -c 'tilde-ignored')" "0"
HOME="$models_home" "$DP" model tilde-ignored low --repo "$tilde_repo" >/dev/null 2>&1
check "tilde-fenced ## Models ignored by model" "$?" "1"
check "tilde-fenced ## Models preserved by process hook" \
  "$(HOME="$models_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$tilde_repo" "$HOOK" process </dev/null | grep -c '^### tilde-ignored$')" "1"
check "4-backtick fence wrapping 3-backtick ignores ## Models in models-path" \
  "$(HOME="$models_home" "$DP" models-path --repo "$quad_repo")" "$models_home/.claude/DEV_PROCESS.md"
check "4-backtick fence wrapping 3-backtick ignored by models" \
  "$(HOME="$models_home" "$DP" models --repo "$quad_repo" | grep -c 'quad-ignored')" "0"
HOME="$models_home" "$DP" model quad-ignored low --repo "$quad_repo" >/dev/null 2>&1
check "4-backtick fence wrapping 3-backtick ignored by model" "$?" "1"
check "4-backtick fence wrapping 3-backtick preserved by process hook" \
  "$(HOME="$models_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$quad_repo" "$HOOK" process </dev/null | grep -c '^### quad-ignored$')" "1"
out="$(HOME="$empty_home" "$DP" models --repo "$preceded_repo")"
check "models prints unfenced ## Models appearing after fenced one" "$(grep -c '^### real$' <<<"$out")" "1"
check "models omits fenced ## Models appearing before unfenced one" "$(grep -c '### fake' <<<"$out")" "0"

# Fence edge cases, CRLF normalization, fenced pipe rows, trailing spaces, and duplicate roles.
parser_dir="$TMP/parser-cases"
mkdir -p "$parser_dir/inline-span" "$parser_dir/tilde-in-bt" "$parser_dir/info-close" "$parser_dir/indented-fence" "$parser_dir/crlf" "$parser_dir/role-edge" "$parser_dir/tilde-bt-info" "$parser_dir/models2-then-real" "$parser_dir/three-space-fence"
cat >"$parser_dir/inline-span/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

```code``` starts a line.

## Models

### span-h

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | span-model | | |
MD
cat >"$parser_dir/tilde-in-bt/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

```markdown
~~~
## Models
```
MD
cat >"$parser_dir/info-close/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

```markdown
```not-closing
## Models
```
MD
cat >"$parser_dir/indented-fence/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

    ```
## Models

### ind-h

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | ind-model | | |
MD
printf -- '---\r\ntracker: crlf\r\n---\r\n\r\n## Tracker: crlf\r\n\r\n%smarkdown\r\ninside\r\n%s\r\n\r\n## Models\r\n\r\n### crlf-h   \r\n\r\n| Role | Model | Effort | Backend |\r\n| --- | --- | --- | --- |\r\n| low | crlf-model | high | pi |\r\n' "$fence" "$fence" >"$parser_dir/crlf/DEV_PROCESS.md"
printf -- '---\ntracker: none\n---\n\n## Models\n\n### edge-h   \n\n| Role | Model | Effort | Backend |\n| --- | --- | --- | --- |\n| solo\n%smarkdown\n| low | fenced-model | | |\n%s\n| low | first-model | low | |\n| low | second-model | high | pi |\n' "$fence" "$fence" >"$parser_dir/role-edge/DEV_PROCESS.md"
printf -- '---\ntracker: none\n---\n\n~~~%sinfo%s\n## Models\n### fake\n| Role | Model | Effort | Backend |\n| --- | --- | --- | --- |\n| low | fake-m | | |\n~~~\n' "\`" "\`" >"$parser_dir/tilde-bt-info/DEV_PROCESS.md"
cat >"$parser_dir/models2-then-real/DEV_PROCESS.md" <<'MD'
---
tracker: none
---

## Models2

### fake-h

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | fake-m | | |

## Models

### real-h

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| low | real-m | | |
MD
printf -- '---\ntracker: none\n---\n\n   %smd\nfake\n%s\n\n## Models\n\n### ts-h\n\n| Role | Model | Effort | Backend |\n| --- | --- | --- | --- |\n| low | ts-m | | |\n' "$fence" "$fence" >"$parser_dir/three-space-fence/DEV_PROCESS.md"
check "inline backtick span starting a line does not open a fence for models-path" \
  "$(HOME="$models_home" "$DP" models-path --repo "$parser_dir/inline-span")" "$parser_dir/inline-span/DEV_PROCESS.md"
check "inline backtick span starting a line allows model lookup" \
  "$(HOME="$models_home" "$DP" model span-h low --repo "$parser_dir/inline-span")" \
  "$(printf 'model=span-model\neffort=\nbackend=span-h')"
check "tilde line inside backtick fence does not close fence" \
  "$(HOME="$models_home" "$DP" models-path --repo "$parser_dir/tilde-in-bt")" "$models_home/.claude/DEV_PROCESS.md"
check "tilde opening fence allows backtick in info string" \
  "$(HOME="$models_home" "$DP" models-path --repo "$parser_dir/tilde-bt-info")" "$models_home/.claude/DEV_PROCESS.md"
check "backtick line with info string does not close fence" \
  "$(HOME="$models_home" "$DP" models-path --repo "$parser_dir/info-close")" "$models_home/.claude/DEV_PROCESS.md"
check "3-space-indented opening fence closes before ## Models" \
  "$(HOME="$models_home" "$DP" models-path --repo "$parser_dir/three-space-fence")" "$parser_dir/three-space-fence/DEV_PROCESS.md"
check "4-space-indented backticks do not open a fence" \
  "$(HOME="$models_home" "$DP" models-path --repo "$parser_dir/indented-fence")" "$parser_dir/indented-fence/DEV_PROCESS.md"
HOME="$empty_home" "$DP" models --harness fake-h --repo "$parser_dir/models2-then-real" >/dev/null 2>&1
check "models --harness ignores ## Models2 preceding real ## Models" "$?" "1"
check "CRLF models-path closes fenced block before ## Models" \
  "$(HOME="$models_home" "$DP" models-path --repo "$parser_dir/crlf")" "$parser_dir/crlf/DEV_PROCESS.md"
check "CRLF get trims CR from frontmatter value" \
  "$(HOME="$empty_home" "$DP" get tracker --repo "$parser_dir/crlf")" "crlf"
crlf_out="$(HOME="$empty_home" "$DP" show --without models --repo "$parser_dir/crlf")"
check "CRLF show --without models strips ## Models" "$(grep -c -e '^## Models' -e 'crlf-model' <<<"$crlf_out")" "0"
check "CRLF show --without models emits zero CR bytes" "$(printf '%s' "$crlf_out" | LC_ALL=C tr -cd '\r' | wc -c | tr -d ' ')" "0"
check "CRLF models --harness returns heading without CR" \
  "$(HOME="$empty_home" "$DP" models --harness crlf-h --repo "$parser_dir/crlf" | head -1)" "### crlf-h   "
check "CRLF model returns clean values without CR" \
  "$(HOME="$empty_home" "$DP" model crlf-h low --repo "$parser_dir/crlf")" \
  "$(printf 'model=crlf-model\neffort=high\nbackend=pi')"
check "model ignores fenced pipe row, matches trailing spaces, and returns first duplicate role" \
  "$(HOME="$empty_home" "$DP" model edge-h low --repo "$parser_dir/role-edge")" \
  "$(printf 'model=first-model\neffort=low\nbackend=edge-h')"
err="$(HOME="$empty_home" "$DP" model edge-h solo --repo "$parser_dir/role-edge" 2>&1 >/dev/null)"
check "model ignores single-column pipe line" "$?" "1"
check "model single-column pipe line message" "$err" "dev-process: no role 'solo' for harness 'edge-h' in $parser_dir/role-edge/DEV_PROCESS.md"
check "machine tier model lookup returns machine-model and machine-high rows" \
  "$(HOME="$models_home" "$DP" model machine-h low --repo "$bare")|$(HOME="$models_home" "$DP" model machine-h high --repo "$bare")" \
  "$(printf 'model=machine-model\neffort=medium\nbackend=machine-h|model=machine-high\neffort=\nbackend=pi')"
linked_models="$TMP/linked-models"
mkdir -p "$linked_models"
cp "$models_repo/DEV_PROCESS.md" "$TMP/outside-models.md"
ln -s "$TMP/outside-models.md" "$linked_models/DEV_PROCESS.md"
check "symlinked repo DEV_PROCESS.md is ignored for models-path" \
  "$(HOME="$models_home" "$DP" models-path --repo "$linked_models")" "$models_home/.claude/DEV_PROCESS.md"
out="$(HOME="$models_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$linked_models" "$HOOK" models --harness machine-h </dev/null)"
check "models hook ignores symlinked repo file" "$(grep -c -e repo-model -e "$linked_models" -e outside-models.md <<<"$out")" "0"

err="$(HOME="$models_home" "$DP" models --harness machine-h --repo "$models_repo" 2>&1 >/dev/null)"
check "repo ## Models wins whole without merging machine harnesses" "$?" "1"
check "missing harness error names repo file" "$err" "dev-process: no harness 'machine-h' in '## Models' of $models_repo/DEV_PROCESS.md"
err="$(HOME="$models_home" "$DP" models --harness fake-harness --repo "$models_repo" 2>&1 >/dev/null)"
check "fenced ### harness is ignored" "$?" "1"
check "fenced harness error message" "$err" "dev-process: no harness 'fake-harness' in '## Models' of $models_repo/DEV_PROCESS.md"

check "models --harness filters case-insensitively and handles hyphen/underscore/digit" \
  "$(HOME="$models_home" "$DP" models --harness custom_h-2 --repo "$models_repo" | head -1)" "### Custom_H-2"
check "models without --harness prints full ## Models section" \
  "$(HOME="$models_home" "$DP" models --repo "$bare" | grep -c '^### machine-h$')" "1"
check "model prints trimmed model, effort, and lowercased default backend" \
  "$(HOME="$models_home" "$DP" model CUSTOM_H-2 LOW --repo "$models_repo")" \
  "$(printf 'model=repo-model\neffort=high\nbackend=custom_h-2')"
check "model preserves explicit backend and leaves blank effort empty" \
  "$(HOME="$models_home" "$DP" model custom_h-2 medium --repo "$models_repo")" \
  "$(printf 'model=repo-med\neffort=\nbackend=pi')"
check "model handles 2-column row with blank effort and default backend" \
  "$(HOME="$models_home" "$DP" model custom_h-2 short --repo "$models_repo")" \
  "$(printf 'model=two-col\neffort=\nbackend=custom_h-2')"
err="$(HOME="$models_home" "$DP" model bogus low --repo "$models_repo" 2>&1 >/dev/null)"
check "model missing harness exits 1" "$?" "1"
check "model missing harness message" "$err" "dev-process: no harness 'bogus' in '## Models' of $models_repo/DEV_PROCESS.md"
err="$(HOME="$models_home" "$DP" model custom_h-2 role --repo "$models_repo" 2>&1 >/dev/null)"
check "model header row is not matched as a role" "$?" "1"
check "model missing role message" "$err" "dev-process: no role 'role' for harness 'custom_h-2' in $models_repo/DEV_PROCESS.md"
err="$(HOME="$models_home" "$DP" model custom_h-2 :---: --repo "$models_repo" 2>&1 >/dev/null)"
check "model separator row is not matched as a role" "$?" "1"
check "model separator row missing message" "$err" "dev-process: no role ':---:' for harness 'custom_h-2' in $models_repo/DEV_PROCESS.md"
err="$(HOME="$models_home" "$DP" model custom_h-2 :--- --repo "$models_repo" 2>&1 >/dev/null)"
check "model left-aligned separator row is not matched as a role" "$?" "1"
check "model left-aligned separator row missing message" "$err" "dev-process: no role ':---' for harness 'custom_h-2' in $models_repo/DEV_PROCESS.md"
err="$(HOME="$models_home" "$DP" model custom_h-2 blank --repo "$models_repo" 2>&1 >/dev/null)"
check "model empty cell exits 1" "$?" "1"
check "model empty cell message" "$err" "dev-process: empty model for harness 'custom_h-2' role 'blank' in $models_repo/DEV_PROCESS.md"

nomodels_plugin="$TMP/nomodels-plugin"
mkdir -p "$nomodels_plugin/bin" "$nomodels_plugin/context" "$nomodels_plugin/hooks"
cp "$DP" "$nomodels_plugin/bin/dev-process"
cp "$PLUGIN/hooks/_config-home.sh" "$nomodels_plugin/hooks/_config-home.sh"
chmod +x "$nomodels_plugin/bin/dev-process"
printf -- '---\ntracker: none\n---\n\n## Tracker: none\n' >"$nomodels_plugin/context/dev-process.default.md"
err="$(HOME="$empty_home" "$nomodels_plugin/bin/dev-process" models-path --repo "$bare" 2>&1 >/dev/null)"
check "models-path exits 1 when no tier has ## Models" "$?" "1"
check "models-path missing message" "$err" "dev-process: no '## Models' section found in any DEV_PROCESS.md tier"
err="$(HOME="$empty_home" "$nomodels_plugin/bin/dev-process" models --repo "$bare" 2>&1 >/dev/null)"
check "models exits 1 when no tier has ## Models" "$?" "1"
check "models missing message" "$err" "dev-process: no '## Models' section found in any DEV_PROCESS.md tier"

# Hook: each block under the context limit, the plugin root expanded, exit 0 when resolution fails.
# The root is padded to a fixed 120 characters so the limit checks do not depend on the temp dir.
long_root="$TMP/$(printf '%*s' $((119 - ${#TMP})) '' | tr ' ' a)"
check "long plugin root is 120 characters" "${#long_root}" "120"
ln -s "$PLUGIN" "$long_root"
out="$(CLAUDE_PLUGIN_ROOT="$long_root" "$HOOK" policy </dev/null)"
check "policy block header" "$(head -1 <<<"$out")" "# Harness policy (dev-team plugin)"
check "policy block is inlined under a long plugin root" "$(grep -c '^Not inlined' <<<"$out")" "0"
check "policy block keeps headroom under a long plugin root" "$(( ${#out} <= 9500 ))" "1"
check "policy block expands the plugin root" "$(grep -c 'CLAUDE_PLUGIN_ROOT' <<<"$out")" "0"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$repo" "$HOOK" process </dev/null)"
check "process block names the resolved file" "$(head -1 <<<"$out")" "# Development process (resolved from $repo/DEV_PROCESS.md)"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR='' "$HOOK" process <<<"{\"cwd\":\"$repo\"}")"
check "process block header follows the stdin cwd" "$(head -1 <<<"$out")" "# Development process (resolved from $repo/DEV_PROCESS.md)"
check "process block emits profile and gates header line" "$(sed -n '2p' <<<"$out")" \
  "Profile: shipped | Gates: pr-reviewer, code-health, oss-reviewer, security-review, readme-writer"
check "process block body follows the stdin cwd" "$(tail -n +4 <<<"$out")" "$(cat "$repo/DEV_PROCESS.md")"
check "default process block is inlined and expanded" \
  "$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$long_root" CLAUDE_PROJECT_DIR="$bare" "$HOOK" process </dev/null | grep -c -e '^Not inlined' -e 'CLAUDE_PLUGIN_ROOT')" "0"
big="$TMP/big dir"
mkdir -p "$big" && { printf -- '---\ntracker: none\n---\n'; head -c 12000 /dev/zero | tr '\0' x; } >"$big/DEV_PROCESS.md"
out="$(CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$big" "$HOOK" process </dev/null)"
check "oversized process file is replaced by a pointer" "$(grep -c '^Not inlined: .* Read it with `.*/bin/dev-process show' <<<"$out")" "1"
check "the pointer fits the limit" "$(( ${#out} <= 10000 ))" "1"
check "the pointer quotes the repo path" "$(grep -cF -- "--repo $(printf '%q' "$big")\`" <<<"$out")" "1"
spaced_root="$TMP/plugin root"
ln -s "$PLUGIN" "$spaced_root"
out="$(CLAUDE_PLUGIN_ROOT="$spaced_root" CLAUDE_PROJECT_DIR="$big" "$HOOK" process </dev/null)"
check "the pointer quotes the plugin root" "$(grep -cF -- "$(printf '%q' "$spaced_root")/bin/dev-process show" <<<"$out")" "1"
broken="$TMP/broken"
mkdir -p "$broken/bin"
printf '#!/bin/sh\necho boom >&2\nexit 1\n' >"$broken/bin/dev-process"
chmod +x "$broken/bin/dev-process"
out="$(CLAUDE_PLUGIN_ROOT="$broken" CLAUDE_PROJECT_DIR="$repo" "$HOOK" process </dev/null)"
check "hook exits 0 when resolution fails" "$?" "0"
check "hook reports a resolution failure in one line" "$out" "# Development process: resolution failed (boom); ask the user which process applies."
out="$(CLAUDE_PLUGIN_ROOT="$broken" "$HOOK" policy </dev/null)"
check "hook exits 0 when the policy is missing" "$?" "0"
check "hook reports a missing policy in one line" "$out" "# Harness policy (dev-team plugin): not found at $broken/context/policy.md."

# Hook: process strips ## Models while keeping other sections and fenced headings; models filters to active harness.
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$mid_models_repo" "$HOOK" process </dev/null)"
check "process strips mid-file ## Models section" "$(grep -c -e '^## Models' -e 'haiku' <<<"$out")" "0"
check "process keeps sections around stripped ## Models" "$(grep -c -e '^## Tracker: none$' -e '^## Code host: none$' <<<"$out")" "2"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$fenced_models_repo" "$HOOK" process </dev/null)"
check "process preserves fenced ## Models inside another section" "$(grep -c '^## Models$' <<<"$out")" "1"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$bare" "$HOOK" process </dev/null)"
check "default process block strips ## Models" "$(grep -c -e '^## Models$' -e 'flash_lite' <<<"$out")" "0"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$long_root" CLAUDE_PROJECT_DIR="$bare" "$HOOK" models --harness claude-code </dev/null)"
check "models block header names active harness and default file" \
  "$(head -1 <<<"$out")" "# Model routing (active harness: claude-code, resolved from $long_root/context/dev-process.default.md)"
check "models block includes stay-in-harness rule" \
  "$(grep -cF "Stay strictly inside \`claude-code\`; only invoke another harness when a row's \`Backend\` explicitly names it." <<<"$out")" "1"
check "models block filters out other harnesses" "$(grep -c -e '### antigravity' -e '### pi' -e '### codex' -e 'flash_lite' <<<"$out")" "0"
check "models block is inlined under a long plugin root" "$(grep -c '^Not inlined' <<<"$out")" "0"
out="$(HOME="$models_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR='' "$HOOK" models --harness machine-h <<<"{\"cwd\":\"$repo\"}")"
check "models block follows stdin cwd" "$(head -1 <<<"$out")" "# Model routing (active harness: machine-h, resolved from $models_home/.claude/DEV_PROCESS.md)"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$bare" "$HOOK" models </dev/null)"
check "models block without --harness prints full section" \
  "$(head -1 <<<"$out"):$(grep -c -e '^### claude-code$' -e '^### antigravity$' -e '^### pi$' -e '^### codex$' <<<"$out")" \
  "# Model routing (resolved from $DEFAULT):4"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$bare" "$HOOK" models --harness missing </dev/null)"
check "models hook exits 0 when harness is missing" "$?" "0"
check "models hook reports missing harness in one line" \
  "$(grep -c '^# Model routing: resolution failed ' <<<"$out")" "1"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$bare" "$HOOK" models --harness </dev/null)"
check "models hook exits 0 on invalid args" "$?" "0"
check "models hook reports invalid args in one line" \
  "$out" "# Model routing: invalid arguments; expected 'models [--harness <name>]'."
big_models="$TMP/big models"
mkdir -p "$big_models"
{ printf -- '---\ntracker: none\n---\n\n## Models\n\n### huge\n\n'; head -c 12000 /dev/zero | tr '\0' y; } >"$big_models/DEV_PROCESS.md"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$spaced_root" CLAUDE_PROJECT_DIR="$big_models" "$HOOK" models --harness huge </dev/null)"
check "oversized models section is replaced by a pointer" \
  "$(grep -c '^Not inlined: .* Read it with `.*models --harness huge' <<<"$out")" "1"
check "oversized models pointer quotes plugin root and repo" \
  "$(grep -cF -- "$(printf '%q' "$spaced_root")/bin/dev-process models --harness huge --repo $(printf '%q' "$big_models")\`" <<<"$out")" "1"
check "oversized models pointer fits the limit" "$(( ${#out} <= 10000 ))" "1"
out="$(CLAUDE_PLUGIN_ROOT="$broken" CLAUDE_PROJECT_DIR="$repo" "$HOOK" models --harness claude-code </dev/null)"
check "models hook exits 0 when dev-process fails" "$?" "0"
check "models hook reports broken dev-process in one line" \
  "$out" "# Model routing: resolution failed (boom); check the active harness table in DEV_PROCESS.md."
check "Claude hooks.json wires 3 SessionStart entries including models --harness claude-code" \
  "$(jq -r '.hooks.SessionStart[0].hooks | "\(length):\(.[2].command)"' "$PLUGIN/hooks/hooks.json")" \
  "3:\"\${CLAUDE_PLUGIN_ROOT}/hooks/session-context.sh\" models --harness claude-code"

# Default and repo-root ## Models conformance across canonical roles and harnesses.
expected_models="claude-code:orchestrator=fable,,claude-code
claude-code:trivial=haiku,,claude-code
claude-code:low=haiku,,claude-code
claude-code:medium=sonnet,,claude-code
claude-code:high=opus,,claude-code
claude-code:standard-gates=sonnet,,claude-code
claude-code:top-gates=opus,,claude-code
claude-code:cold-reader=fable,high,claude-code
antigravity:orchestrator=inherit,,antigravity
antigravity:trivial=flash_lite,,antigravity
antigravity:low=flash,,antigravity
antigravity:medium=pro,,antigravity
antigravity:high=inherit,,antigravity
antigravity:standard-gates=pro,,antigravity
antigravity:top-gates=inherit,,antigravity
antigravity:cold-reader=inherit,,antigravity
pi:orchestrator=inherit,,pi
pi:trivial=inherit,low,pi
pi:low=inherit,low,pi
pi:medium=inherit,medium,pi
pi:high=inherit,high,pi
pi:standard-gates=inherit,medium,pi
pi:top-gates=inherit,high,pi
pi:cold-reader=inherit,high,pi
codex:orchestrator=inherit,,codex
codex:trivial=inherit,low,codex
codex:low=inherit,low,codex
codex:medium=inherit,medium,codex
codex:high=inherit,high,codex
codex:standard-gates=inherit,medium,codex
codex:top-gates=inherit,high,codex
codex:cold-reader=inherit,high,codex"
while IFS= read -r spec; do
  h="${spec%%:*}"
  rest="${spec#*:}"
  r="${rest%%=*}"
  vals="${rest#*=}"
  IFS=, read -r exp_m exp_e exp_b <<<"$vals"
  expected="$(printf 'model=%s\neffort=%s\nbackend=%s' "$exp_m" "$exp_e" "$exp_b")"
  check "default model for $h/$r" "$(HOME="$empty_home" "$DP" model "$h" "$r" --repo "$bare")" "$expected"
  check "repo root model for $h/$r" "$(HOME="$empty_home" "$DP" model "$h" "$r" --repo "$REPO_ROOT")" "$expected"
done <<<"$expected_models"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$long_root" CLAUDE_PROJECT_DIR="$REPO_ROOT" "$HOOK" process </dev/null)"
check "repo root process block is inlined under a long plugin root" "$(grep -c '^Not inlined' <<<"$out")" "0"
check "repo root process block strips ## Models" "$(grep -c -e '^## Models$' -e '### codex' <<<"$out")" "0"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$long_root" CLAUDE_PROJECT_DIR="$REPO_ROOT" "$HOOK" models --harness codex </dev/null)"
check "repo root codex models block is inlined under a long plugin root" "$(grep -c '^Not inlined' <<<"$out")" "0"
check "repo root codex models block selects only codex" \
  "$(grep -c '^### codex$' <<<"$out"):$(grep -c -e '^### claude-code$' -e '^### antigravity$' -e '^### pi$' <<<"$out")" "1:0"

# Every process file fits the hook limit, carries every Tracker, Code host, Experiment, and
# Workspace operation of the contract (an Experiment section reading `Not allowed.` is exempt), and
# forbids every action the contract's Forbidden row lists.
operations() { awk -v want="$1" '/^## /{on = ($2 == want)} on && /^\| [^-]/ && !/^\| Operation /' "$PLUGIN/context/dev-process-contract.md" | cut -d'|' -f2 | sed 's/^ *//; s/ *$//'; }
forbidden_keywords=(onto "force or delete" "anyone but" "commenting on" approving ledger "outside the workspace")
for keyword in "${forbidden_keywords[@]}"; do
  check "the contract's Forbidden row names '$keyword'" "$(grep '^| Forbidden actions |' "$PLUGIN/context/dev-process-contract.md" | grep -c "$keyword")" "1"
done
for file in "$DEFAULT" "$REPO_ROOT/DEV_PROCESS.md" "$REPO_ROOT"/docs/examples/DEV_PROCESS.*.md; do
  mkdir -p "$TMP/conf" && cp "$file" "$TMP/conf/DEV_PROCESS.md"
  forbidden="$("$DP" show forbidden --repo "$TMP/conf")"
  for keyword in "${forbidden_keywords[@]}"; do
    check "${file#"$REPO_ROOT"/} forbids '$keyword'" "$(grep -c "$keyword" <<<"$forbidden" | grep -c '^[1-9]')" "1"
  done
done
for file in "$DEFAULT" "$PLUGIN/templates/DEV_PROCESS.md" "$REPO_ROOT/DEV_PROCESS.md" "$REPO_ROOT"/docs/examples/DEV_PROCESS.*.md; do
  mkdir -p "$TMP/conf" && cp "$file" "$TMP/conf/DEV_PROCESS.md"
  check "${file#"$REPO_ROOT"/} is inlined by the hook" \
    "$(CLAUDE_PLUGIN_ROOT="$long_root" CLAUDE_PROJECT_DIR="$TMP/conf" "$HOOK" process </dev/null | grep -c '^Not inlined')" "0"
  for word in Tracker Code Experiment Workspace; do
    body="$("$DP" show "$word" --repo "$TMP/conf")"
    if [[ "$word" == Experiment ]] && grep -qx 'Not allowed.' <<<"$body"; then
      check "${file#"$REPO_ROOT"/} Experiment section is the single line Not allowed." \
        "$(tail -n +2 <<<"$body" | grep -c .)" "1"
      continue
    fi
    while IFS= read -r op; do
      check "${file#"$REPO_ROOT"/} has '$op' under $word" "$(grep -cF "| $op |" <<<"$body")" "1"
    done < <(operations "$word")
  done
done
# Headroom under the hook's 10,000-character limit, so a lesson or a filled-in `<...>` value does not
# turn an inlined file into a pointer. Characters, not bytes: the hook measures with ${#out}.
for file in "$PLUGIN/context/policy.md" "$DEFAULT" "$PLUGIN/templates/DEV_PROCESS.md" "$REPO_ROOT/DEV_PROCESS.md" "$REPO_ROOT"/docs/examples/DEV_PROCESS.*.md; do
  check "${file#"$REPO_ROOT"/} stays under 9,500 characters" "$(( $(LC_ALL=C.UTF-8 wc -m <"$file") <= 9500 ))" "1"
done
for file in "$DEFAULT" "$PLUGIN/templates/DEV_PROCESS.md" "$REPO_ROOT/DEV_PROCESS.md" "$REPO_ROOT"/docs/examples/DEV_PROCESS.*.md; do
  merge_row="$(grep '^| Merge |' "$file")"
  check "${file#"$REPO_ROOT"/} Merge row requires gate-ledger check and CI status" \
    "$(grep -F 'gate-ledger check' <<<"$merge_row" | grep -cF 'CI status')" "1"
done
check "the default's Merge row does not claim the hook checks CI" \
  "$(grep '^| Merge |' "$DEFAULT" | grep -cF 'refuses it otherwise')" "0"

# Generic global config path precedence: DEV_TEAM_HOME, else XDG_CONFIG_HOME/dev-team, else ~/.config/dev-team, then legacy ~/.claude/.
write_proc() {
  local dir="$1" tracker="$2" harness="$3" model="$4" effort="$5" backend="${6:-}"
  mkdir -p "$dir"
  printf -- '---\ntracker: %s\n---\n\n## Tracker: %s\n\n## Models\n\n### %s\n\n| Role | Model | Effort | Backend |\n| --- | --- | --- | --- |\n| low | %s | %s | %s |\n' \
    "$tracker" "$tracker" "$harness" "$model" "$effort" "$backend" >"$dir/DEV_PROCESS.md"
}
gen_home="$TMP/gen-home"
gen_xdg="$TMP/gen-xdg"
gen_dth="$TMP/gen-dth"
gen_dth_empty="$TMP/gen-dth-empty"
mkdir -p "$gen_dth_empty"
write_proc "$gen_home/.claude" legacy legacy-h legacy-m low
write_proc "$gen_home/.config/dev-team" xdg-default xdg-def-h xdg-def-m medium
write_proc "$gen_xdg/dev-team" xdg-custom xdg-cust-h xdg-cust-m high
write_proc "$gen_dth" dth dth-h dth-m "" pi

check "default ~/.config/dev-team/ wins over legacy ~/.claude/" \
  "$(HOME="$gen_home" "$DP" path --repo "$bare")" "$gen_home/.config/dev-team/DEV_PROCESS.md"
check "get reads default ~/.config/dev-team/" \
  "$(HOME="$gen_home" "$DP" get tracker --repo "$bare")" "xdg-default"
check "show reads default ~/.config/dev-team/" \
  "$(HOME="$gen_home" "$DP" show tracker --repo "$bare")" "## Tracker: xdg-default"
check "models-path reads default ~/.config/dev-team/" \
  "$(HOME="$gen_home" "$DP" models-path --repo "$bare")" "$gen_home/.config/dev-team/DEV_PROCESS.md"
check "models reads default ~/.config/dev-team/" \
  "$(HOME="$gen_home" "$DP" models --harness xdg-def-h --repo "$bare" | head -1)" "### xdg-def-h"
check "model reads default ~/.config/dev-team/" \
  "$(HOME="$gen_home" "$DP" model xdg-def-h low --repo "$bare")" \
  "$(printf 'model=xdg-def-m\neffort=medium\nbackend=xdg-def-h')"

check "XDG_CONFIG_HOME overrides default ~/.config/dev-team/" \
  "$(HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" "$DP" path --repo "$bare")" "$gen_xdg/dev-team/DEV_PROCESS.md"
check "XDG_CONFIG_HOME supplies models-path and model" \
  "$(HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" "$DP" models-path --repo "$bare")|$(HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" "$DP" model xdg-cust-h low --repo "$bare" | head -1)" \
  "$gen_xdg/dev-team/DEV_PROCESS.md|model=xdg-cust-m"
check "empty XDG_CONFIG_HOME falls back to ~/.config/dev-team/" \
  "$(HOME="$gen_home" XDG_CONFIG_HOME="" "$DP" path --repo "$bare")" "$gen_home/.config/dev-team/DEV_PROCESS.md"

check "DEV_TEAM_HOME overrides XDG_CONFIG_HOME and legacy ~/.claude/" \
  "$(HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" DEV_TEAM_HOME="$gen_dth" "$DP" path --repo "$bare")" "$gen_dth/DEV_PROCESS.md"
check "DEV_TEAM_HOME supplies get, show, models-path, models, and model" \
  "$(HOME="$gen_home" DEV_TEAM_HOME="$gen_dth" "$DP" get tracker --repo "$bare")|$(HOME="$gen_home" DEV_TEAM_HOME="$gen_dth" "$DP" show tracker --repo "$bare")|$(HOME="$gen_home" DEV_TEAM_HOME="$gen_dth" "$DP" models-path --repo "$bare")|$(HOME="$gen_home" DEV_TEAM_HOME="$gen_dth" "$DP" models --harness dth-h --repo "$bare" | head -1)|$(HOME="$gen_home" DEV_TEAM_HOME="$gen_dth" "$DP" model dth-h low --repo "$bare" | tr '\n' ',')" \
  "dth|## Tracker: dth|$gen_dth/DEV_PROCESS.md|### dth-h|model=dth-m,effort=,backend=pi,"
check "DEV_TEAM_HOME isolates path from legacy ~/.claude/" \
  "$(HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" DEV_TEAM_HOME="$gen_dth_empty" "$DP" path --repo "$bare")" "$DEFAULT"
check "DEV_TEAM_HOME isolates models-path from legacy ~/.claude/" \
  "$(HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" DEV_TEAM_HOME="$gen_dth_empty" "$DP" models-path --repo "$bare")" "$DEFAULT"
check "empty DEV_TEAM_HOME falls through to XDG_CONFIG_HOME" \
  "$(HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" DEV_TEAM_HOME="" "$DP" path --repo "$bare")" "$gen_xdg/dev-team/DEV_PROCESS.md"

gen_nomodels_home="$TMP/gen-nomodels-home"
mkdir -p "$gen_nomodels_home/.config/dev-team" "$gen_nomodels_home/.claude"
printf -- '---\ntracker: generic-only\n---\n\n## Tracker: generic\n' >"$gen_nomodels_home/.config/dev-team/DEV_PROCESS.md"
cp "$gen_home/.claude/DEV_PROCESS.md" "$gen_nomodels_home/.claude/DEV_PROCESS.md"
check "path uses generic file without ## Models" \
  "$(HOME="$gen_nomodels_home" "$DP" path --repo "$bare")" "$gen_nomodels_home/.config/dev-team/DEV_PROCESS.md"
check "models-path falls back to legacy ~/.claude/ when generic omits ## Models" \
  "$(HOME="$gen_nomodels_home" "$DP" models-path --repo "$bare")" "$gen_nomodels_home/.claude/DEV_PROCESS.md"
check "models reads legacy ~/.claude/ when generic omits ## Models" \
  "$(HOME="$gen_nomodels_home" "$DP" models --harness legacy-h --repo "$bare" | head -1)" "### legacy-h"

rel_cwd="$TMP/rel-cwd"
write_proc "$rel_cwd/rel-dth" rel-dth rel-dth-h rel-dth-m low
write_proc "$rel_cwd/rel-xdg/dev-team" rel-xdg rel-xdg-h rel-xdg-m high
check "relative XDG_CONFIG_HOME is ignored and falls back to ~/.config/dev-team/" \
  "$(cd "$rel_cwd" && HOME="$gen_home" XDG_CONFIG_HOME="rel-xdg" "$DP" path --repo "$bare")" "$gen_home/.config/dev-team/DEV_PROCESS.md"
check "relative DEV_TEAM_HOME is ignored and falls through to absolute XDG_CONFIG_HOME" \
  "$(cd "$rel_cwd" && HOME="$gen_home" XDG_CONFIG_HOME="$gen_xdg" DEV_TEAM_HOME="rel-dth" "$DP" path --repo "$bare")" "$gen_xdg/dev-team/DEV_PROCESS.md"
check "relative DEV_TEAM_HOME does not isolate from legacy ~/.claude/" \
  "$(cd "$rel_cwd" && HOME="$gen_nomodels_home" DEV_TEAM_HOME="rel-dth" "$DP" models-path --repo "$bare")" "$gen_nomodels_home/.claude/DEV_PROCESS.md"

# Lifecycle profiles and gate-roster precedence: GATE_LEDGER_GATES > gates: > profile:.
prof_dir="$TMP/profiles"
mkdir -p "$prof_dir/absent" "$prof_dir/spike" "$prof_dir/mvp" "$prof_dir/shipped" \
  "$prof_dir/empty-prof" "$prof_dir/bad-prof" "$prof_dir/spike-override" \
  "$prof_dir/mvp-override" "$prof_dir/empty-gates" "$prof_dir/empty-list-gates" \
  "$prof_dir/unknown-gate" "$prof_dir/dup-gates" "$prof_dir/bad-prof-with-gates"
printf -- '---\ntracker: none\n---\n' >"$prof_dir/absent/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: spike\n---\n' >"$prof_dir/spike/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: mvp\n---\n' >"$prof_dir/mvp/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: shipped\n---\n' >"$prof_dir/shipped/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile:\n---\n' >"$prof_dir/empty-prof/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: enterprise\n---\n' >"$prof_dir/bad-prof/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: spike\ngates: security-review\n---\n' >"$prof_dir/spike-override/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: mvp\ngates: [pr-reviewer, code-health]\n---\n' >"$prof_dir/mvp-override/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: spike\ngates:\n---\n' >"$prof_dir/empty-gates/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: mvp\ngates: []\n---\n' >"$prof_dir/empty-list-gates/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: mvp\ngates: pr-reviewer, bogus\n---\n' >"$prof_dir/unknown-gate/DEV_PROCESS.md"
printf -- '---\ntracker: none\ngates: pr-reviewer, pr-reviewer, security-review\n---\n' >"$prof_dir/dup-gates/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: bogus\ngates: pr-reviewer\n---\n' >"$prof_dir/bad-prof-with-gates/DEV_PROCESS.md"

all_five="$(printf '%s\n' pr-reviewer code-health oss-reviewer security-review readme-writer)"
mvp_two="$(printf '%s\n' pr-reviewer security-review)"
check "absent profile defaults to shipped" "$(HOME="$empty_home" "$DP" profile --repo "$prof_dir/absent")" "shipped"
check "absent profile resolves all five gates" "$(HOME="$empty_home" "$DP" gates --repo "$prof_dir/absent")" "$all_five"
check "profile spike prints spike" "$(HOME="$empty_home" "$DP" profile --repo "$prof_dir/spike")" "spike"
check "profile spike resolves NONE" "$(HOME="$empty_home" "$DP" gates --repo "$prof_dir/spike")" "NONE"
check "profile mvp prints mvp" "$(HOME="$empty_home" "$DP" profile --repo "$prof_dir/mvp")" "mvp"
check "profile mvp resolves pr-reviewer and security-review" "$(HOME="$empty_home" "$DP" gates --repo "$prof_dir/mvp")" "$mvp_two"
check "profile shipped prints shipped" "$(HOME="$empty_home" "$DP" profile --repo "$prof_dir/shipped")" "shipped"
check "profile shipped resolves all five gates" "$(HOME="$empty_home" "$DP" gates --repo "$prof_dir/shipped")" "$all_five"
check "explicit gates overrides profile spike" "$(HOME="$empty_home" "$DP" gates --repo "$prof_dir/spike-override")" "security-review"
check "explicit bracketed gates overrides profile mvp" \
  "$(HOME="$empty_home" "$DP" gates --repo "$prof_dir/mvp-override")" "$(printf '%s\n' pr-reviewer code-health)"
check "duplicate gates are deduplicated in order" \
  "$(HOME="$empty_home" "$DP" gates --repo "$prof_dir/dup-gates")" "$mvp_two"
check "GATE_LEDGER_GATES overrides profile spike" \
  "$(HOME="$empty_home" GATE_LEDGER_GATES="pr-reviewer" "$DP" gates --repo "$prof_dir/spike")" "pr-reviewer"
check "GATE_LEDGER_GATES overrides explicit gates" \
  "$(HOME="$empty_home" GATE_LEDGER_GATES="code-health,readme-writer" "$DP" gates --repo "$prof_dir/spike-override")" \
  "$(printf '%s\n' code-health readme-writer)"

for case_dir in empty-prof bad-prof; do
  HOME="$empty_home" "$DP" profile --repo "$prof_dir/$case_dir" >/dev/null 2>&1
  check "dev-process profile fails closed on $case_dir with exit 2" "$?" "2"
  HOME="$empty_home" "$DP" gates --repo "$prof_dir/$case_dir" >/dev/null 2>&1
  check "dev-process gates fails closed on $case_dir with exit 2" "$?" "2"
done
for case_dir in empty-gates empty-list-gates unknown-gate bad-prof-with-gates; do
  HOME="$empty_home" "$DP" gates --repo "$prof_dir/$case_dir" >/dev/null 2>&1
  check "dev-process gates fails closed on $case_dir with exit 2" "$?" "2"
done
for bad_env in "" "   " "[]" "NONE" "bogus"; do
  HOME="$empty_home" GATE_LEDGER_GATES="$bad_env" "$DP" gates --repo "$prof_dir/shipped" >/dev/null 2>&1
  check "dev-process gates fails closed on GATE_LEDGER_GATES='$bad_env' with exit 2" "$?" "2"
done

check "session-context process emits spike profile header" \
  "$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$prof_dir/spike" "$HOOK" process </dev/null | sed -n '2p')" \
  "Profile: spike | Gates: none"
check "session-context process emits mvp profile header" \
  "$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$prof_dir/mvp" "$HOOK" process </dev/null | sed -n '2p')" \
  "Profile: mvp | Gates: pr-reviewer, security-review"
out="$(HOME="$empty_home" CLAUDE_PLUGIN_ROOT="$PLUGIN" CLAUDE_PROJECT_DIR="$prof_dir/bad-prof" "$HOOK" process </dev/null)"
check "session-context process exits 0 on invalid profile" "$?" "0"
check "session-context process flags invalid profile in header" \
  "$(sed -n '2p' <<<"$out")" "Profile: invalid (check DEV_PROCESS.md frontmatter)"

echo "$pass passed, $fail failed"
(( fail == 0 ))
