#!/usr/bin/env bash
# session-context.sh <policy|process|models [--harness <name>]> - SessionStart hook. Prints the
# harness policy, resolved DEV_PROCESS.md (without ## Models), or active-harness model routing.
# Exits 0 on every path so a broken hook never blocks a session.
set -uo pipefail

# Claude Code moves a hook's stdout past this many characters to a file and keeps only a preview,
# so each block runs as its own hook and a larger one is replaced by a pointer.
LIMIT=10000
root="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# Text printed by a hook is not substituted by Claude Code, so expand the plugin root here.
block() { local text; text="$(cat)"; printf '%s\n\n%s' "$1" "${text//\$\{CLAUDE_PLUGIN_ROOT\}/$root}"; }
read_repo() {
  repo="${CLAUDE_PROJECT_DIR:-}"
  [[ -n "$repo" ]] || repo="$(jq -r '.cwd // empty' 2>/dev/null || true)"
  repo_args=()
  [[ -n "$repo" ]] && repo_args=(--repo "$repo")
}

header=""
source=""
case "${1:-}" in
  policy)
    header="# Harness policy (dev-team plugin)"
    source="$root/context/policy.md"
    if [[ -f "$source" ]]; then out="$(block "$header" <"$source")"; else out="$header: not found at $source."; fi ;;
  process)
    read_repo
    header="# Development process"
    if path="$("$root/bin/dev-process" path "${repo_args[@]+"${repo_args[@]}"}" 2>&1)" \
      && process="$("$root/bin/dev-process" show --without models "${repo_args[@]+"${repo_args[@]}"}" 2>&1)"; then
      header="# Development process (resolved from $path)"
      source="\`$(printf '%q' "$root/bin/dev-process") show [<section>]${repo:+ --repo $(printf '%q' "$repo")}\`"
      if prof="$("$root/bin/dev-process" profile "${repo_args[@]+"${repo_args[@]}"}" 2>/dev/null)" \
        && gates_raw="$("$root/bin/dev-process" gates "${repo_args[@]+"${repo_args[@]}"}" 2>/dev/null)"; then
        if [[ "$gates_raw" == "NONE" ]]; then
          gates_disp="none"
        else
          gates_disp="$(printf '%s\n' "$gates_raw" | paste -sd ',' - | sed 's/,/, /g')"
        fi
        profile_line="Profile: $prof | Gates: $gates_disp"
      else
        profile_line="Profile: invalid (check DEV_PROCESS.md frontmatter)"
      fi
      out="$(block "$header"$'\n'"$profile_line" <<<"$process")"
    else
      out="# Development process: resolution failed (${process:-$path}); ask the user which process applies."
    fi ;;
  models)
    shift
    harness=""
    harness_args=()
    bad_args=0
    while (( $# )); do
      case "$1" in
        --harness)
          if (( $# < 2 )) || [[ -z "$2" ]]; then bad_args=1; break; fi
          harness="$2"; harness_args=(--harness "$harness"); shift 2 ;;
        *)
          bad_args=1; break ;;
      esac
    done
    header="# Model routing"
    if (( bad_args )); then
      out="# Model routing: invalid arguments; expected 'models [--harness <name>]'."
    else
      read_repo
      if path="$("$root/bin/dev-process" models-path "${repo_args[@]+"${repo_args[@]}"}" 2>&1)" \
        && models="$("$root/bin/dev-process" models "${harness_args[@]+"${harness_args[@]}"}" "${repo_args[@]+"${repo_args[@]}"}" 2>&1)"; then
        source="\`$(printf '%q' "$root/bin/dev-process") models${harness:+ --harness $(printf '%q' "$harness")}${repo:+ --repo $(printf '%q' "$repo")}\`"
        if [[ -n "$harness" ]]; then
          header="# Model routing (active harness: $harness, resolved from $path)"
          models="$(printf "Stay strictly inside \`%s\`; only invoke another harness when a row's \`Backend\` explicitly names it.\n\n%s" "$harness" "$models")"
        else
          header="# Model routing (resolved from $path)"
        fi
        out="$(block "$header" <<<"$models")"
      else
        out="# Model routing: resolution failed (${models:-$path}); check the active harness table in DEV_PROCESS.md."
      fi
    fi ;;
  *)
    out="dev-team session-context.sh: unknown block '${1:-}'." ;;
esac

if (( ${#out} > LIMIT )); then
  out="$header

Not inlined: ${#out} characters exceeds the $LIMIT-character limit on hook output. Read it with $source."
fi
printf '%s\n' "$out"
exit 0
