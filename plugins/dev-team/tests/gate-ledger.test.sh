#!/usr/bin/env bash
# Tests for bin/gate-ledger: the ledger, its history file, and stats.
# Run: bash plugins/dev-team/tests/gate-ledger.test.sh
set -uo pipefail

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GL="$PLUGIN/bin/gate-ledger"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
unset GATE_LEDGER_GATES DEV_TEAM_HOME XDG_CONFIG_HOME CLAUDE_PROJECT_DIR
export GATE_LEDGER_ROOT="$TMP/root"
cd "$TMP" || exit 1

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
tab() { local IFS=$'\t'; printf '%s\n' "$*"; }

hist="$GATE_LEDGER_ROOT/a__b/1.history.jsonl"
ledger="$GATE_LEDGER_ROOT/a__b/1.json"

"$GL" record a/b 1 code-health FAIL 2 h1 opus >/dev/null
"$GL" record a/b 1 pr-reviewer PASS 0 h1 sonnet >/dev/null
check "two records at one head give two history lines" "$(wc -l <"$hist" | tr -d ' ')" "2"
check "the ledger holds both gates" "$(jq -c '.gates | keys' "$ledger")" '["code-health","pr-reviewer"]'

"$GL" record a/b 1 code-health PASS 0 h2 opus >/dev/null
check "a record at a new head resets the ledger to one gate" "$(jq -c '.gates | keys' "$ledger")" '["code-health"]'
check "a record at a new head gives a third history line" "$(wc -l <"$hist" | tr -d ' ')" "3"
check "each history line has the nine keys" \
  "$(jq -c 'keys' "$hist" | sort -u)" '["at","findings","gate","head","id","model","profile","repo","verdict"]'
check "a history line holds the call's values" \
  "$(head -1 "$hist" | jq -c 'del(.at)')" '{"repo":"a/b","id":"1","head":"h1","gate":"code-health","verdict":"FAIL","findings":2,"model":"opus","profile":"shipped"}'
check "the history line's time is the ledger entry's time" "$(tail -1 "$hist" | jq -r .at)" "$(jq -r '.gates["code-health"].at' "$ledger")"

"$GL" record a/b 2 pr-reviewer FAIL 1 h3 opus >/dev/null
"$GL" record a/bc 1 code-health PASS 0 h9 sonnet >/dev/null
"$GL" record a/bc 1 security-review PASS 1 h9 sonnet >/dev/null
"$GL" record a/bc 1 oss-reviewer BLOCKED 0 h9 sonnet >/dev/null
reset_out="$("$GL" reset a/b 1)"
check "reset prints the ledger path" "$reset_out" "reset $ledger"
check "reset removes the ledger" "$(test -e "$ledger" && echo present || echo gone)" "gone"
check "reset leaves the history" "$(wc -l <"$hist" | tr -d ' ')" "3"

mkdir -p "$GATE_LEDGER_ROOT/a__b/9.history.jsonl"
check "record exits 1 when the history cannot be appended" "$("$GL" record a/b 9 code-health PASS 0 h1 opus >/dev/null 2>&1; echo $?)" "1"
check "the ledger is written when the history cannot be appended" "$(jq -r .head "$GATE_LEDGER_ROOT/a__b/9.json")" "h1"
rmdir "$GATE_LEDGER_ROOT/a__b/9.history.jsonl"

gate_header="$(tab gate records not_clean findings)"
change_header="$(tab repo id heads records findings)"
check "stats prints both tables" "$("$GL" stats)" "$gate_header
$(tab code-health 3 1 2)
$(tab oss-reviewer 1 1 0)
$(tab pr-reviewer 2 1 1)
$(tab security-review 1 1 1)

$change_header
$(tab a/b 1 2 3 2)
$(tab a/b 2 1 1 1)
$(tab a/bc 1 1 3 1)"
check "stats <repo-key> leaves the other repository out" "$("$GL" stats a/b)" "$gate_header
$(tab code-health 2 1 2)
$(tab pr-reviewer 2 1 1)

