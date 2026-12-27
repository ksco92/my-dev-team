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
check "each history line has the eleven keys" \
  "$(jq -c 'keys' "$hist" | sort -u)" '["at","carried","findings","gate","head","id","model","profile","repo","reviewed_head","verdict"]'
check "a history line holds the call's values" \
  "$(head -1 "$hist" | jq -c 'del(.at)')" '{"repo":"a/b","id":"1","head":"h1","gate":"code-health","verdict":"FAIL","findings":2,"model":"opus","reviewed_head":"h1","carried":false,"profile":"shipped"}'
check "ledger entry records reviewed_head" "$(jq -r '.gates["code-health"].reviewed_head' "$ledger")" "h2"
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

gate_header="$(tab gate records fresh carried not_clean findings)"
change_header="$(tab repo id heads records fresh carried findings)"
check "stats prints both tables" "$("$GL" stats)" "$gate_header
$(tab code-health 3 3 0 1 2)
$(tab oss-reviewer 1 1 0 1 0)
$(tab pr-reviewer 2 2 0 1 1)
$(tab security-review 1 1 0 1 1)

$change_header
$(tab a/b 1 2 3 3 0 2)
$(tab a/b 2 1 1 1 0 1)
$(tab a/bc 1 1 3 3 0 1)"
check "stats <repo-key> leaves the other repository out" "$("$GL" stats a/b)" "$gate_header
$(tab code-health 2 2 0 1 2)
$(tab pr-reviewer 2 2 0 1 1)

$change_header
$(tab a/b 1 2 3 3 0 2)
$(tab a/b 2 1 1 1 0 1)"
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
  "$(unenv HOME="$p_home" "$GL" stats leg/repo | grep -c "$(tab leg/repo 1 1 5 5 0 0)")" "1"
unenv HOME="$p_home" "$GL" record leg/repo 2 code-health FAIL 2 hnew opus >/dev/null
check "stats combines canonical and legacy histories" \
  "$(unenv HOME="$p_home" "$GL" stats leg/repo | grep -cE '^leg/repo	(1	1	5	5	0	0|2	1	1	1	0	2)$')" "2"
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
  "$(unenv HOME="$p_home" "$GL" stats leg/repo | grep -c "$(tab leg/repo 1 2 6 6 0 1)")" "1"

p_only_legacy="$TMP/p-only-legacy"
mkdir -p "$p_only_legacy/.claude/gate-ledger"
GATE_LEDGER_ROOT="$p_only_legacy/.claude/gate-ledger" record_five_gates only/leg 1 hol1
check "stats reads legacy when canonical root dir does not exist yet" \
  "$(unenv HOME="$p_only_legacy" "$GL" stats | grep -c "$(tab only/leg 1 1 5 5 0 0)")" "1"
unenv HOME="$p_only_legacy" DEV_TEAM_HOME="$p_dth" "$GL" reset only/leg 1 >/dev/null
check "DEV_TEAM_HOME reset leaves legacy ledger untouched" \
  "$(test -f "$p_only_legacy/.claude/gate-ledger/only__leg/1.json" && echo yes || echo no)" "yes"
unenv HOME="$p_only_legacy" "$GL" reset only/leg 1 >/dev/null
check "reset removes legacy-only ledger so check fails" \
  "$(test ! -e "$p_only_legacy/.claude/gate-ledger/only__leg/1.json" && unenv HOME="$p_only_legacy" "$GL" check only/leg 1 hol1 --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "1"
check "reset on legacy-only ledger preserves history for stats" \
  "$(unenv HOME="$p_only_legacy" "$GL" stats only/leg | grep -c "$(tab only/leg 1 1 5 5 0 0)")" "1"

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
    "$(unenv HOME="$s_home" "$GL" stats | grep -c "$(tab sym/repo 1 1 5 5 0 0)")" "1"
  check "stats deduplicates symlinked $sym_case (repo)" \
    "$(unenv HOME="$s_home" "$GL" stats sym/repo | grep -c "$(tab sym/repo 1 1 5 5 0 0)")" "1"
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

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
git_c() { git -C "$1" -c user.name=t -c user.email=t@t "${@:2}"; }
init_carry_repo() {
  local dir="$1"
  mkdir -p "$dir/src" "$dir/tests" "$dir/docs"
  git -C "$dir" init -q -b main
  printf 'print("v1")\n' >"$dir/src/app.py"
  printf '# Title\n' >"$dir/README.md"
  printf 'def test_ok(): pass\n' >"$dir/tests/test_app.py"
  printf '# Guide\n' >"$dir/docs/guide.md"
  git_c "$dir" add -A
  git_c "$dir" commit -q -m "base"
  git -C "$dir" checkout -qb feature/carry
  printf 'print("v2")\n' >"$dir/src/app.py"
  git_c "$dir" commit -q -am "feat"
}

