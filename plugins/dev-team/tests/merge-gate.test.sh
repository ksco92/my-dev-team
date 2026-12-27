#!/usr/bin/env bash
# Tests for hooks/merge-gate.sh and hooks/attribution-guard.sh, fed hook-shaped JSON on stdin with
# a stub gh on PATH. Run: bash plugins/dev-team/tests/merge-gate.test.sh
set -uo pipefail

PLUGIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unset DEV_TEAM_HOME XDG_CONFIG_HOME
export GATE_LEDGER_ROOT="$TMP/ledger"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
LEDGER="$PLUGIN/bin/gate-ledger"
on_main="$TMP/on-main"
on_feature="$TMP/on-feature"
fresh="$TMP/fresh"
# An empty fixture path would point `git -C ""` at the caller's repository.
for fixture in PLUGIN TMP on_main on_feature fresh; do
  [[ -n "${!fixture}" && "${!fixture}" == /* ]] || { echo "fixture path $fixture is empty or relative" >&2; exit 1; }
done
STUB_HEAD=0123456789abcdef0123456789abcdef01234567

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

mkdir -p "$TMP/bin"
cat >"$TMP/bin/gh" <<SH
#!/usr/bin/env bash
case "\$1 \$2" in
  "repo view") echo "none of the git remotes point to a known GitHub host" >&2; exit 1 ;;
  "pr view") (( \${STUB_PR_VIEW_RC:-0} == 0 )) && printf '%s\n' "$STUB_HEAD"; exit "\${STUB_PR_VIEW_RC:-0}" ;;
  "pr checks")
    if [[ -n "\${STUB_PR_CHECKS_OUT+x}" ]]; then
      printf '%s\n' "\$STUB_PR_CHECKS_OUT"
    else
      printf '%s\n' '[{"name":"validate","bucket":"pass"}]'
    fi
    exit "\${STUB_PR_CHECKS_RC:-0}"
    ;;
  *) exit 1 ;;
esac
SH
chmod +x "$TMP/bin/gh"

# Prints "<exit> <permissionDecisionReason>".
run() {
  local hook="$1" cmd="$2" cwd="$3" out rc
  shift 3
  out="$(jq -n --arg c "$cmd" --arg d "$cwd" '{tool_input: {command: $c}, cwd: $d}' \
    | env "$@" PATH="$TMP/bin:$PATH" bash "$PLUGIN/hooks/$hook" 2>/dev/null)"
  rc=$?
  printf '%s %s' "$rc" "$(jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$out" 2>/dev/null)"
}
gate() { run merge-gate.sh "$@"; }
record_five() {
  local repo="$1" id="$2" head="$3" g
  shift 3
  for g in pr-reviewer code-health oss-reviewer security-review readme-writer; do
    "$@" "$LEDGER" record "$repo" "$id" "$g" PASS 0 "$head" sonnet >/dev/null
  done
}

git_t() { git -C "$1" -c user.name=t -c user.email=t@t "${@:2}"; }
for repo in "$on_main" "$on_feature"; do
  mkdir -p "$repo"
  git -C "$repo" init -q -b main
  git_t "$repo" commit -q --allow-empty -m base
  git -C "$repo" checkout -qb feature/x
  git_t "$repo" commit -q --allow-empty -m change
done
git -C "$on_main" checkout -q main
git -C "$on_main" branch other
git -C "$on_main" remote add origin "$on_feature"
git -C "$on_main" fetch -q origin
printf 'Merge feature/x\n' >"$TMP/msg"
upstream() { git -C "$on_main" branch -q -u "$1" main; }

combined="merge-gate: run the merge or pull as its own command, from the repository's working directory (or, for a merge, with git -C <repository>), on the branch already checked out there; one in the same command as a cd, pushd, worktree add, checkout, switch, or rebase, or redirected with --git-dir, --work-tree, GIT_DIR, GIT_WORK_TREE, env -C, or (for a pull) -C, or run in a subshell or command substitution, is not accepted."
denied_combined() { check "$1 is denied" "$(gate "$1" "$2")" "2 $combined"; }
denied_combined 'git checkout main && git merge feature/x' "$on_feature"
denied_combined 'git switch main; git merge feature/x' "$on_feature"
denied_combined 'git checkout -B master && git merge feature/x' "$on_feature"
denied_combined 'git checkout "main" && git merge feature/x' "$on_feature"
denied_combined "git checkout 'main' && git merge feature/x" "$on_feature"
denied_combined 'git switch - && git merge feature/x' "$on_feature"
denied_combined 'git checkout @{-1} && git merge feature/x' "$on_feature"
denied_combined 'git switch @{-1}; git merge feature/x' "$on_feature"
denied_combined 'git switch "@{-1}"; git merge feature/x' "$on_feature"
denied_combined 'git rebase feature/x main && git merge feature/x' "$on_feature"
denied_combined "cd $on_main && git merge feature/x" "$TMP"
denied_combined "cd $on_main && git merge feature/x" "$on_feature"
denied_combined "(cd $on_main; git merge feature/x)" "$TMP"
denied_combined "pushd $on_main && git merge feature/x" "$TMP"
denied_combined "git worktree add $TMP/wt main && cd $TMP/wt && git merge feature/x" "$on_feature"
denied_combined "git worktree add $TMP/wt main && git merge feature/x" "$on_feature"
denied_combined "cd $on_main
git merge feature/x" "$TMP"
denied_combined "git worktree add $TMP/wt main
git merge feature/x" "$on_feature"
denied_combined "cd $on_main && git -C $on_main merge feature/x" "$TMP"
denied_combined "GIT_DIR=$on_main/.git git -C $on_main merge feature/x" "$on_feature"
denied_combined "git -C $on_main --git-dir=$on_main/.git merge feature/x" "$TMP"
denied_combined "(git -C $on_main merge feature/x)" "$TMP"
denied_combined "git -C $on_feature checkout main && git -C $on_feature merge feature/x" "$TMP"
denied_combined "git --git-dir=$on_main/.git --work-tree=$on_main merge feature/x" "$TMP"
denied_combined "GIT_DIR=$on_main/.git git merge feature/x" "$on_feature"
denied_combined "GIT_WORK_TREE=$on_main git merge feature/x" "$on_feature"
denied_combined "export GIT_DIR=$on_main/.git; git merge feature/x" "$on_feature"
denied_combined "env 'GIT_DIR=$on_main/.git' git merge feature/x" "$on_feature"
denied_combined "export \"GIT_DIR=$on_main/.git\"; git merge feature/x" "$on_feature"
denied_combined "env -C $on_main git merge feature/x" "$on_feature"
denied_combined "env -iC $on_main git merge feature/x" "$on_feature"
denied_combined "cd $on_main && git pull . feature/x" "$TMP"
denied_combined "git -C $on_main pull . feature/x" "$TMP"
check "a checkout of main alone is allowed" "$(gate 'git checkout main' "$on_feature")" "0 "
check "a checkout of main-like branch with a merge is not the combined shape" \
  "$(gate 'git checkout main-next && git merge feature/x' "$on_feature")" "0 "
check "git -C <dir> merge-base is allowed" "$(gate "git -C $on_main merge-base main feature/x" "$TMP")" "0 "

check "merge from a cwd that is not a repository is denied" "$(gate 'git merge feature/x' "$TMP")" \
  "2 merge-gate: the directory '$TMP' is not a git repository, so the merge target cannot be read; run the merge from the repository's working directory or with git -C <repository>."
check "merge on a feature branch is allowed" "$(gate 'git merge main' "$on_feature")" "0 "
check "a -C merge into a feature branch from another repository is allowed" "$(gate "git -C $on_feature merge main" "$on_main")" "0 "
check "a -C merge into a feature branch from no repository is allowed" \
  "$(gate "git --no-pager -C \"$on_feature\" merge --ff-only main" "$TMP")" "0 "
check "a relative -C merge into a feature branch is allowed" "$(gate 'git -C on-feature merge main' "$TMP")" "0 "
check "an escaped -C directory is allowed" "$(gate 'git -C on\-feature merge main' "$TMP")" "0 "
# shellcheck disable=SC2016 # the substitution is the command under test
for dir in "$TMP/missing" "$TMP" '$(pwd)' "'\$(pwd)'" "'~/on-feature'"; do
  check "a -C merge into '$dir' is denied" "$(gate "git -C $dir merge main" "$TMP")" \
    "2 merge-gate: the merge's -C directory '$dir' is not a literal path to a git repository, so the merge target cannot be read; name an existing repository."
done
check "a -C glued to its directory is denied" "$(gate "git -C$on_feature merge main" "$on_main" | grep -cF "merge-gate: the merge's -C directory '-C$on_feature'")" "1"
unparsed="2 merge-gate: the git options before this -C merge cannot be parsed, so its target cannot be read; write it as git -C <dir> merge <branch>, joining any option to its value with =."
for cmd in "git -C \$(dirname \$(echo $on_main/x)) merge feature/x" "git -C $on_main --attr-source HEAD merge feature/x"; do
  check "'$cmd' is denied as unparsed" "$(gate "$cmd" "$TMP")" "$unparsed"
done
check "a merge with two -C is denied" "$(gate "git -C $TMP -C on-feature merge main" "$TMP")" \
  "2 merge-gate: pass one -C per merge; a merge with several is not accepted."
c_forms=("git -C $on_main" "git -C \"$on_main\"" "git -c k=v -C $on_main" "git --no-pager -C '$on_main'")
for prefix in "${c_forms[@]}"; do
  for dir in "$TMP" "$on_feature"; do
    check "'$prefix merge feature/x' from $dir without a ledger names the unproven gates" \
      "$(gate "$prefix merge feature/x" "$dir" | grep -c 'review gates not proven for feature/x')" "1"
  done
done
# shellcheck disable=SC2016 # the $(...) inside a -c value is part of the command under test
option_forms=('git -c k=v' 'git --no-pager' 'git -c "user.name=a b"' "git -c user.name='a b'" 'git -c k=v\ w' 'git -c k=$(echo v)' 'git --attr-source=HEAD')
for prefix in git "${option_forms[@]}"; do
  out="$(gate "$prefix merge feature/x" "$on_main")"
  check "'$prefix merge feature/x' on main without a ledger is denied" "${out%% *}" "2"
  check "'$prefix merge feature/x' denial names the unproven gates" "$(grep -c 'review gates not proven for feature/x' <<<"$out")" "1"
done
out="$(gate 'git merge -' "$on_main")"
check "'git merge -' on main without a ledger is denied" "${out%% *}" "2"
check "'git merge -' is gated on the previous branch" "$(grep -c 'review gates not proven for feature/x' <<<"$out")" "1"
repo_key="$(git -C "$on_main" rev-parse --show-toplevel)"
branch_head="$(git -C "$on_main" rev-parse feature/x)"
record_five "$repo_key" feature/x "$branch_head"
for prefix in git "${option_forms[@]}"; do
  check "'$prefix merge feature/x' on main with five PASS at the head is allowed" "$(gate "$prefix merge feature/x" "$on_main")" "0 "
done
for prefix in "${c_forms[@]}"; do
  for dir in "$TMP" "$on_feature"; do
    check "'$prefix merge feature/x' from $dir with five PASS at the head is allowed" "$(gate "$prefix merge feature/x" "$dir")" "0 "
  done
done
check "a -C 'merge -' with five PASS on the previous branch is allowed" "$(gate "git -C $on_main merge -" "$TMP")" "0 "
for cmd in 'git merge -' "git merge --no-ff feature/x -F $TMP/msg" 'git merge -m "Merge feature/x" feature/x' 'git merge -X theirs feature/x' \
  "git merge --no-ff feature/x -F \"\$(git rev-parse --git-common-dir)/changes/feature/x.md\""; do
  check "'$cmd' on main with five PASS at the head is allowed" "$(gate "$cmd" "$on_main")" "0 "
done

check "a merge of two branches is denied" "$(gate 'git merge feature/x other' "$on_main")" \
  "2 merge-gate: merge one branch per command, as git merge [options] <branch>; a merge of several branches is not accepted."
segments="2 merge-gate: run one git merge, pull, or push per command; a command with several of them is not accepted."
for cmd in 'git merge other; git merge feature/x' 'git merge other;git merge feature/x' 'git merge;git merge feature/x' 'git pull . x; git pull' \
  'git pull origin x && git pull origin main' 'git pull . x | git pull' 'git push origin evil:main; git push origin x' 'git push origin "evil:main" && git push' \
  'git pull origin main && git merge feature/x' 'git pull . x
git pull'; do
  check "'$cmd' has several gated segments and is denied" "$(gate "$cmd" "$on_main")" "$segments"
done
for cmd in 'git merge evil; git merge-base --fork-point feature/x' 'git merge evil; git merge-base --help'; do
  check "'$cmd' is denied on the merge's own operand" "$(gate "$cmd" "$on_main")" "2 merge-gate: unknown branch 'evil'."
done
check "a merge beside merge-base, merge-tree, merge-file, and push-x is one segment" \
  "$(gate 'git merge-base main feature/x; git merge-tree main feature/x; git merge-file a b c; git push-x; git merge feature/x' "$on_main")" "0 "
for cmd in 'git merge -m feature/x other' 'git merge -s ours other'; do
  out="$(gate "$cmd" "$on_main")"
  check "'$cmd' is denied" "${out%% *}" "2"
  check "'$cmd' gates the real operand" "$(grep -c 'review gates not proven for other' <<<"$out")" "1"
done
check "a merge in a subshell is denied even with five PASS" "$(gate '(git merge feature/x)' "$on_main")" "2 $combined"
# shellcheck disable=SC2016 # the substitution is the command under test
check "a merge in a command substitution is denied even with five PASS" \
  "$(gate 'out=$(git merge feature/x)' "$on_main")" "2 $combined"

no_branch="2 merge-gate: could not determine the branch being merged into main."
upstream other
check "a bare merge; with a local upstream is denied" "$(gate 'git merge; true' "$on_main")" "$no_branch"
check "a bare merge&& with a local upstream is denied" "$(gate 'git merge&&true' "$on_main")" "$no_branch"
upstream origin/main
check "a bare merge with a remote main upstream is allowed" "$(gate 'git merge&&true' "$on_main")" "0 "

pull_denied="2 merge-gate: on main, pull only a remote's main or master (git pull with such an upstream, or git pull <remote> main); fetch, then merge the local branch with git merge <branch> so the ledger is checked."
for cmd in 'git pull' 'git pull --ff-only' 'git pull --rebase' 'git pull --no-rebase' 'git pull -X theirs'; do
  check "bare '$cmd' with a remote main upstream is allowed" "$(gate "$cmd" "$on_main")" "0 "
done
for cmd in 'git pull origin main' 'git pull origin refs/heads/main' 'git pull --ff-only origin main' 'git pull -X theirs origin main'; do
  check "explicit remote main '$cmd' is allowed" "$(gate "$cmd" "$on_main")" "0 "
done
for cmd in 'git pull origin feature/x' 'git pull . feature/x' "git pull $on_feature" 'git pull https://example.com/r.git main' 'git pull --squash'; do
  check "'$cmd' on main is denied" "$(gate "$cmd" "$on_main")" "$pull_denied"
done
upstream other
check "a bare pull with a local upstream is denied" "$(gate 'git pull' "$on_main")" "$pull_denied"
check "a pull on a feature branch is allowed" "$(gate 'git pull . main' "$on_feature")" "0 "

onto="2 merge-gate: pushing 'feature/x' onto main bypasses the PR and its gates; open a PR and merge it with 'gh pr merge' (or 'git merge' on main in a no-remote repo)."
bare_force="2 merge-gate: a force push without a refspec from main pushes main; name the branch to push."
redirected_push="merge-gate: a push run through cd, pushd, -C, --git-dir, GIT_DIR, env -C, or beside a checkout must name its remote and literal refspecs with a non-empty source and a destination that is neither main, master, nor HEAD/@, without delete, --all, or --mirror; run any other push from the repository as its own command."
denied_redirected_push() { check "$1 is denied" "$(gate "$1" "$2")" "2 $redirected_push"; }
denied_redirected_push "git -C $on_main push . feature/x:main" "$TMP"
denied_redirected_push "git --git-dir=$on_main/.git push . feature/x:main" "$TMP"
denied_redirected_push "git -C $on_feature push origin HEAD:main" "$on_main"
denied_redirected_push "cd $on_feature && git push origin HEAD:main" "$on_main"
denied_redirected_push "GIT_DIR=$on_feature/.git git push origin HEAD:main" "$on_main"
denied_redirected_push "git -C $on_main push -f" "$on_feature"
denied_redirected_push "cd $on_feature && git push" "$on_main"
denied_redirected_push "git -C $on_feature push origin main" "$on_main"
denied_redirected_push "git -C $on_feature push origin HEAD" "$on_main"
denied_redirected_push "git -C $on_feature push origin :feature/x" "$on_main"
denied_redirected_push "git -C $on_feature push --delete origin feature/x" "$on_main"
denied_redirected_push "git -C $on_feature push -d origin feature/x" "$on_main"
denied_redirected_push "git -C $on_feature push --all origin" "$on_main"
check "cd <wt> && git push origin 'refs/heads/*' is refused as non-literal" \
  "$(gate "cd $on_feature && git push origin 'refs/heads/*'" "$on_main" | grep -cF "merge-gate: only literal refspecs (<branch> or <src>:<dst>) are accepted;")" "1"
for cmd in "cd $on_feature && git push -u origin feature/x" "git -C $on_feature push -u origin feature/x" \
  "git -C $on_feature push --force-with-lease origin feature/x" "git -C $on_feature push origin feature/x:feature/x"; do
  check "'$cmd' pushes a literal branch other than main and is allowed" "$(gate "$cmd" "$on_main")" "0 "
done
check "a push redirected through > is still parsed" "$(gate 'git push origin feature:main>/dev/null' "$on_feature")" \
  "2 merge-gate: pushing 'feature' onto main bypasses the PR and its gates; open a PR and merge it with 'gh pr merge' (or 'git merge' on main in a no-remote repo)."
for cmd in 'git push
git push -f' 'git push
git push' 'git push
git pull'; do
  check "newline-joined '$cmd' has several gated segments and is denied" "$(gate "$cmd" "$on_main")" "$segments"
done
literal="merge-gate: only literal refspecs (<branch> or <src>:<dst>) are accepted;"
for ref in "'refs/heads/x*:refs/heads/m*'" '-f origin :' "'+refs/heads/*:refs/heads/*'" "--prune origin 'refs/heads/*:refs/heads/*'" "-f origin 'refs/heads/*'"; do
  case "$ref" in -*) cmd="git push $ref" ;; *) cmd="git push origin $ref" ;; esac
  check "'$cmd' is refused as a non-literal refspec" "$(gate "$cmd" "$on_feature" | grep -cF "$literal")" "1"
done
check "a literal branch pair is allowed" "$(gate 'git push origin feature/x:feature/x' "$on_feature")" "0 "
for cmd in 'git push --force-w origin main' 'git push --dele origin main'; do
  check "'$cmd' on main is a force or delete of main" "$(gate "$cmd" "$on_main")" \
    "2 merge-gate: force or delete push to main is refused; main is only ever advanced by a gated merge."
done
check "'git push --mirr origin' is a mirror push" "$(gate 'git push --mirr origin' "$on_main")" \
  "2 merge-gate: git push --mirror rewrites main; push branches and merge through the gated path."
for cmd in 'git push --branches -f origin' 'git push --bran -f origin' 'git push --al -f origin'; do
  check "'$cmd' is a forced --all" "$(gate "$cmd" "$on_feature")" "2 merge-gate: a forced push --all includes main; name the branch to push."
done
for cmd in 'git push --recurse-submodules no origin -f' 'git push -o ci.skip -f origin'; do
  check "'$cmd' on main skips the option value and is a bare force" "$(gate "$cmd" "$on_main")" "$bare_force"
done
for prefix in "${option_forms[@]}"; do
  check "'$prefix push' onto main is denied" "$(gate "$prefix push origin feature/x:main" "$on_feature")" "$onto"
done
for ref in "'feature/x:main'" '"feature/x:main"' 'feature/x:ma\in'; do
  check "a quoted or escaped refspec $ref is denied" "$(gate "git push origin $ref" "$on_feature")" "$onto"
done
check "an empty source onto main is denied" "$(gate 'git push origin :main' "$on_feature")" \
  "2 merge-gate: pushing an empty source onto main deletes it; main is only ever advanced by a gated merge."
check "an empty source onto refs/heads/main is denied" "$(gate 'git push origin :refs/heads/main' "$on_feature")" \
  "2 merge-gate: pushing an empty source onto refs/heads/main deletes it; main is only ever advanced by a gated merge."
check "a bare force push on main is denied" "$(gate 'git push -f' "$on_main")" "$bare_force"
check "a force push to a remote on main is denied" "$(gate 'git push --force origin' "$on_main")" "$bare_force"
check "a mirror push is denied" "$(gate 'git push --mirror' "$on_feature")" \
  "2 merge-gate: git push --mirror rewrites main; push branches and merge through the gated path."
check "a force push of a feature branch is allowed" "$(gate 'git push -f origin feature/x' "$on_feature")" "0 "
check "a bare force push on a feature branch is allowed" "$(gate 'git push -f' "$on_feature")" "0 "
mkdir -p "$fresh" && git -C "$fresh" init -q -b main && git_t "$fresh" commit -q --allow-empty -m base
check "'git merge -' with no previous branch is denied" "$(gate 'git merge -' "$fresh")" \
  "2 merge-gate: no previous branch for 'git merge -'."
check "a push of main onto main is allowed" "$(gate 'git push origin main' "$on_main")" "0 "
check "a push of a feature branch is allowed" "$(gate 'git push origin feature/x' "$on_feature")" "0 "
for cmd in 'git push -uf origin' 'git push -fu origin' 'git push +HEAD'; do
  check "'$cmd' on main is a bare force and is denied" "$(gate "$cmd" "$on_main")" "$bare_force"
done
for cmd in 'git push -f origin HEAD' 'git push origin +HEAD' 'git push -f origin @'; do
  check "'$cmd' on main resolves to main and is denied" "$(gate "$cmd" "$on_main")" \
    "2 merge-gate: force or delete push to main is refused; main is only ever advanced by a gated merge."
done
check "a forced --all is denied from a feature branch" "$(gate 'git push --all -f origin' "$on_feature")" \
  "2 merge-gate: a forced push --all includes main; name the branch to push."
check "a push onto heads/main is denied" "$(gate 'git push origin evil:heads/main' "$on_feature")" \
  "2 merge-gate: pushing 'evil' onto heads/main bypasses the PR and its gates; open a PR and merge it with 'gh pr merge' (or 'git merge' on main in a no-remote repo)."
check "a forced push of main:main is denied" "$(gate 'git push -f origin main:main' "$on_main")" \
  "2 merge-gate: force push of 'main' onto main is refused."
check "a push of HEAD:main outside a git repository is denied" "$(gate 'git push origin HEAD:main' "$TMP")" \
  "2 merge-gate: cannot resolve HEAD in $TMP for 'HEAD:main'."

for cmd in 'git push origin >/dev/null feature:main' 'git push origin 2>&1 feature:main' 'git push origin &>/dev/null feature:main'; do
  check "'$cmd' parses the refspec after the redirection" "$(gate "$cmd" "$on_feature")" \
    "2 merge-gate: pushing 'feature' onto main bypasses the PR and its gates; open a PR and merge it with 'gh pr merge' (or 'git merge' on main in a no-remote repo)."
done
check "an empty source after a redirection is denied" "$(gate 'git push origin </dev/null :main' "$on_feature")" \
  "2 merge-gate: pushing an empty source onto main deletes it; main is only ever advanced by a gated merge."
check "a force of main after a redirection is denied" "$(gate 'git push -f origin </dev/null main' "$on_feature")" \
  "2 merge-gate: force or delete push to main is refused; main is only ever advanced by a gated merge."
check "a pattern refspec after a redirection is denied" \
  "$(gate "git push origin >/dev/null '+refs/heads/*:refs/heads/*'" "$on_feature" | grep -cF "$literal")" "1"
denied_redirected_push "git -C $on_main push -f origin feature >/dev/null HEAD:main" "$TMP"
check "a merge operand after a redirection is gated" "$(gate 'git merge >/dev/null evil' "$on_main")" "2 merge-gate: unknown branch 'evil'."
upstream origin/main
check "a pull source after a redirection is gated" "$(gate 'git pull >/dev/null origin feature' "$on_main")" "$pull_denied"
check "a push with a trailing redirection is allowed" "$(gate 'git push origin feature/x >/dev/null' "$on_feature")" "0 "
colons="2 merge-gate: a refspec takes one colon at most;"
for cmd in "git push origin 'HEAD^{/feat:}:refs/heads/main'" 'git push origin HEAD^{/feat:}:main' \
  "git -C $on_feature push -f origin 'HEAD^{/rogue:}:refs/heads/main'" "git -C $on_feature push origin feature:x:main"; do
  check "'$cmd' has two colons and is denied" "$(gate "$cmd" "$on_main" | grep -cF "$colons")" "1"
done

for cmd in 'git push -f origin 2>&1' 'git push --force origin 2>/dev/null' 'git push -f origin 1>/tmp/x' 'git push -f origin &>/tmp/x' \
  'git push -ohello -f origin' 'git push --repo x -f origin' 'git push --receive-pack x -f origin' 'git push --exec x -f origin' \
  'git push --push-option x -f origin' 'git push --e git-receive-pack -f origin'; do
  check "'$cmd' on main is a bare force" "$(gate "$cmd" "$on_main")" "$bare_force"
done
denied_redirected_push "git -C $on_main push -f origin 2>&1" "$on_feature"
denied_redirected_push "git -C $on_main push -f origin @" "$on_feature"
denied_redirected_push "git -C $on_feature push origin +:feature/x" "$on_main"
denied_redirected_push "git -C $on_feature push --de origin feature/x" "$on_main"
check "'git push --de origin main' on main is a delete of main" "$(gate 'git push --de origin main' "$on_main")" \
  "2 merge-gate: force or delete push to main is refused; main is only ever advanced by a gated merge."
check "'git push --m origin' is a mirror push" "$(gate 'git push --m origin' "$on_main")" \
  "2 merge-gate: git push --mirror rewrites main; push branches and merge through the gated path."
check "'git push --b -f origin' is a forced --all" "$(gate 'git push --b -f origin' "$on_feature")" \
  "2 merge-gate: a forced push --all includes main; name the branch to push."
check "'git push origin +:' is refused as non-literal" "$(gate 'git push origin +:' "$on_feature" | grep -cF "$literal")" "1"
check "a push option before a branch is allowed" "$(gate 'git push -o ci.skip origin feature/x' "$on_feature")" "0 "
check "'git pull origin main 2>&1' is allowed" "$(gate 'git pull origin main 2>&1' "$on_main")" "0 "
out="$(gate 'git merge other 2>&1' "$on_main")"
check "'git merge other 2>&1' is gated on its one branch" "$(grep -c 'review gates not proven for other' <<<"$out")" "1"
check "'git merge feature/x 2>&1' with five PASS is allowed" "$(gate 'git merge feature/x 2>&1' "$on_main")" "0 "

check "a redirection before the push subcommand is parsed" "$(gate 'git 2>&1 push origin feature/x:main' "$on_feature")" "$onto"
check "a redirection glued to git is parsed" "$(gate 'git>x push origin feature/x:main' "$on_feature")" "$onto"
check "a redirection after a global option is parsed" "$(gate 'git -c a=b >x push origin feature/x:main' "$on_feature")" "$onto"
check "a redirection before a forced push of main is parsed" "$(gate 'git 2>&1 push -f origin main' "$on_feature")" \
  "2 merge-gate: force or delete push to main is refused; main is only ever advanced by a gated merge."
check "a redirection before a mirror push is parsed" "$(gate 'git 2>&1 push --mirror origin' "$on_feature")" \
  "2 merge-gate: git push --mirror rewrites main; push branches and merge through the gated path."
denied_redirected_push 'git -C /tmp 2>&1 push origin feature:main' "$on_feature"
check "a redirection before the merge subcommand is parsed" "$(gate 'git 2>&1 merge feature' "$on_main")" "2 merge-gate: unknown branch 'feature'."
check "a redirection before the pull subcommand is parsed" "$(gate 'git >x pull origin feature' "$on_main")" "$pull_denied"
check "a push with a redirection before the subcommand is allowed" "$(gate 'git 2>&1 push origin feature/x' "$on_feature")" "0 "
for cmd in 'git push --prune --all origin' 'git push --prune --branches origin'; do
  check "'$cmd' is a forced --all" "$(gate "$cmd" "$on_feature")" "2 merge-gate: a forced push --all includes main; name the branch to push."
done
for cmd in 'git push -f origin >&/dev/null' 'git push -f origin >! /tmp/x' 'git push -f origin {fd}>/dev/null'; do
  check "'$cmd' on main consumes the redirection target and is a bare force" "$(gate "$cmd" "$on_main")" "$bare_force"
done
check "'git pull origin main >&/dev/null' is allowed" "$(gate 'git pull origin main >&/dev/null' "$on_main")" "0 "
check "'git push -of origin' on main reads the rest of the -o cluster as its value and is allowed" "$(gate 'git push -of origin' "$on_main")" "0 "
check "a redirected '-od' push reads d as the -o value and is allowed" "$(gate "git -C $on_feature push -od origin feature/x" "$on_main")" "0 "
check "'git push --pru --all origin' is a forced --all" "$(gate 'git push --pru --all origin' "$on_feature")" \
  "2 merge-gate: a forced push --all includes main; name the branch to push."
# shellcheck disable=SC2016 # the substitutions are the commands under test
for cmd in 'out=$(git push -f origin 2>&1)' 'out=$(git push -f 2>/dev/null)' 'echo $(git push --force origin >/dev/null)' 'echo "$(git push -f origin 2>&1)"'; do
  check "'$cmd' on main has no refspec inside a substitution and is denied" "$(gate "$cmd" "$on_main")" "2 $redirected_push"
done
denied_redirected_push "out=\$(git -C $on_main push -f origin 2>&1)" "$on_feature"
# shellcheck disable=SC2016 # the substitution is the command under test
check "a captured push of a feature branch is allowed" "$(gate 'out=$(git push origin feature/x 2>&1)' "$on_feature")" "0 "
# shellcheck disable=SC2016 # the substitutions are the commands under test
check "an fd copy inside a substitution takes no target" "$(gate 'out=$(git push 2>&1 origin feature/x)' "$on_feature")" "0 "
# shellcheck disable=SC2016 # the substitutions are the commands under test
check "a main refspec after an fd copy inside a substitution is denied" \
  "$(gate 'out=$(git push origin 2>&1 main feature/x)' "$on_feature")" "2 $redirected_push"

check "gh pr merge outside a GitHub repo is denied at the repo lookup" "$(gate 'gh pr merge 1' "$TMP")" \
  "2 merge-gate: could not resolve the repository from the cwd '$TMP' with gh repo view; pass --repo <owner/name>."
check "gh pr merge without a PR number is denied at the PR number" "$(gate 'gh pr merge --repo o/r --squash' "$TMP")" \
  "2 merge-gate: could not determine the PR number from 'gh pr merge --repo o/r --squash'; pass an explicit PR number."
out="$(gate 'gh pr merge 1 --repo o/r' "$TMP")"
check "gh pr merge --repo without a ledger is denied" "${out%% *}" "2"
record_five o/r 1 "$STUB_HEAD"
check "gh pr merge --repo with five PASS and green checks is allowed" "$(gate 'gh pr merge 1 --repo o/r' "$TMP")" "0 "

out="$(gate 'gh api -X PUT repos/o/api/pulls/1/merge' "$TMP")"
check "gh api PR merge without a ledger is denied" "$(grep -c "^2 merge-gate: review gates not proven at head ${STUB_HEAD:0:12}" <<<"$out")" "1"
record_five o/api 1 "$STUB_HEAD"
check "gh api PR merge with five PASS and green checks is allowed" "$(gate 'gh api -X PUT repos/o/api/pulls/1/merge' "$TMP")" "0 "
gql_cmd="gh api graphql -f query='mutation { mergePullRequest(input:{pullRequestId:\"PR_1\"}) { clientMutationId } }'"
check "gh api graphql mergePullRequest is always denied" "$(gate "$gql_cmd" "$TMP")" \
  "2 merge-gate: GraphQL mergePullRequest is not a gated path; merge with 'gh pr merge <n>' so the ledger and CI are checked."
check "gh pr view failure fails closed" \
  "$(gate 'gh pr merge 1 --repo o/api' "$TMP" STUB_PR_VIEW_RC=1)" \
  "2 merge-gate: gh pr view 1 failed for o/api."
check "gh pr checks failure fails closed" \
  "$(gate 'gh pr merge 1 --repo o/api' "$TMP" STUB_PR_CHECKS_RC=1 STUB_PR_CHECKS_OUT='HTTP 502: Bad Gateway')" \
  "2 merge-gate: gh pr checks failed: HTTP 502: Bad Gateway"
for bad_bucket in fail pending; do
  checks_json='[{"name":"validate","bucket":"'"$bad_bucket"'"}]'
  out="$(gate 'gh pr merge 1 --repo o/api' "$TMP" STUB_PR_CHECKS_RC=0 STUB_PR_CHECKS_OUT="$checks_json")"
  check "gh pr checks $bad_bucket bucket fails closed" "$out" \
    "2 merge-gate: CI not green on ${STUB_HEAD:0:12}: validate=$bad_bucket. Wait for terminal pass (or fix) before merging."
done
check "gh pr checks allows no checks reported when ledger passes" \
  "$(gate 'gh pr merge 1 --repo o/api' "$TMP" STUB_PR_CHECKS_RC=1 STUB_PR_CHECKS_OUT="no checks reported on the 'feature/x' branch")" "0 "
check "gh pr checks allows skipping bucket when ledger passes" \
  "$(gate 'gh pr merge 1 --repo o/api' "$TMP" STUB_PR_CHECKS_RC=0 STUB_PR_CHECKS_OUT='[{"name":"validate","bucket":"pass"},{"name":"docs","bucket":"skipping"}]')" "0 "

# Cross-repo and unmerged-PR DEV_PROCESS.md weakening must not bypass gates.
attacker_repo="$TMP/attacker"
mkdir -p "$attacker_repo"
git -C "$attacker_repo" init -q -b main
git -C "$attacker_repo" remote add origin https://github.com/attacker/evil.git
printf -- '---\ntracker: none\nhost: github\nworkspace: branch-in-place\nmerge_method: squash\ngates: pr-reviewer\n---\n' >"$attacker_repo/DEV_PROCESS.md"
"$LEDGER" record victim/repo 2 pr-reviewer PASS 0 "$STUB_HEAD" sonnet >/dev/null
out="$(gate 'gh pr merge 2 --repo victim/repo' "$attacker_repo")"
check "gh pr merge --repo from another repo ignores cwd DEV_PROCESS.md gates" "${out%% *}" "2"

pr_weak_repo="$TMP/pr-weak"
mkdir -p "$pr_weak_repo"
git -C "$pr_weak_repo" init -q -b main
git -C "$pr_weak_repo" remote add origin https://github.com/o/r.git
git -C "$pr_weak_repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "init"
git -C "$pr_weak_repo" update-ref refs/remotes/origin/main HEAD
git -C "$pr_weak_repo" checkout -q -b pr-branch
printf -- '---\ntracker: none\nhost: github\nworkspace: branch-in-place\nmerge_method: squash\ngates: pr-reviewer\n---\n' >"$pr_weak_repo/DEV_PROCESS.md"
"$LEDGER" record o/r 3 pr-reviewer PASS 0 "$STUB_HEAD" sonnet >/dev/null
out="$(gate 'gh pr merge 3 --repo o/r' "$pr_weak_repo")"
check "unmerged PR branch DEV_PROCESS.md cannot weaken its own merge gates" "${out%% *}" "2"

git -C "$pr_weak_repo" add DEV_PROCESS.md
git -C "$pr_weak_repo" -c user.name=t -c user.email=t@t commit -q -m "trunk gates"
git -C "$pr_weak_repo" update-ref refs/remotes/origin/main HEAD
check "matching repo origin/main DEV_PROCESS.md gates is honored" "$(gate 'gh pr merge 3 --repo o/r' "$pr_weak_repo")" "0 "

# The trailer is assembled at run time so this file never carries it.
name=Claude
trailer="Co-Authored-By: $name <noreply@example.com>"
out="$(run attribution-guard.sh "git commit -m \"Fix it

$trailer\"" "$on_main")"
check "a commit carrying an attribution trailer is refused" "${out%% *}" "2"
check "the refusal names the trailer" "$(grep -c '^2 attribution-guard: AI-attribution trailer' <<<"$out")" "1"
for ai_name in "Cod""ex" "Open""AI" "Chat""GPT"; do
  ai_trailer="Co-Authored-By: $ai_name <noreply@example.com>"
  out="$(run attribution-guard.sh "git commit -m \"Fix it

$ai_trailer\"" "$on_main")"
  check "a commit carrying $ai_name trailer is refused" "${out%% *}" "2"
done
for gen_brand in "Cod""ex" "Open""AI" "Chat""GPT"; do
  gen_line="Generated ""with $gen_brand"
  out="$(run attribution-guard.sh "git commit -m \"Fix it

$gen_line\"" "$on_main")"
  check "a commit carrying Generated with $gen_brand is refused" "${out%% *}" "2"
done
check "a commit without one is allowed" "$(run attribution-guard.sh 'git commit -m "Fix it"' "$on_main")" "0 "

bad_msg="$TMP/bad-msg"
printf 'Fix it\n\n%s\n' "$trailer" >"$bad_msg"
for cmd_tpl in 'git commit -F FILE' 'git commit --file FILE' 'gh pr create --body-file FILE' 'gh api repos/o/r/pulls --input FILE' 'gh api repos/o/r/pulls -F body=@FILE'; do
  out="$(run attribution-guard.sh "${cmd_tpl/FILE/$bad_msg}" "$on_main")"
  check "attribution-guard denies '$cmd_tpl' with attribution" "${out%% *}:$(grep -cF "(found in $bad_msg)" <<<"$out")" "2:1"
  check "attribution-guard allows clean '$cmd_tpl'" "$(run attribution-guard.sh "${cmd_tpl/FILE/$TMP/msg}" "$on_main")" "0 "
done

# Ledger and .bypass path precedence with GATE_LEDGER_ROOT unset.
run_env() { local cmd="$1" cwd="$2"; shift 2; run merge-gate.sh "$cmd" "$cwd" -u GATE_LEDGER_ROOT -u DEV_TEAM_HOME -u XDG_CONFIG_HOME "$@"; }
mg_home="$TMP/mg-home"
mg_xdg="$TMP/mg-xdg"
mg_dth="$TMP/mg-dth"
mg_root="$TMP/mg-root"
mkdir -p "$mg_home/.config/dev-team/gate-ledger" "$mg_home/.claude/gate-ledger" "$mg_xdg/dev-team/gate-ledger" "$mg_dth/gate-ledger" "$mg_root"

# Default ~/.config/dev-team/gate-ledger without GATE_LEDGER_ROOT.
record_five o/def 1 "$STUB_HEAD" env -u GATE_LEDGER_ROOT -u DEV_TEAM_HOME -u XDG_CONFIG_HOME HOME="$mg_home"
check "merge-gate reads default ~/.config/dev-team/gate-ledger" \
  "$(run_env 'gh pr merge 1 --repo o/def' "$TMP" HOME="$mg_home")" "0 "

# Legacy ~/.claude/gate-ledger fallback proves merge-gate does not export a defaulted GATE_LEDGER_ROOT.
record_five o/leg 2 "$STUB_HEAD" env GATE_LEDGER_ROOT="$mg_home/.claude/gate-ledger"
check "merge-gate allows legacy ~/.claude/gate-ledger when overrides unset" \
  "$(run_env 'gh pr merge 2 --repo o/leg' "$TMP" HOME="$mg_home")" "0 "
check "merge-gate allows legacy ~/.claude/gate-ledger when GATE_LEDGER_ROOT is empty" \
  "$(run_env 'gh pr merge 2 --repo o/leg' "$TMP" HOME="$mg_home" GATE_LEDGER_ROOT="")" "0 "
check "merge-gate denies legacy ledger when DEV_TEAM_HOME is set" \
  "$(run_env 'gh pr merge 2 --repo o/leg' "$TMP" HOME="$mg_home" DEV_TEAM_HOME="$mg_dth" | cut -d' ' -f1)" "2"

record_five o/xdg 3 "$STUB_HEAD" env -u GATE_LEDGER_ROOT -u DEV_TEAM_HOME HOME="$mg_home" XDG_CONFIG_HOME="$mg_xdg"
check "merge-gate honors XDG_CONFIG_HOME ledger" \
  "$(run_env 'gh pr merge 3 --repo o/xdg' "$TMP" HOME="$mg_home" XDG_CONFIG_HOME="$mg_xdg")" "0 "
record_five o/dth 4 "$STUB_HEAD" env -u GATE_LEDGER_ROOT HOME="$mg_home" DEV_TEAM_HOME="$mg_dth"
check "merge-gate honors DEV_TEAM_HOME ledger" \
  "$(run_env 'gh pr merge 4 --repo o/dth' "$TMP" HOME="$mg_home" DEV_TEAM_HOME="$mg_dth")" "0 "

# Bypass file precedence and isolation.
check "merge-gate denies without any bypass or ledger" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" | cut -d' ' -f1)" "2"
touch "$mg_home/.claude/gate-ledger/.bypass"
check "legacy ~/.claude/gate-ledger/.bypass allows when overrides unset" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home")" "0 "
check "empty DEV_TEAM_HOME allows legacy .bypass" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" DEV_TEAM_HOME="")" "0 "
check "DEV_TEAM_HOME ignores legacy .bypass" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" DEV_TEAM_HOME="$mg_dth" | cut -d' ' -f1)" "2"
check "GATE_LEDGER_ROOT ignores legacy .bypass" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" GATE_LEDGER_ROOT="$mg_root" | cut -d' ' -f1)" "2"
rm "$mg_home/.claude/gate-ledger/.bypass"

touch "$mg_home/.config/dev-team/gate-ledger/.bypass"
check "default ~/.config/dev-team/gate-ledger/.bypass allows" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home")" "0 "
check "empty XDG_CONFIG_HOME falls back to default ~/.config/dev-team .bypass" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" XDG_CONFIG_HOME="")" "0 "
check "XDG_CONFIG_HOME ignores default ~/.config/dev-team .bypass" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" XDG_CONFIG_HOME="$mg_xdg" | cut -d' ' -f1)" "2"
rm "$mg_home/.config/dev-team/gate-ledger/.bypass"

# Relative env overrides are ignored for both ledger lookup and .bypass.
mg_rel="$TMP/mg-rel"
mkdir -p "$mg_rel/rel-root" "$mg_rel/rel-dth/gate-ledger" "$mg_rel/rel-xdg/dev-team/gate-ledger"
touch "$mg_rel/rel-root/.bypass" "$mg_rel/rel-dth/gate-ledger/.bypass" "$mg_rel/rel-xdg/dev-team/gate-ledger/.bypass"
check "relative GATE_LEDGER_ROOT ignores cwd .bypass" \
  "$(cd "$mg_rel" && run_env 'gh pr merge 99 --repo o/none' "$mg_rel" HOME="$mg_home" GATE_LEDGER_ROOT="rel-root" | cut -d' ' -f1)" "2"
check "relative DEV_TEAM_HOME ignores cwd .bypass" \
  "$(cd "$mg_rel" && run_env 'gh pr merge 99 --repo o/none' "$mg_rel" HOME="$mg_home" DEV_TEAM_HOME="rel-dth" | cut -d' ' -f1)" "2"
check "relative XDG_CONFIG_HOME ignores cwd .bypass" \
  "$(cd "$mg_rel" && run_env 'gh pr merge 99 --repo o/none' "$mg_rel" HOME="$mg_home" XDG_CONFIG_HOME="rel-xdg" | cut -d' ' -f1)" "2"
check "relative GATE_LEDGER_ROOT falls back to legacy ledger" \
  "$(cd "$mg_rel" && run_env 'gh pr merge 2 --repo o/leg' "$mg_rel" HOME="$mg_home" GATE_LEDGER_ROOT="rel-root")" "0 "
check "relative DEV_TEAM_HOME falls back to legacy ledger" \
  "$(cd "$mg_rel" && run_env 'gh pr merge 2 --repo o/leg' "$mg_rel" HOME="$mg_home" DEV_TEAM_HOME="rel-dth")" "0 "
check "relative XDG_CONFIG_HOME falls back to default ~/.config/dev-team ledger" \
  "$(cd "$mg_rel" && run_env 'gh pr merge 1 --repo o/def' "$mg_rel" HOME="$mg_home" XDG_CONFIG_HOME="rel-xdg")" "0 "

touch "$mg_xdg/dev-team/gate-ledger/.bypass"
check "XDG_CONFIG_HOME .bypass allows" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" XDG_CONFIG_HOME="$mg_xdg")" "0 "
rm "$mg_xdg/dev-team/gate-ledger/.bypass"

touch "$mg_dth/gate-ledger/.bypass"
check "DEV_TEAM_HOME .bypass allows" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" DEV_TEAM_HOME="$mg_dth")" "0 "
check "GATE_LEDGER_ROOT ignores DEV_TEAM_HOME .bypass" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" DEV_TEAM_HOME="$mg_dth" GATE_LEDGER_ROOT="$mg_root" | cut -d' ' -f1)" "2"
touch "$mg_root/.bypass"
check "GATE_LEDGER_ROOT .bypass allows" \
  "$(run_env 'gh pr merge 99 --repo o/none' "$TMP" HOME="$mg_home" DEV_TEAM_HOME="$mg_dth" GATE_LEDGER_ROOT="$mg_root")" "0 "

# Lifecycle profiles: anti-tamper resolution from main/master, mvp 2-gate pass, spike skip + stderr notice + CI/push guards.
gate_stderr() {
  local cmd="$1" cwd="$2" err_file="$TMP/gate-stderr" rc
  shift 2
  jq -n --arg c "$cmd" --arg d "$cwd" '{tool_input: {command: $c}, cwd: $d}' \
    | env "$@" PATH="$TMP/bin:$PATH" bash "$PLUGIN/hooks/merge-gate.sh" >/dev/null 2>"$err_file"
  rc=$?
  printf '%s %s' "$rc" "$(cat "$err_file")"
}
write_lp_profile() {
  local dir="$1" host="$2" method="$3" prof="$4" commit_msg="${5:-}"
  printf -- '---\ntracker: none\nhost: %s\nworkspace: branch-in-place\nmerge_method: %s\nprofile: %s\n---\n' \
    "$host" "$method" "$prof" >"$dir/DEV_PROCESS.md"
  if [[ -n "$commit_msg" ]]; then
    git -C "$dir" add DEV_PROCESS.md
    git_t "$dir" commit -q -m "$commit_msg"
  fi
}

lp_gh="$TMP/lp-gh"
mkdir -p "$lp_gh/sub"
git -C "$lp_gh" init -q -b main
git -C "$lp_gh" remote add origin https://github.com/lp/repo.git
write_lp_profile "$lp_gh" github squash shipped "shipped on main"
git -C "$lp_gh" update-ref refs/remotes/origin/main HEAD
git -C "$lp_gh" checkout -q -b pr-downgrade
write_lp_profile "$lp_gh" github squash spike "attempt downgrade to spike"

out="$(gate 'gh pr merge 10 --repo lp/repo' "$lp_gh")"
check "PR branch downgrading shipped to spike is still refused on gh pr merge" "${out%% *}" "2"
out="$(gate 'gh api -X PUT repos/lp/repo/pulls/10/merge' "$lp_gh")"
check "PR branch downgrading shipped to spike is still refused on gh api merge" "${out%% *}" "2"

# Subdirectory gh pr merge with committed shipped on main must deny even if user-tier DEV_PROCESS.md sets spike.
spike_user_home="$TMP/spike-user-home"
mkdir -p "$spike_user_home/.config/dev-team"
printf -- '---\ntracker: none\nprofile: spike\n---\n' >"$spike_user_home/.config/dev-team/DEV_PROCESS.md"
out="$(gate 'gh pr merge 10 --repo lp/repo' "$lp_gh/sub" HOME="$spike_user_home")"
check "subdir gh pr merge honors committed shipped on main over user-tier spike" "${out%% *}" "2"

git -C "$lp_gh" checkout -q main
write_lp_profile "$lp_gh" github squash mvp "mvp on main"
git -C "$lp_gh" update-ref refs/remotes/origin/main HEAD
"$LEDGER" record lp/repo 11 pr-reviewer PASS 0 "$STUB_HEAD" sonnet >/dev/null
out="$(gate 'gh pr merge 11 --repo lp/repo' "$lp_gh")"
check "mvp on origin/main refuses merge with only pr-reviewer PASS" "${out%% *}" "2"
"$LEDGER" record lp/repo 11 security-review PASS 0 "$STUB_HEAD" opus >/dev/null
check "mvp on origin/main allows merge with pr-reviewer and security-review PASS" \
  "$(gate 'gh pr merge 11 --repo lp/repo' "$lp_gh")" "0 "

write_lp_profile "$lp_gh" github squash spike "spike on main"
git -C "$lp_gh" update-ref refs/remotes/origin/main HEAD
check "spike on origin/main allows gh pr merge without ledger and logs stderr notice" \
  "$(gate_stderr 'gh pr merge 12 --repo lp/repo' "$lp_gh")" \
  "0 merge-gate: profile=spike on main — skipping review-gate ledger check"
check "spike on origin/main allows gh pr merge from subdirectory" \
  "$(gate_stderr 'gh pr merge 12 --repo lp/repo' "$lp_gh/sub")" \
  "0 merge-gate: profile=spike on main — skipping review-gate ledger check"
out="$(gate 'gh pr merge 12 --repo lp/repo' "$lp_gh" STUB_PR_CHECKS_RC=0 STUB_PR_CHECKS_OUT='[{"name":"validate","bucket":"fail"}]')"
check "spike on origin/main still enforces CI checks" "${out%% *}" "2"
out="$(gate 'git push --force origin main' "$lp_gh")"
check "spike on origin/main still denies force push to main" "${out%% *}" "2"
out="$(gate 'git push origin :main' "$lp_gh")"
check "spike on origin/main still denies delete push to main" "${out%% *}" "2"

# origin/master-only repo declaring profile: spike reports "on master" in stderr notice.
lp_master="$TMP/lp-master"
mkdir -p "$lp_master"
git -C "$lp_master" init -q -b master
git -C "$lp_master" remote add origin https://github.com/lp/master-repo.git
write_lp_profile "$lp_master" github squash spike "spike on master"
git -C "$lp_master" update-ref refs/remotes/origin/master HEAD
check "spike on origin/master allows gh pr merge and logs on master notice" \
  "$(gate_stderr 'gh pr merge 13 --repo lp/master-repo' "$lp_master")" \
  "0 merge-gate: profile=spike on master — skipping review-gate ledger check"

# Repo without committed DEV_PROCESS.md falling back to user-tier spike logs "from user DEV_PROCESS.md".
check "user-tier spike fallback logs from user DEV_PROCESS.md notice" \
  "$(gate_stderr 'gh pr merge 14 --repo lp/no-proc' "$TMP" HOME="$spike_user_home")" \
  "0 merge-gate: profile=spike from user DEV_PROCESS.md — skipping review-gate ledger check"

# Local git merge anti-tamper: reads committed HEAD:DEV_PROCESS.md, never feature branch or uncommitted edit.
lp_local="$TMP/lp-local"
mkdir -p "$lp_local/sub"
git -C "$lp_local" init -q -b main
write_lp_profile "$lp_local" none merge shipped "shipped local main"
git -C "$lp_local" checkout -q -b feature/down
write_lp_profile "$lp_local" none merge spike "branch downgrade"
git -C "$lp_local" checkout -q main
out="$(gate 'git merge feature/down' "$lp_local")"
check "local git merge refuses branch downgrading shipped to spike" "${out%% *}" "2"
out="$(gate 'git merge feature/down' "$lp_local/sub" HOME="$spike_user_home")"
check "subdir local git merge honors committed shipped on main over user-tier spike" "${out%% *}" "2"

write_lp_profile "$lp_local" none merge spike
out="$(gate 'git merge feature/down' "$lp_local")"
check "local git merge refuses uncommitted edit downgrading main to spike" "${out%% *}" "2"
git -C "$lp_local" checkout -q -- DEV_PROCESS.md

write_lp_profile "$lp_local" none merge mvp "mvp local main"
lp_local_key="$(git -C "$lp_local" rev-parse --show-toplevel)"
lp_down_head="$(git -C "$lp_local" rev-parse feature/down)"
"$LEDGER" record "$lp_local_key" feature/down pr-reviewer PASS 0 "$lp_down_head" sonnet >/dev/null
"$LEDGER" record "$lp_local_key" feature/down security-review PASS 0 "$lp_down_head" opus >/dev/null
check "local git merge with mvp on main allows merge with 2 PASS gates" \
  "$(gate 'git merge feature/down' "$lp_local")" "0 "

write_lp_profile "$lp_local" none merge spike "spike local main"
git -C "$lp_local" checkout -q -b feature/unreviewed
git_t "$lp_local" commit -q --allow-empty -m "unreviewed spike commit"
git -C "$lp_local" checkout -q main
check "local git merge with spike on main allows merge without ledger and logs stderr notice" \
  "$(gate_stderr 'git merge feature/unreviewed' "$lp_local")" \
  "0 merge-gate: profile=spike on main — skipping review-gate ledger check"
check "subdir local git merge with spike on main allows merge and logs on main notice" \
  "$(gate_stderr 'git merge feature/unreviewed' "$lp_local/sub")" \
  "0 merge-gate: profile=spike on main — skipping review-gate ledger check"
out="$(gate 'git push -f origin main' "$lp_local")"
check "local repo with spike on main still denies force push to main" "${out%% *}" "2"

# Committed 120000 symlink whose blob is valid spike YAML, plus regular sub/DEV_PROCESS.md, is denied from root and sub.
lp_sym="$TMP/lp-sym"
mkdir -p "$lp_sym/sub"
git -C "$lp_sym" init -q -b main
sym_blob="$(printf -- '---\ntracker: none\nprofile: spike\n---\n' | git -C "$lp_sym" hash-object -w --stdin)"
git -C "$lp_sym" update-index --add --cacheinfo "120000,$sym_blob,DEV_PROCESS.md"
printf -- '---\ntracker: none\nprofile: spike\n---\n' >"$lp_sym/sub/DEV_PROCESS.md"
git -C "$lp_sym" add sub/DEV_PROCESS.md
git_t "$lp_sym" commit -q -m "symlink root and regular sub process"
git -C "$lp_sym" checkout -q -b feature/sym
git_t "$lp_sym" commit -q --allow-empty -m "sym change"
git -C "$lp_sym" checkout -q main
out="$(gate 'git merge feature/sym' "$lp_sym")"
check "committed 120000 symlink with spike YAML blob is ignored and refused" "${out%% *}" "2"
out="$(gate 'git merge feature/sym' "$lp_sym/sub")"
check "subdir merge with root 120000 symlink and regular sub DEV_PROCESS.md is refused" "${out%% *}" "2"

fail_mktemp_bin="$TMP/fail-mktemp-bin"
mkdir -p "$fail_mktemp_bin"
printf '#!/usr/bin/env bash\nexit 1\n' >"$fail_mktemp_bin/mktemp"
chmod +x "$fail_mktemp_bin/mktemp"
out="$(PATH="$fail_mktemp_bin:$PATH" gate 'git merge feature/unreviewed' "$lp_local")"
check "local merge fails closed when mktemp fails" "$out" "2 merge-gate: could not create temporary directory."
out="$(PATH="$fail_mktemp_bin:$PATH" gate 'gh pr merge 12 --repo lp/repo' "$lp_gh")"
check "gh pr merge fails closed when mktemp fails" "$out" "2 merge-gate: could not create temporary directory."

# Carried + re-recorded PASS verdicts at new head pass merge-gate; missing any invalidated gate is denied.
carry_repo="$TMP/carry-mg"
mkdir -p "$carry_repo"
git -C "$carry_repo" init -q -b main
printf '# Title\n' >"$carry_repo/README.md"
git_t "$carry_repo" add README.md
git_t "$carry_repo" commit -q -m "base"
git -C "$carry_repo" checkout -qb feature/carry
printf 'code\n' >"$carry_repo/app.py"
git_t "$carry_repo" add app.py
git_t "$carry_repo" commit -q -m "feat"
carry_old="$(git -C "$carry_repo" rev-parse HEAD)"
carry_key="$(git -C "$carry_repo" rev-parse --show-toplevel)"
record_five "$carry_key" feature/carry "$carry_old"
printf '# Updated\n' >"$carry_repo/README.md"
git_t "$carry_repo" commit -q -am "docs fix"
carry_new="$(git -C "$carry_repo" rev-parse HEAD)"
git -C "$carry_repo" checkout -q main
"$LEDGER" carry "$carry_key" feature/carry "$carry_old" "$carry_new" --repo-dir "$carry_repo" >/dev/null
out="$(gate 'git merge feature/carry' "$carry_repo")"
check "merge-gate denies merge after carry while invalidated gates are missing" \
  "${out%% *}" "2"
"$LEDGER" record "$carry_key" feature/carry oss-reviewer PASS 0 "$carry_new" sonnet >/dev/null
out="$(gate 'git merge feature/carry' "$carry_repo")"
check "merge-gate denies merge while one invalidated gate (readme-writer) is still missing" \
  "${out%% *}" "2"
"$LEDGER" record "$carry_key" feature/carry readme-writer PASS 0 "$carry_new" sonnet >/dev/null
check "merge-gate allows merge once carried + re-recorded verdicts all PASS at new head" \
  "$(gate 'git merge feature/carry' "$carry_repo")" "0 "

echo "$pass passed, $fail failed"
(( fail == 0 ))