$change_header
$(tab a/b 1 2 3 2)
$(tab a/b 2 1 1 1)"
check "stats on an empty root" "$(GATE_LEDGER_ROOT="$TMP/empty" "$GL" stats; echo "rc=$?")" "no history
rc=0"

echo '{not json' >>"$GATE_LEDGER_ROOT/a__bc/1.history.jsonl"
check "stats names an unparsable history file and exits 1" \
  "$("$GL" stats 2>&1 >/dev/null | grep -c "gate-ledger: cannot parse $GATE_LEDGER_ROOT/a__bc/1.history.jsonl"; "$GL" stats >/dev/null 2>&1; echo "rc=$?")" "1
rc=1"
check "record still works with an unparsable history file" "$("$GL" record a/bc 1 pr-reviewer PASS 0 h9 opus >/dev/null; echo "rc=$?")" "rc=0"
check "check still reads the ledger with an unparsable history file" "$("$GL" check a/bc 1 h9 | head -1)" "gate oss-reviewer: BLOCKED (findings=0)"

check "an unknown command exits 2" "$("$GL" nope >/dev/null 2>&1; echo $?)" "2"
check "stats with two arguments exits 2" "$("$GL" stats a/b a/bc >/dev/null 2>&1; echo $?)" "2"
check "show exits 1 when no ledger exists" "$("$GL" show missing/repo 99 >/dev/null 2>&1; echo $?)" "1"
for bad_verdict in MAYBE pass ""; do
  check "invalid verdict '$bad_verdict' exits 2" \
    "$("$GL" record val/repo 1 pr-reviewer "$bad_verdict" 0 hv1 sonnet >/dev/null 2>&1; echo $?)" "2"
done
for bad_findings in abc -1 1.5; do
  check "invalid findings '$bad_findings' exits 2" \
    "$("$GL" record val/repo 1 pr-reviewer PASS "$bad_findings" hv1 sonnet >/dev/null 2>&1; echo $?)" "2"
done

padded="$TMP/gate-ledger"
{ printf '# padding\n%.0s' 1 2 3 4 5 6 7 8 9 10; sed 's/^#   gate-ledger stats .*/&\n#   gate-ledger inserted-after-stats/' "$GL"; } >"$padded"
check "usage prints the stats, inserted and history lines of a longer header" \
  "$(bash "$padded" 2>&1 | grep -cE 'gate-ledger stats  |inserted-after-stats|history.jsonl')" "3"

# Configurable gate roster via DEV_PROCESS.md frontmatter and GATE_LEDGER_GATES.
cfg_repo="$TMP/cfg-repo"
mkdir -p "$cfg_repo"
cat >"$cfg_repo/DEV_PROCESS.md" <<'MD'
---
tracker: none
host: none
workspace: branch-in-place
merge_method: merge
gates: pr-reviewer, code-health, security-review
---
MD
"$GL" record cfg/repo 7 pr-reviewer PASS 0 h7 sonnet >/dev/null
"$GL" record cfg/repo 7 code-health PASS 0 h7 sonnet >/dev/null
"$GL" record cfg/repo 7 security-review PASS 0 h7 opus >/dev/null
check "custom gates in DEV_PROCESS.md passes with configured subset" \
  "$("$GL" check cfg/repo 7 h7 --repo-dir "$cfg_repo" >/dev/null 2>&1; echo $?)" "0"
check "default 5-gate check fails when oss-reviewer and readme-writer missing" \
  "$("$GL" check cfg/repo 7 h7 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "1"
check "GATE_LEDGER_GATES overrides required gates" \
  "$(GATE_LEDGER_GATES="pr-reviewer,code-health" "$GL" check cfg/repo 7 h7 >/dev/null 2>&1; echo $?)" "0"