c_docs="$TMP/carry-docs"
init_carry_repo "$c_docs"
h1="$(git -C "$c_docs" rev-parse HEAD)"
record_five_gates carry/docs 1 "$h1"
printf '# Updated Title\n' >"$c_docs/README.md"
git_c "$c_docs" commit -q -am "docs tweak"
h2="$(git -C "$c_docs" rev-parse HEAD)"
carry_out="$("$GL" carry carry/docs 1 "$h1" "$h2" --repo-dir "$c_docs")"
check "PURE_DOCS carries pr-reviewer, code-health, security-review" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__docs/1.json")" '["code-health","pr-reviewer","security-review"]'
check "PURE_DOCS advances head and preserves reviewed_head and carry metadata" \
  "$(jq -r '[.head, .gates["security-review"].reviewed_head, .gates["security-review"].carried_from, .gates["security-review"].carry_reason] | join("|")' "$GATE_LEDGER_ROOT/carry__docs/1.json")" \
  "$h2|$h1|$h1|pure-docs"
check "PURE_DOCS summary names carried and invalidated gates" \
  "$(grep -c 'carried: pr-reviewer (pure-docs), code-health (pure-docs), security-review (pure-docs)' <<<"$carry_out"):$(grep -c 'invalidated: oss-reviewer, readme-writer' <<<"$carry_out")" "1:1"
check "check fails before invalidated gates re-run" \
  "$("$GL" check carry/docs 1 "$h2" --repo-dir "$c_docs" >/dev/null 2>&1; echo $?)" "1"
"$GL" record carry/docs 1 oss-reviewer PASS 0 "$h2" sonnet >/dev/null
"$GL" record carry/docs 1 readme-writer PASS 0 "$h2" sonnet >/dev/null
check "check passes once only invalidated gates are re-recorded at new head" \
  "$("$GL" check carry/docs 1 "$h2" --repo-dir "$c_docs" >/dev/null 2>&1; echo $?)" "0"

for cp_file in DEV_PROCESS.md CLAUDE.md AGENTS.md docs/examples/DEV_PROCESS.md docs/claude.md skills/tpm/SKILL.md skills/tpm/tests/test_x.py plugins/dev-team/skills/tpm/SKILL.md plugins/dev-team/agents/pr-reviewer.md plugins/dev-team/context/policy.md plugins/dev-team/hooks/merge-gate.sh .github/workflows/ci.yml; do
  cp_slug="$(printf '%s' "$cp_file" | tr '/.' '__')"
  c_cp="$TMP/carry-cp-$cp_slug"
  init_carry_repo "$c_cp"
  h_a="$(git -C "$c_cp" rev-parse HEAD)"
  record_five_gates "carry/$cp_slug" 1 "$h_a"
  mkdir -p "$c_cp/$(dirname "$cp_file")"
  printf '# control plane edit\n' >"$c_cp/$cp_file"
  git_c "$c_cp" add "$cp_file"
  git_c "$c_cp" commit -q -m "edit $cp_file"
  h_b="$(git -C "$c_cp" rev-parse HEAD)"
  "$GL" carry "carry/$cp_slug" 1 "$h_a" "$h_b" --repo-dir "$c_cp" >/dev/null
  check "control-plane file $cp_file invalidates all five gates" \
    "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__${cp_slug}/1.json")" '[]'
done

for lic_ok in LICENSE LICENSE.md LICENSE-MIT; do
  lo_slug="$(printf '%s' "$lic_ok" | tr '.-' '__')"
  c_lo="$TMP/carry-lo-$lo_slug"
  init_carry_repo "$c_lo"
  h_a="$(git -C "$c_lo" rev-parse HEAD)"
  record_five_gates "carry/$lo_slug" 1 "$h_a"
  printf 'Apache-2.0\n' >"$c_lo/$lic_ok"
  git_c "$c_lo" add "$lic_ok"
  git_c "$c_lo" commit -q -m "add $lic_ok"
  h_b="$(git -C "$c_lo" rev-parse HEAD)"
  "$GL" carry "carry/$lo_slug" 1 "$h_a" "$h_b" --repo-dir "$c_lo" >/dev/null
  check "license doc $lic_ok carries as PURE_DOCS" \
    "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__${lo_slug}/1.json")" '["code-health","pr-reviewer","security-review"]'
done

for lic_bad in LICENSE.py LICENSE.sh; do
  lb_slug="$(printf '%s' "$lic_bad" | tr '.-' '__')"
  c_lb="$TMP/carry-lb-$lb_slug"
  init_carry_repo "$c_lb"
  h_a="$(git -C "$c_lb" rev-parse HEAD)"
  record_five_gates "carry/$lb_slug" 1 "$h_a"
  printf 'print(1)\n' >"$c_lb/$lic_bad"
  git_c "$c_lb" add "$lic_bad"
  git_c "$c_lb" commit -q -m "add $lic_bad"
  h_b="$(git -C "$c_lb" rev-parse HEAD)"
  "$GL" carry "carry/$lb_slug" 1 "$h_a" "$h_b" --repo-dir "$c_lb" >/dev/null
  check "code file $lic_bad invalidates all five gates" \
    "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__${lb_slug}/1.json")" '[]'