# Fail-closed checks on invalid/empty gate rosters, multi-word gate names, nonexistent --repo-dir, and stale locks.
bad_repo="$TMP/bad-repo"
mkdir -p "$bad_repo"
printf -- '---\ntracker: none\nhost: none\nworkspace: branch-in-place\nmerge_method: merge\ngates: bogus\n---\n' >"$bad_repo/DEV_PROCESS.md"
check "unknown gate in DEV_PROCESS.md fails closed with exit 2" \
  "$("$GL" check cfg/repo 7 h7 --repo-dir "$bad_repo" >/dev/null 2>&1; echo $?)" "2"

empty_repo="$TMP/empty-repo"
mkdir -p "$empty_repo"
printf -- '---\ntracker: none\nhost: none\nworkspace: branch-in-place\nmerge_method: merge\ngates: []\n---\n' >"$empty_repo/DEV_PROCESS.md"
check "empty YAML list gates: [] fails closed with exit 2" \
  "$("$GL" check cfg/repo 7 h7 --repo-dir "$empty_repo" >/dev/null 2>&1; echo $?)" "2"

check "empty GATE_LEDGER_GATES fails closed with exit 2" \
  "$(GATE_LEDGER_GATES="" "$GL" check cfg/repo 7 h7 >/dev/null 2>&1; echo $?)" "2"
check "multi-word gate name rejected by record with exit 2" \
  "$("$GL" record cfg/repo 7 "pr-reviewer code-health" PASS 0 h7 sonnet >/dev/null 2>&1; echo $?)" "2"
check "nonexistent --repo-dir fails closed with exit 2" \
  "$("$GL" check cfg/repo 7 h7 --repo-dir "$TMP/does-not-exist" >/dev/null 2>&1; echo $?)" "2"

stale_lock="$GATE_LEDGER_ROOT/cfg__repo/7.json.lock"
mkdir -p "$stale_lock"
printf '999999\n' >"$stale_lock/pid"
check "record reclaims stale lock held by dead PID" \
  "$("$GL" record cfg/repo 7 oss-reviewer PASS 0 h7 sonnet >/dev/null 2>&1; echo $?)" "0"

mkdir -p "$stale_lock"
printf '999999\n' >"$stale_lock/pid"
"$GL" reset cfg/repo 7 >/dev/null
check "reset removes stale lock directory" "$(test -d "$stale_lock" && echo present || echo gone)" "gone"

record_five_gates() {
  local repo="$1" id="$2" head="$3"
  "$GL" record "$repo" "$id" pr-reviewer PASS 0 "$head" sonnet >/dev/null &
  "$GL" record "$repo" "$id" code-health PASS 0 "$head" sonnet >/dev/null &
  "$GL" record "$repo" "$id" oss-reviewer PASS 0 "$head" sonnet >/dev/null &
  "$GL" record "$repo" "$id" security-review PASS 0 "$head" opus >/dev/null &
  "$GL" record "$repo" "$id" readme-writer PASS 0 "$head" sonnet >/dev/null &
  wait
}

# Concurrent record calls do not clobber each other.
record_five_gates conc/repo 1 hc1
check "concurrent records preserve all 5 gates" \
  "$("$GL" check conc/repo 1 hc1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "0"

for round in 1 2 3 4 5; do
  record_five_gates conc/repo 2 "hr$round"
  check "concurrent records round $round preserve all 5 gates" \
    "$("$GL" check conc/repo 2 "hr$round" --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "0"
done

stale_conc_lock="$GATE_LEDGER_ROOT/conc__repo/3.json.lock"
mkdir -p "$stale_conc_lock"
printf '999999\n' >"$stale_conc_lock/pid"
record_five_gates conc/repo 3 hcs1
check "concurrent records racing on stale lock preserve all 5 gates" \
  "$("$GL" check conc/repo 3 hcs1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "0"
check "concurrent records remove stale legacy lock directory" \
  "$(test -d "$stale_conc_lock" && echo present || echo gone)" "gone"