done

c_tests="$TMP/carry-tests"
init_carry_repo "$c_tests"
h1="$(git -C "$c_tests" rev-parse HEAD)"
record_five_gates carry/tests 1 "$h1"
printf 'def test_ok(): assert 1 == 1\n' >"$c_tests/tests/test_app.py"
git_c "$c_tests" commit -q -am "add assertion"
h2="$(git -C "$c_tests" rev-parse HEAD)"
"$GL" carry carry/tests 1 "$h1" "$h2" --repo-dir "$c_tests" >/dev/null
check "TESTS_ONLY carries security-review and readme-writer" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__tests/1.json")" '["readme-writer","security-review"]'
check "TESTS_ONLY sets carry_reason to tests-only" \
  "$(jq -r '.gates["security-review"].carry_reason' "$GATE_LEDGER_ROOT/carry__tests/1.json")" "tests-only"

bt_i=0
for bad_test in tests/README.md tests/package.json tests/ci.yml tests/CLAUDE.MD tests/makefile tests/ci.YML; do
  bt_i=$((bt_i + 1))
  bt_slug="bt${bt_i}"
  c_bt="$TMP/carry-$bt_slug"
  init_carry_repo "$c_bt"
  h_a="$(git -C "$c_bt" rev-parse HEAD)"
  record_five_gates "carry/$bt_slug" 1 "$h_a"
  printf 'x\n' >"$c_bt/$bad_test"
  git_c "$c_bt" add "$bad_test"
  git_c "$c_bt" commit -q -m "add $bad_test"
  h_b="$(git -C "$c_bt" rev-parse HEAD)"
  "$GL" carry "carry/$bt_slug" 1 "$h_a" "$h_b" --repo-dir "$c_bt" >/dev/null
  check "non-test file $bad_test under tests/ invalidates all five gates" \
    "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__${bt_slug}/1.json")" '[]'
done

for mode_case in sym-doc sym-test exec-doc; do
  c_m="$TMP/carry-mode-$mode_case"
  init_carry_repo "$c_m"
  h_a="$(git -C "$c_m" rev-parse HEAD)"
  record_five_gates "carry/mode_$mode_case" 1 "$h_a"
  case "$mode_case" in
    sym-doc) rm -f "$c_m/docs/guide.md"; ln -s ../src/app.py "$c_m/docs/guide.md"; git_c "$c_m" add docs/guide.md ;;
    sym-test) rm -f "$c_m/tests/test_app.py"; ln -s ../src/app.py "$c_m/tests/test_app.py"; git_c "$c_m" add tests/test_app.py ;;
    exec-doc) chmod +x "$c_m/README.md"; git_c "$c_m" add README.md ;;
  esac
  git_c "$c_m" commit -q -m "mode change $mode_case"
  h_b="$(git -C "$c_m" rev-parse HEAD)"
  "$GL" carry "carry/mode_$mode_case" 1 "$h_a" "$h_b" --repo-dir "$c_m" >/dev/null
  check "unsafe mode ($mode_case) invalidates all five gates" \
    "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__mode_${mode_case}/1.json")" '[]'
done

c_ren="$TMP/carry-rename"
init_carry_repo "$c_ren"
h1="$(git -C "$c_ren" rev-parse HEAD)"
record_five_gates carry/rename 1 "$h1"
git -C "$c_ren" mv src/app.py docs/moved.md
git_c "$c_ren" commit -q -m "rename src to new doc"
h2="$(git -C "$c_ren" rev-parse HEAD)"
"$GL" carry carry/rename 1 "$h1" "$h2" --repo-dir "$c_ren" >/dev/null
check "renaming source file to docs/moved.md invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__rename/1.json")" '[]'

c_reb="$TMP/carry-rebase-clean"
init_carry_repo "$c_reb"
h1="$(git -C "$c_reb" rev-parse HEAD)"
record_five_gates carry/rebclean 1 "$h1"
git -C "$c_reb" checkout -q main
printf 'unrelated\n' >"$c_reb/other.txt"
git_c "$c_reb" add other.txt
git_c "$c_reb" commit -q -m "unrelated main commit"
git -C "$c_reb" checkout -q feature/carry
git_c "$c_reb" rebase -q main
h2="$(git -C "$c_reb" rev-parse HEAD)"
"$GL" carry carry/rebclean 1 "$h1" "$h2" --repo-dir "$c_reb" >/dev/null
check "REBASE_IDENTICAL onto clean base carries all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__rebclean/1.json")" '["code-health","oss-reviewer","pr-reviewer","readme-writer","security-review"]'
check "REBASE_IDENTICAL sets carry_reason to rebase-identical" \
  "$(jq -r '.gates["oss-reviewer"].carry_reason' "$GATE_LEDGER_ROOT/carry__rebclean/1.json")" "rebase-identical"
check "REBASE_IDENTICAL passes gate-ledger check immediately" \
  "$("$GL" check carry/rebclean 1 "$h2" --repo-dir "$c_reb" >/dev/null 2>&1; echo $?)" "0"

reb_i=0
for base_trigger in .github/workflows/new.yml DEV_PROCESS.md dev_process.md .GitHub/workflows/ci.yml; do
  reb_i=$((reb_i + 1))
  bt_s="r${reb_i}"
  c_rbad="$TMP/carry-reb-$bt_s"
  init_carry_repo "$c_rbad"
  h_a="$(git -C "$c_rbad" rev-parse HEAD)"
  record_five_gates "carry/reb_$bt_s" 1 "$h_a"
  git -C "$c_rbad" checkout -q main
  mkdir -p "$c_rbad/$(dirname "$base_trigger")"
  printf 'name: extra\n' >"$c_rbad/$base_trigger"
  git_c "$c_rbad" add "$base_trigger"
  git_c "$c_rbad" commit -q -m "base adds $base_trigger"
  git -C "$c_rbad" checkout -q feature/carry
  git_c "$c_rbad" rebase -q main
  h_b="$(git -C "$c_rbad" rev-parse HEAD)"
  "$GL" carry "carry/reb_$bt_s" 1 "$h_a" "$h_b" --repo-dir "$c_rbad" >/dev/null
  check "rebase onto base modifying $base_trigger invalidates all five gates" \
    "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__reb_${bt_s}/1.json")" '[]'
done

c_rovl="$TMP/carry-rebase-overlap"
init_carry_repo "$c_rovl"
h1="$(git -C "$c_rovl" rev-parse HEAD)"
record_five_gates carry/rebovl 1 "$h1"
git -C "$c_rovl" checkout -q main
printf 'print("main-edit")\n' >"$c_rovl/src/app.py"
git_c "$c_rovl" commit -q -am "main modifies src/app.py"
git -C "$c_rovl" checkout -q feature/carry
git_c "$c_rovl" rebase -q -X theirs main
h2="$(git -C "$c_rovl" rev-parse HEAD)"
"$GL" carry carry/rebovl 1 "$h1" "$h2" --repo-dir "$c_rovl" >/dev/null
check "rebase overwriting base edit to PR file invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__rebovl/1.json")" '[]'

c_rmov="$TMP/carry-rebase-moved-doc"
init_carry_repo "$c_rmov"
h1="$(git -C "$c_rmov" rev-parse HEAD)"
record_five_gates carry/rebmov 1 "$h1"
git -C "$c_rmov" checkout -q main
printf '# Base note\n' >"$c_rmov/docs/base-note.md"
git_c "$c_rmov" add docs/base-note.md
git_c "$c_rmov" commit -q -m "base adds docs/base-note.md"
git -C "$c_rmov" checkout -q feature/carry
git_c "$c_rmov" rebase -q main
printf 'PR doc edit\n' >>"$c_rmov/README.md"
git_c "$c_rmov" commit -q -am "doc edit after rebase"
h2="$(git -C "$c_rmov" rev-parse HEAD)"
"$GL" carry carry/rebmov 1 "$h1" "$h2" --repo-dir "$c_rmov" >/dev/null
check "moved-base non-identical PURE_DOCS edit invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__rebmov/1.json")" '[]'

c_chain="$TMP/carry-chain"
init_carry_repo "$c_chain"
h1="$(git -C "$c_chain" rev-parse HEAD)"
record_five_gates carry/chain 1 "$h1"
printf 'def test_more(): pass\n' >>"$c_chain/tests/test_app.py"
git_c "$c_chain" commit -q -am "step 2 tests"
h2="$(git -C "$c_chain" rev-parse HEAD)"
"$GL" carry carry/chain 1 "$h1" "$h2" --repo-dir "$c_chain" >/dev/null
printf 'More docs\n' >>"$c_chain/README.md"
git_c "$c_chain" commit -q -am "step 3 docs"
h3="$(git -C "$c_chain" rev-parse HEAD)"
"$GL" carry carry/chain 1 "$h2" "$h3" --repo-dir "$c_chain" >/dev/null
check "chained TESTS_ONLY -> PURE_DOCS keeps only security-review" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__chain/1.json")" '["security-review"]'
check "chained carry preserves original reviewed_head and records combined carry_reason" \
  "$(jq -r '[.gates["security-review"].reviewed_head, .gates["security-review"].carried_from, .gates["security-review"].carry_reason] | join("|")' "$GATE_LEDGER_ROOT/carry__chain/1.json")" \
  "$h1|$h2|pure-docs+tests-only"