live_lock="$GATE_LEDGER_ROOT/conc__repo/4.json.lock"
mkdir -p "$live_lock"
printf '%s\n' "$$" >"$live_lock/pid"
"$GL" reset conc/repo 4 >/dev/null
check "reset preserves legacy lock directory held by live PID" \
  "$(test -d "$live_lock" && echo present || echo gone)" "present"
rm -rf "$live_lock"

"$GL" record model/fmt 1 pr-reviewer PASS 0 hm1 opus@high >/dev/null
"$GL" record model/fmt 1 code-health PASS 0 hm1 litellm/kimi-k3@medium >/dev/null
"$GL" record model/fmt 1 oss-reviewer PASS 0 hm1 litellm/kimi-k3 >/dev/null
"$GL" record model/fmt 1 security-review PASS 0 hm1 openrouter/meta-llama/llama-3.3 >/dev/null
check "model@effort is stored verbatim in ledger" \
  "$(jq -r '.gates["pr-reviewer"].model' "$GATE_LEDGER_ROOT/model__fmt/1.json")" "opus@high"
check "provider/model@effort is stored verbatim in history" \
  "$(sed -n '2p' "$GATE_LEDGER_ROOT/model__fmt/1.history.jsonl" | jq -r .model)" "litellm/kimi-k3@medium"
check "provider/model without effort is accepted" \
  "$(jq -r '.gates["oss-reviewer"].model' "$GATE_LEDGER_ROOT/model__fmt/1.json")" "litellm/kimi-k3"
check "3-segment provider/model is accepted" \
  "$(jq -r '.gates["security-review"].model' "$GATE_LEDGER_ROOT/model__fmt/1.json")" "openrouter/meta-llama/llama-3.3"
for effort in off minimal low xhigh max ultra; do
  check "valid effort '$effort' is accepted" \
    "$("$GL" record model/fmt 2 pr-reviewer PASS 0 hm2 "opus@$effort" >/dev/null 2>&1; echo $?)" "0"
done
for bad_model in "opus@bogus" "opus@" "opus@HIGH" "opus@ULTRA" "opus@high " "/litellm/kimi-k3" "litellm/kimi-k3/" "a//b" "opus@high@low"; do
  check "invalid model '$bad_model' exits 2" \
    "$("$GL" record model/fmt 1 readme-writer PASS 0 hm1 "$bad_model" >/dev/null 2>&1; echo $?)" "2"
done

record_five_gates stale/repo 1 hsold
stale_out="$("$GL" check stale/repo 1 hsnew --repo-dir "$TMP" 2>&1; printf '\nrc=%s' $?)"
check "check exits 1 on stale head when all five gates passed at old head" \
  "$(grep -c 'ledger head hsold != current head hsnew' <<<"$stale_out"):$(tail -1 <<<"$stale_out")" "1:rc=1"

# Ledger root precedence, legacy ~/.claude/gate-ledger fallback, reset, and symlink dedup.
p_home="$TMP/p-home"
p_xdg="$TMP/p-xdg"
p_dth="$TMP/p-dth"
p_root="$TMP/p-root"
mkdir -p "$p_home/.claude/gate-ledger" "$p_xdg" "$p_dth" "$p_root"
unenv() { env -u GATE_LEDGER_ROOT -u DEV_TEAM_HOME -u XDG_CONFIG_HOME "$@"; }

# Seed legacy ledger and history directly via GATE_LEDGER_ROOT.
GATE_LEDGER_ROOT="$p_home/.claude/gate-ledger" record_five_gates leg/repo 1 hl1
check "default record writes under ~/.config/dev-team/gate-ledger" \
  "$(unenv HOME="$p_home" "$GL" record def/repo 1 pr-reviewer PASS 0 hd1 sonnet >/dev/null && test -f "$p_home/.config/dev-team/gate-ledger/def__repo/1.json" && echo yes || echo no)" "yes"