c_bypass="$TMP/carry-bypass"
init_carry_repo "$c_bypass"
h1="$(git -C "$c_bypass" rev-parse HEAD)"
record_five_gates carry/bypass 1 "$h1"
printf 'def test_more(): pass\n' >>"$c_bypass/tests/test_app.py"
git_c "$c_bypass" commit -q -am "step 2 tests"
h2="$(git -C "$c_bypass" rev-parse HEAD)"
"$GL" carry carry/bypass 1 "$h1" "$h2" --repo-dir "$c_bypass" >/dev/null
printf 'print("v3")\n' >"$c_bypass/src/app.py"
git_c "$c_bypass" commit -q -am "step 3 code"
h3="$(git -C "$c_bypass" rev-parse HEAD)"
"$GL" carry carry/bypass 1 "$h2" "$h3" --repo-dir "$c_bypass" >/dev/null
check "chained TESTS_ONLY -> CODE invalidates all gates (no transitive bypass)" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__bypass/1.json")" '[]'

c_dp="$TMP/carry-docpaths"
init_carry_repo "$c_dp"
cat >"$c_dp/DEV_PROCESS.md" <<'MD'
---
tracker: none
host: none
workspace: branch-in-place
merge_method: merge
doc_paths: docs/**/*.md, DEV_PROCESS.md, skills/**, src/*.py
---
MD
git_c "$c_dp" add DEV_PROCESS.md
git_c "$c_dp" commit -q -m "add doc_paths config"
h1="$(git -C "$c_dp" rev-parse HEAD)"
record_five_gates carry/docpaths 1 "$h1"
printf 'More guide\n' >>"$c_dp/docs/guide.md"
git_c "$c_dp" commit -q -am "edit docs/guide.md"
h2="$(git -C "$c_dp" rev-parse HEAD)"
"$GL" carry carry/docpaths 1 "$h1" "$h2" --repo-dir "$c_dp" >/dev/null
check "doc_paths allows matching default doc (docs/guide.md)" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__docpaths/1.json")" '["code-health","pr-reviewer","security-review"]'

record_five_gates carry/docpaths 2 "$h2"
printf 'Root readme\n' >>"$c_dp/README.md"
git_c "$c_dp" commit -q -am "edit README.md excluded by doc_paths"
h3="$(git -C "$c_dp" rev-parse HEAD)"
"$GL" carry carry/docpaths 2 "$h2" "$h3" --repo-dir "$c_dp" >/dev/null
check "doc_paths narrows out README.md when not listed" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__docpaths/2.json")" '[]'

record_five_gates carry/docpaths 3 "$h3"
mkdir -p "$c_dp/skills/tpm"
printf '# skill\n' >"$c_dp/skills/tpm/SKILL.md"
git_c "$c_dp" add skills/tpm/SKILL.md
git_c "$c_dp" commit -q -m "edit skills/tpm/SKILL.md"
h4="$(git -C "$c_dp" rev-parse HEAD)"
"$GL" carry carry/docpaths 3 "$h3" "$h4" --repo-dir "$c_dp" >/dev/null
check "doc_paths cannot widen to control-plane skills/**" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__docpaths/3.json")" '[]'

record_five_gates carry/docpaths 4 "$h4"
printf 'print("v4")\n' >"$c_dp/src/app.py"
git_c "$c_dp" commit -q -am "edit src/app.py"
h5="$(git -C "$c_dp" rev-parse HEAD)"
"$GL" carry carry/docpaths 4 "$h4" "$h5" --repo-dir "$c_dp" >/dev/null
check "doc_paths cannot widen to src/*.py" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__docpaths/4.json")" '[]'

c_redos="$TMP/carry-redos"
init_carry_repo "$c_redos"
printf -- '---\ntracker: none\nhost: none\nworkspace: branch-in-place\nmerge_method: merge\ndoc_paths: %s\n---\n' \
  "$(printf '**/%.0s' {1..24})nomatch.md" >"$c_redos/DEV_PROCESS.md"
git_c "$c_redos" add DEV_PROCESS.md
git_c "$c_redos" commit -q -m "pathological doc_paths"
h_r1="$(git -C "$c_redos" rev-parse HEAD)"
record_five_gates carry/redos 1 "$h_r1"
mkdir -p "$c_redos/docs/a/b/c/d/e/f/g/h/i/j"
printf 'deep doc\n' >"$c_redos/docs/a/b/c/d/e/f/g/h/i/j/deep.md"
git_c "$c_redos" add docs/a/b/c/d/e/f/g/h/i/j/deep.md
git_c "$c_redos" commit -q -m "add deep doc"
h_r2="$(git -C "$c_redos" rev-parse HEAD)"
check "24 repeated **/ segments in doc_paths finishes within 2s" \
  "$(perl -e 'alarm 2; exec @ARGV' -- "$GL" carry carry/redos 1 "$h_r1" "$h_r2" --repo-dir "$c_redos" >/dev/null 2>&1; echo $?)" "0"
check "non-matching pathological doc_paths fails closed" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__redos/1.json")" '[]'

c_val="$TMP/carry-val"
init_carry_repo "$c_val"
h1="$(git -C "$c_val" rev-parse HEAD)"
"$GL" record carry/val 1 pr-reviewer FAIL 1 "$h1" sonnet >/dev/null
"$GL" record carry/val 1 code-health PASS 1 "$h1" sonnet >/dev/null
"$GL" record carry/val 1 security-review BLOCKED 0 "$h1" opus >/dev/null
"$GL" record carry/val 1 oss-reviewer PASS 0 "$h1" sonnet >/dev/null
"$GL" record carry/val 1 readme-writer PASS 0 "$h1" sonnet >/dev/null
printf 'Doc change\n' >>"$c_val/README.md"
git_c "$c_val" commit -q -am "doc edit"
h2="$(git -C "$c_val" rev-parse HEAD)"
"$GL" carry carry/val 1 "$h1" "$h2" --repo-dir "$c_val" >/dev/null
check "FAIL, BLOCKED, and findings>0 entries are never carried" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__val/1.json")" '[]'

record_five_gates carry/val 2 "$h1"
val2_hist="$GATE_LEDGER_ROOT/carry__val/2.history.jsonl"
val2_hist_before="$(wc -l <"$val2_hist" | tr -d ' ')"
check "carry fails closed on self-carry (old-head == new-head)" \
  "$("$GL" carry carry/val 2 "$h1" "$h1" --repo-dir "$c_val" >/dev/null 2>&1; echo $?)" "1"
check "self-carry leaves history untouched" \
  "$(wc -l <"$val2_hist" | tr -d ' ')" "$val2_hist_before"
check "carry fails closed on wrong old-head" \
  "$("$GL" carry carry/val 2 "$h2" "$h1" --repo-dir "$c_val" >/dev/null 2>&1; echo $?)" "1"
check "carry fails closed on invalid new-head SHA" \
  "$("$GL" carry carry/val 2 "$h1" deadbeefdeadbeefdeadbeefdeadbeefdeadbeef --repo-dir "$c_val" >/dev/null 2>&1; echo $?)" "1"
check "carry fails closed on leading-dash ref" \
  "$("$GL" carry carry/val 2 "$h1" --version --repo-dir "$c_val" >/dev/null 2>&1; echo $?)" "2"
check "carry fails closed on missing ledger" \
  "$("$GL" carry carry/val 99 "$h1" "$h2" --repo-dir "$c_val" >/dev/null 2>&1; echo $?)" "1"
check "carry fails closed on non-git --repo-dir" \
  "$("$GL" carry carry/val 2 "$h1" "$h2" --repo-dir "$TMP" >/dev/null 2>&1; echo $?)" "2"
check "failed carry leaves existing ledger head untouched" \
  "$(jq -r .head "$GATE_LEDGER_ROOT/carry__val/2.json")" "$h1"

# Direct record at new head without carry still resets all other gates.
"$GL" record carry/val 2 pr-reviewer PASS 0 "$h2" sonnet >/dev/null
check "direct record at new head without carry wipes all other gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__val/2.json")" '["pr-reviewer"]'

# Legacy ledger entry without reviewed_head defaults to old-head on carry.
record_five_gates carry/legacy 1 "$h1"
jq 'del(.gates["security-review"].reviewed_head)' "$GATE_LEDGER_ROOT/carry__legacy/1.json" >"$TMP/leg.json"
mv "$TMP/leg.json" "$GATE_LEDGER_ROOT/carry__legacy/1.json"
"$GL" carry carry/legacy 1 "$h1" "$h2" --repo-dir "$c_val" >/dev/null
check "legacy ledger entry without reviewed_head carries cleanly" \
  "$(jq -r '.gates["security-review"].reviewed_head' "$GATE_LEDGER_ROOT/carry__legacy/1.json")" "$h1"

st_root="$TMP/stats-carry-root"
mkdir -p "$st_root/st__repo"
printf '{"repo":"st/repo","id":"1","head":"%s","gate":"pr-reviewer","verdict":"PASS","findings":0,"model":"sonnet","at":"2026-01-01T00:00:00Z"}\n' "$h1" \
  >"$st_root/st__repo/1.history.jsonl"
GATE_LEDGER_ROOT="$st_root" record_five_gates st/repo 1 "$h1"
GATE_LEDGER_ROOT="$st_root" "$GL" carry st/repo 1 "$h1" "$h2" --repo-dir "$c_val" >/dev/null
st_out="$(GATE_LEDGER_ROOT="$st_root" "$GL" stats st/repo)"
check "stats counts legacy history line without carried key as fresh plus carried entries" \
  "$(grep -c "$(tab pr-reviewer 3 2 1 0 0)" <<<"$st_out"):$(grep -c "$(tab code-health 2 1 1 0 0)" <<<"$st_out"):$(grep -c "$(tab oss-reviewer 1 1 0 0 0)" <<<"$st_out"):$(grep -c "$(tab st/repo 1 2 9 6 3 0)" <<<"$st_out")" \
  "1:1:1:1"