check "XDG_CONFIG_HOME overrides default ledger root on record" \
  "$(unenv HOME="$p_home" XDG_CONFIG_HOME="$p_xdg" "$GL" record xdg/repo 1 pr-reviewer PASS 0 hx1 sonnet >/dev/null && test -f "$p_xdg/dev-team/gate-ledger/xdg__repo/1.json" && echo yes || echo no)" "yes"
check "empty XDG_CONFIG_HOME writes under ~/.config/dev-team/gate-ledger" \
  "$(unenv HOME="$p_home" XDG_CONFIG_HOME="" "$GL" record xempty/repo 1 pr-reviewer PASS 0 hxe1 sonnet >/dev/null && test -f "$p_home/.config/dev-team/gate-ledger/xempty__repo/1.json" && echo yes || echo no)" "yes"
check "DEV_TEAM_HOME overrides XDG_CONFIG_HOME on record" \
  "$(unenv HOME="$p_home" XDG_CONFIG_HOME="$p_xdg" DEV_TEAM_HOME="$p_dth" "$GL" record dth/repo 1 pr-reviewer PASS 0 ht1 sonnet >/dev/null && test -f "$p_dth/gate-ledger/dth__repo/1.json" && echo yes || echo no)" "yes"
check "GATE_LEDGER_ROOT overrides DEV_TEAM_HOME on record" \
  "$(unenv HOME="$p_home" DEV_TEAM_HOME="$p_dth" GATE_LEDGER_ROOT="$p_root" "$GL" record gr/repo 1 pr-reviewer PASS 0 hg1 sonnet >/dev/null && test -f "$p_root/gr__repo/1.json" && echo yes || echo no)" "yes"

check "legacy check falls back when overrides unset" \
  "$(unenv HOME="$p_home" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "0"
check "legacy show falls back when overrides unset" \
  "$(unenv HOME="$p_home" "$GL" show leg/repo 1 | jq -r .head)" "hl1"
check "empty DEV_TEAM_HOME and GATE_LEDGER_ROOT still allow legacy fallback" \
  "$(unenv HOME="$p_home" DEV_TEAM_HOME="" GATE_LEDGER_ROOT="" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "0"
check "DEV_TEAM_HOME isolates check from legacy ledger" \
  "$(unenv HOME="$p_home" DEV_TEAM_HOME="$p_dth" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "1"
check "DEV_TEAM_HOME isolates show from legacy ledger" \
  "$(unenv HOME="$p_home" DEV_TEAM_HOME="$p_dth" "$GL" show leg/repo 1 | grep -c "$p_dth/gate-ledger/leg__repo/1.json")" "1"
check "DEV_TEAM_HOME isolates stats from legacy history" \
  "$(unenv HOME="$p_home" DEV_TEAM_HOME="$p_dth" "$GL" stats leg/repo)" "no history"
check "GATE_LEDGER_ROOT isolates check from legacy ledger" \
  "$(unenv HOME="$p_home" GATE_LEDGER_ROOT="$p_root" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "1"
check "GATE_LEDGER_ROOT isolates stats from legacy history" \
  "$(unenv HOME="$p_home" GATE_LEDGER_ROOT="$p_root" "$GL" stats leg/repo)" "no history"

rel_gl_cwd="$TMP/rel-gl-cwd"
mkdir -p "$rel_gl_cwd/rel-root" "$rel_gl_cwd/rel-dth/gate-ledger" "$rel_gl_cwd/rel-xdg/dev-team/gate-ledger"
GATE_LEDGER_ROOT="$rel_gl_cwd/rel-root" record_five_gates rel/root 1 hrr1
GATE_LEDGER_ROOT="$rel_gl_cwd/rel-dth/gate-ledger" record_five_gates rel/dth 1 hrd1
GATE_LEDGER_ROOT="$rel_gl_cwd/rel-xdg/dev-team/gate-ledger" record_five_gates rel/xdg 1 hrx1
check "relative XDG_CONFIG_HOME is ignored on record" \
  "$(cd "$rel_gl_cwd" && unenv HOME="$p_home" XDG_CONFIG_HOME="rel-xdg" "$GL" record relx/repo 1 pr-reviewer PASS 0 hrx2 sonnet >/dev/null && test -f "$p_home/.config/dev-team/gate-ledger/relx__repo/1.json" && test ! -e "$rel_gl_cwd/rel-xdg/dev-team/gate-ledger/relx__repo/1.json" && echo yes || echo no)" "yes"