c_magic="$TMP/carry-pathspec-magic"
init_carry_repo "$c_magic"
printf 'x = 1\n' >"$c_magic/:(top)evil.py"
git_c "$c_magic" add -- ":(literal):(top)evil.py"
git_c "$c_magic" commit -q -m "add pathspec-magic file"
h_m1="$(git -C "$c_magic" rev-parse HEAD)"
record_five_gates carry/magic 1 "$h_m1"
printf 'x = 2\n' >"$c_magic/:(top)evil.py"
git_c "$c_magic" add -- ":(literal):(top)evil.py"
git_c "$c_magic" commit -q -m "modify pathspec-magic file"
h_m2="$(git -C "$c_magic" rev-parse HEAD)"
"$GL" carry carry/magic 1 "$h_m1" "$h_m2" --repo-dir "$c_magic" >/dev/null
check "modifying pathspec-magic filename invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__magic/1.json")" '[]'

c_bren="$TMP/carry-base-rename"
init_carry_repo "$c_bren"
git -C "$c_bren" checkout -q main
printf -- '---\ntracker: none\nhost: none\nworkspace: branch-in-place\nmerge_method: merge\n---\n' >"$c_bren/DEV_PROCESS.md"
git_c "$c_bren" add DEV_PROCESS.md
git_c "$c_bren" commit -q -m "add DEV_PROCESS.md on main"
git -C "$c_bren" checkout -q feature/carry
git_c "$c_bren" rebase -q main
h_br1="$(git -C "$c_bren" rev-parse HEAD)"
record_five_gates carry/baseren 1 "$h_br1"
git -C "$c_bren" checkout -q main
git -C "$c_bren" mv DEV_PROCESS.md archived.txt
git_c "$c_bren" commit -q -m "rename DEV_PROCESS.md on main"
git -C "$c_bren" checkout -q feature/carry
git_c "$c_bren" rebase -q main
h_br2="$(git -C "$c_bren" rev-parse HEAD)"
"$GL" carry carry/baseren 1 "$h_br1" "$h_br2" --repo-dir "$c_bren" >/dev/null
check "base-branch rename of DEV_PROCESS.md invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__baseren/1.json")" '[]'

c_dren="$TMP/carry-doc-rename"
init_carry_repo "$c_dren"
h_dr1="$(git -C "$c_dren" rev-parse HEAD)"
record_five_gates carry/docren 1 "$h_dr1"
git -C "$c_dren" mv docs/guide.md docs/guide-v2.md
git_c "$c_dren" commit -q -m "rename pure doc"
h_dr2="$(git -C "$c_dren" rev-parse HEAD)"
"$GL" carry carry/docren 1 "$h_dr1" "$h_dr2" --repo-dir "$c_dren" >/dev/null
check "same-base PURE_DOCS rename carries pr-reviewer, code-health, security-review" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__docren/1.json")" '["code-health","pr-reviewer","security-review"]'

c_del="$TMP/carry-file-del"
init_carry_repo "$c_del"
printf 'y = 1\n' >"$c_del/src/other.py"
git_c "$c_del" add src/other.py
git_c "$c_del" commit -q -m "add src/other.py"
h_d1="$(git -C "$c_del" rev-parse HEAD)"
record_five_gates carry/del 1 "$h_d1"
git -C "$c_del" rm -q src/other.py
git_c "$c_del" commit -q -m "delete src/other.py"
h_d2="$(git -C "$c_del" rev-parse HEAD)"
"$GL" carry carry/del 1 "$h_d1" "$h_d2" --repo-dir "$c_del" >/dev/null
check "deleting source file invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__del/1.json")" '[]'

for dm_case in sym-to-reg exec-to-reg; do
  c_dm="$TMP/carry-oldmode-$dm_case"
  init_carry_repo "$c_dm"
  if [[ "$dm_case" == sym-to-reg ]]; then
    rm -f "$c_dm/docs/guide.md"
    ln -s ../src/app.py "$c_dm/docs/guide.md"
    git_c "$c_dm" add docs/guide.md
  else
    chmod +x "$c_dm/README.md"
    git_c "$c_dm" add README.md
  fi
  git_c "$c_dm" commit -q -m "seed $dm_case"
  h_dm1="$(git -C "$c_dm" rev-parse HEAD)"
  record_five_gates "carry/dm_$dm_case" 1 "$h_dm1"
  if [[ "$dm_case" == sym-to-reg ]]; then
    rm -f "$c_dm/docs/guide.md"
    printf '# Regular doc\n' >"$c_dm/docs/guide.md"
    git_c "$c_dm" add docs/guide.md
  else
    chmod -x "$c_dm/README.md"
    git_c "$c_dm" add README.md
  fi
  git_c "$c_dm" commit -q -m "downgrade $dm_case"
  h_dm2="$(git -C "$c_dm" rev-parse HEAD)"
  "$GL" carry "carry/dm_$dm_case" 1 "$h_dm1" "$h_dm2" --repo-dir "$c_dm" >/dev/null
  check "old_mode downgrade ($dm_case) invalidates all five gates" \
    "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__dm_${dm_case}/1.json")" '[]'