check "relative DEV_TEAM_HOME is ignored and falls back to legacy ledger on check" \
  "$(cd "$rel_gl_cwd" && unenv HOME="$p_home" DEV_TEAM_HOME="rel-dth" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "0"
check "relative DEV_TEAM_HOME is ignored on record and falls through to XDG_CONFIG_HOME" \
  "$(cd "$rel_gl_cwd" && unenv HOME="$p_home" XDG_CONFIG_HOME="$p_xdg" DEV_TEAM_HOME="rel-dth" "$GL" record reld/repo 1 pr-reviewer PASS 0 hrd2 sonnet >/dev/null && test -f "$p_xdg/dev-team/gate-ledger/reld__repo/1.json" && test ! -e "$rel_gl_cwd/rel-dth/gate-ledger/reld__repo/1.json" && echo yes || echo no)" "yes"
check "relative GATE_LEDGER_ROOT is ignored and falls back to legacy ledger on check" \
  "$(cd "$rel_gl_cwd" && unenv HOME="$p_home" GATE_LEDGER_ROOT="rel-root" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "0"
check "relative GATE_LEDGER_ROOT is ignored on record and falls through to DEV_TEAM_HOME" \
  "$(cd "$rel_gl_cwd" && unenv HOME="$p_home" DEV_TEAM_HOME="$p_dth" GATE_LEDGER_ROOT="rel-root" "$GL" record relg/repo 1 pr-reviewer PASS 0 hrr2 sonnet >/dev/null && test -f "$p_dth/gate-ledger/relg__repo/1.json" && test ! -e "$rel_gl_cwd/rel-root/relg__repo/1.json" && echo yes || echo no)" "yes"
check "relative overrides never read cwd decoy ledgers" \
  "$(cd "$rel_gl_cwd" && unenv HOME="$p_home" GATE_LEDGER_ROOT="rel-root" "$GL" check rel/root 1 hrr1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)|$(cd "$rel_gl_cwd" && unenv HOME="$p_home" DEV_TEAM_HOME="rel-dth" "$GL" check rel/dth 1 hrd1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)|$(cd "$rel_gl_cwd" && unenv HOME="$p_home" XDG_CONFIG_HOME="rel-xdg" "$GL" check rel/xdg 1 hrx1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "1|1|1"

check "stats includes legacy history when canonical lacks it" \
  "$(unenv HOME="$p_home" "$GL" stats leg/repo | grep -c "$(tab leg/repo 1 1 5 0)")" "1"
unenv HOME="$p_home" "$GL" record leg/repo 2 code-health FAIL 2 hnew opus >/dev/null
check "stats combines canonical and legacy histories" \
  "$(unenv HOME="$p_home" "$GL" stats leg/repo | grep -cE '^leg/repo	(1	1	5	0|2	1	1	2)$')" "2"
check "stats without repo-key combines canonical and legacy histories" \
  "$(unenv HOME="$p_home" "$GL" stats | grep -cE '^(def/repo|leg/repo)	')" "3"

# Canonical record writes without mutating legacy; reset clears both so legacy PASS cannot resurface.
unenv HOME="$p_home" "$GL" record leg/repo 1 pr-reviewer FAIL 1 hstale opus >/dev/null
check "record writes canonical ledger without mutating legacy ledger" \
  "$(jq -r .head "$p_home/.config/dev-team/gate-ledger/leg__repo/1.json")|$(jq -r .head "$p_home/.claude/gate-ledger/leg__repo/1.json")" "hstale|hl1"
check "canonical ledger shadows legacy ledger on check" \
  "$(unenv HOME="$p_home" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" 2>&1 | grep -c 'ledger head hstale')" "1"
check "canonical ledger shadows legacy ledger on show" \
  "$(unenv HOME="$p_home" "$GL" show leg/repo 1 | jq -r .head)" "hstale"
unenv HOME="$p_home" "$GL" reset leg/repo 1 >/dev/null
check "reset removes both canonical and shadowed legacy ledgers" \
  "$(test ! -e "$p_home/.config/dev-team/gate-ledger/leg__repo/1.json" && test ! -e "$p_home/.claude/gate-ledger/leg__repo/1.json" && echo yes || echo no)" "yes"
check "check fails after reset of shadowed legacy PASS" \
  "$(unenv HOME="$p_home" "$GL" check leg/repo 1 hl1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "1"
check "reset preserves legacy and canonical history for stats" \
  "$(unenv HOME="$p_home" "$GL" stats leg/repo | grep -c "$(tab leg/repo 1 2 6 1)")" "1"

p_only_legacy="$TMP/p-only-legacy"
mkdir -p "$p_only_legacy/.claude/gate-ledger"
GATE_LEDGER_ROOT="$p_only_legacy/.claude/gate-ledger" record_five_gates only/leg 1 hol1
check "stats reads legacy when canonical root dir does not exist yet" \
  "$(unenv HOME="$p_only_legacy" "$GL" stats | grep -c "$(tab only/leg 1 1 5 0)")" "1"
unenv HOME="$p_only_legacy" DEV_TEAM_HOME="$p_dth" "$GL" reset only/leg 1 >/dev/null
check "DEV_TEAM_HOME reset leaves legacy ledger untouched" \
  "$(test -f "$p_only_legacy/.claude/gate-ledger/only__leg/1.json" && echo yes || echo no)" "yes"
unenv HOME="$p_only_legacy" "$GL" reset only/leg 1 >/dev/null
check "reset removes legacy-only ledger so check fails" \
  "$(test ! -e "$p_only_legacy/.claude/gate-ledger/only__leg/1.json" && unenv HOME="$p_only_legacy" "$GL" check only/leg 1 hol1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "1"
check "reset on legacy-only ledger preserves history for stats" \
  "$(unenv HOME="$p_only_legacy" "$GL" stats only/leg | grep -c "$(tab only/leg 1 1 5 0)")" "1"

for sym_case in dir ledger; do
  s_home="$TMP/sym-$sym_case"
  mkdir -p "$s_home/.claude/gate-ledger"
  if [[ "$sym_case" == dir ]]; then
    mkdir -p "$s_home/.config"
    ln -s "$s_home/.claude" "$s_home/.config/dev-team"
  else
    mkdir -p "$s_home/.config/dev-team"
    ln -s "$s_home/.claude/gate-ledger" "$s_home/.config/dev-team/gate-ledger"
  fi
  GATE_LEDGER_ROOT="$s_home/.claude/gate-ledger" record_five_gates sym/repo 1 hs1
  check "stats deduplicates symlinked $sym_case (all)" \
    "$(unenv HOME="$s_home" "$GL" stats | grep -c "$(tab sym/repo 1 1 5 0)")" "1"
  check "stats deduplicates symlinked $sym_case (repo)" \
    "$(unenv HOME="$s_home" "$GL" stats sym/repo | grep -c "$(tab sym/repo 1 1 5 0)")" "1"
done