done

c_pcarry="$TMP/carry-profile-preserve"
init_carry_repo "$c_pcarry"
printf -- '---\ntracker: none\nhost: none\nworkspace: branch-in-place\nmerge_method: merge\nprofile: mvp\n---\n' >"$c_pcarry/DEV_PROCESS.md"
git_c "$c_pcarry" add DEV_PROCESS.md
git_c "$c_pcarry" commit -q -m "set mvp profile"
h_p1="$(git -C "$c_pcarry" rev-parse HEAD)"
"$GL" record carry/prof 1 pr-reviewer PASS 0 "$h_p1" sonnet --repo-dir "$c_pcarry" >/dev/null
"$GL" record carry/prof 1 security-review PASS 0 "$h_p1" opus --repo-dir "$c_pcarry" >/dev/null
printf 'Updated\n' >>"$c_pcarry/README.md"
git_c "$c_pcarry" commit -q -am "doc edit"
h_p2="$(git -C "$c_pcarry" rev-parse HEAD)"
"$GL" carry carry/prof 1 "$h_p1" "$h_p2" --repo-dir "$c_pcarry" >/dev/null
check "carry preserves profile on ledger and carried history entries" \
  "$(jq -r .profile "$GATE_LEDGER_ROOT/carry__prof/1.json")|$(tail -1 "$GATE_LEDGER_ROOT/carry__prof/1.history.jsonl" | jq -r .profile)" "mvp|mvp"

c_bintest="$TMP/carry-bin-test"
init_carry_repo "$c_bintest"
h_bt1="$(git -C "$c_bintest" rev-parse HEAD)"
record_five_gates carry/bintest 1 "$h_bt1"
mkdir -p "$c_bintest/bin"
printf '#!/bin/sh\nexit 0\n' >"$c_bintest/bin/test"
chmod +x "$c_bintest/bin/test"
git_c "$c_bintest" add bin/test
git_c "$c_bintest" commit -q -m "add executable bin/test"
h_bt2="$(git -C "$c_bintest" rev-parse HEAD)"
"$GL" carry carry/bintest 1 "$h_bt1" "$h_bt2" --repo-dir "$c_bintest" >/dev/null
check "executable bin/test classifies as CODE_OR_CONFIG and invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__bintest/1.json")" '[]'

c_rtests="$TMP/carry-root-tests"
init_carry_repo "$c_rtests"
git_c "$c_rtests" rm -rq tests
git_c "$c_rtests" commit -q -m "drop tests dir"
h_rt1="$(git -C "$c_rtests" rev-parse HEAD)"
record_five_gates carry/rtests 1 "$h_rt1"
printf 'not a directory\n' >"$c_rtests/tests"
git_c "$c_rtests" add tests
git_c "$c_rtests" commit -q -m "add root tests file"
h_rt2="$(git -C "$c_rtests" rev-parse HEAD)"
"$GL" carry carry/rtests 1 "$h_rt1" "$h_rt2" --repo-dir "$c_rtests" >/dev/null
check "root tests file classifies as CODE_OR_CONFIG and invalidates all five gates" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__rtests/1.json")" '[]'

c_tdirs="$TMP/carry-test-dirs"
init_carry_repo "$c_tdirs"
h_td1="$(git -C "$c_tdirs" rev-parse HEAD)"
record_five_gates carry/tdirs 1 "$h_td1"
printf 'x = 1\n' >"$c_tdirs/tests/helper.py"
git_c "$c_tdirs" add tests/helper.py
git_c "$c_tdirs" commit -q -m "add tests/helper.py"
h_td2="$(git -C "$c_tdirs" rev-parse HEAD)"
"$GL" carry carry/tdirs 1 "$h_td1" "$h_td2" --repo-dir "$c_tdirs" >/dev/null
check "tests/helper.py carries security-review and readme-writer" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__tdirs/1.json")" '["readme-writer","security-review"]'
record_five_gates carry/tdirs 2 "$h_td2"
mkdir -p "$c_tdirs/test" "$c_tdirs/a/test/b"
printf 'y = 1\n' >"$c_tdirs/test/a.py"
printf 'z = 1\n' >"$c_tdirs/a/test/b/c.py"
git_c "$c_tdirs" add test/a.py a/test/b/c.py
git_c "$c_tdirs" commit -q -m "add test/a.py and a/test/b/c.py"
h_td3="$(git -C "$c_tdirs" rev-parse HEAD)"
"$GL" carry carry/tdirs 2 "$h_td2" "$h_td3" --repo-dir "$c_tdirs" >/dev/null
check "test/a.py and a/test/b/c.py carry security-review and readme-writer" \
  "$(jq -c '.gates | keys' "$GATE_LEDGER_ROOT/carry__tdirs/2.json")" '["readme-writer","security-review"]'

echo "$pass passed, $fail failed"
(( fail == 0 ))