# Lifecycle profiles: spike, mvp, shipped, explicit override, and profile recording.
prof_mvp="$TMP/prof-mvp"
prof_shipped="$TMP/prof-shipped"
prof_spike="$TMP/prof-spike"
prof_spike_override="$TMP/prof-spike-override"
prof_spike_empty="$TMP/prof-spike-empty"
prof_bad="$TMP/prof-bad"
mkdir -p "$prof_mvp" "$prof_shipped" "$prof_spike" "$prof_spike_override" "$prof_spike_empty" "$prof_bad"
printf -- '---\ntracker: none\nprofile: mvp\n---\n' >"$prof_mvp/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: shipped\n---\n' >"$prof_shipped/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: spike\n---\n' >"$prof_spike/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: spike\ngates: security-review\n---\n' >"$prof_spike_override/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: spike\ngates:\n---\n' >"$prof_spike_empty/DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: invalid\n---\n' >"$prof_bad/DEV_PROCESS.md"

"$GL" record prof/mvp 1 pr-reviewer PASS 0 hmvp1 sonnet --repo-dir "$prof_mvp" >/dev/null
"$GL" record prof/mvp 1 security-review PASS 0 hmvp1 opus --repo-dir "$prof_mvp" >/dev/null
check "mvp profile passes check with only pr-reviewer and security-review PASS" \
  "$("$GL" check prof/mvp 1 hmvp1 --repo-dir "$prof_mvp" >/dev/null 2>&1; echo $?)" "0"
check "shipped profile fails check with only pr-reviewer and security-review PASS" \
  "$("$GL" check prof/mvp 1 hmvp1 --repo-dir "$prof_shipped" >/dev/null 2>&1; echo $?)" "1"
check "record --repo-dir stores resolved profile in ledger JSON" \
  "$(jq -r .profile "$GATE_LEDGER_ROOT/prof__mvp/1.json")" "mvp"
check "record --repo-dir stores resolved profile in history JSONL" \
  "$(tail -1 "$GATE_LEDGER_ROOT/prof__mvp/1.history.jsonl" | jq -r .profile)" "mvp"
check "record with nonexistent --repo-dir fails closed with exit 2" \
  "$("$GL" record prof/mvp 2 pr-reviewer PASS 0 hmvp2 sonnet --repo-dir "$TMP/no-such-dir" >/dev/null 2>&1; echo $?)" "2"
check "record with empty --repo-dir fails closed with exit 2" \
  "$("$GL" record prof/mvp 2 pr-reviewer PASS 0 hmvp2 sonnet --repo-dir "" >/dev/null 2>&1; echo $?)" "2"
check "check with empty --repo-dir fails closed with exit 2" \
  "$("$GL" check prof/mvp 1 hmvp1 --repo-dir "" >/dev/null 2>&1; echo $?)" "2"
check "record with invalid profile --repo-dir fails closed with exit 2" \
  "$("$GL" record prof/mvp 2 pr-reviewer PASS 0 hmvp2 sonnet --repo-dir "$prof_bad" >/dev/null 2>&1; echo $?)" "2"

spike_out="$("$GL" check prof/spike 99 hsp1 --repo-dir "$prof_spike")"
check "spike profile check exits 0 with no ledger required" "$?" "0"
check "spike profile check prints no-gates message" "$spike_out" "profile=spike: no review gates required"
check "spike profile with explicit gates: security-review fails without ledger" \
  "$("$GL" check prof/spike-ov 1 hsp2 --repo-dir "$prof_spike_override" >/dev/null 2>&1; echo $?)" "1"
"$GL" record prof/spike-ov 1 security-review PASS 0 hsp2 opus --repo-dir "$prof_spike_override" >/dev/null
check "spike profile with explicit gates: security-review passes once security-review PASS" \
  "$("$GL" check prof/spike-ov 1 hsp2 --repo-dir "$prof_spike_override" >/dev/null 2>&1; echo $?)" "0"
check "spike profile with empty explicit gates fails closed with exit 2" \
  "$("$GL" check prof/spike 99 hsp1 --repo-dir "$prof_spike_empty" >/dev/null 2>&1; echo $?)" "2"
check "invalid profile fails closed with exit 2" \
  "$("$GL" check prof/mvp 1 hmvp1 --repo-dir "$prof_bad" >/dev/null 2>&1; echo $?)" "2"

echo "$pass passed, $fail failed"
(( fail == 0 ))
