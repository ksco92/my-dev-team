#!/usr/bin/env bash
# Tests for Codex marketplace catalog and plugin manifest parity and CLI installation.
# Run: bash plugins/dev-team/tests/codex-manifest.test.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
MKT="$REPO/.agents/plugins/marketplace.json"
CODEX_MF="$REPO/plugins/dev-team/.codex-plugin/plugin.json"
CLAUDE_MF="$REPO/plugins/dev-team/.claude-plugin/plugin.json"
CLAUDE_MKT="$REPO/.claude-plugin/marketplace.json"
PKG="$REPO/package.json"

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

check "marketplace.json exists" "$([[ -f "$MKT" ]] && echo yes || echo no)" "yes"
check ".codex-plugin/plugin.json exists" "$([[ -f "$CODEX_MF" ]] && echo yes || echo no)" "yes"
check "marketplace.json parses as JSON" "$(jq empty "$MKT" >/dev/null 2>&1 && echo ok || echo err)" "ok"
check ".codex-plugin/plugin.json parses as JSON" "$(jq empty "$CODEX_MF" >/dev/null 2>&1 && echo ok || echo err)" "ok"

check "marketplace name is ksco92" "$(jq -r '.name' "$MKT")" "ksco92"
check "marketplace interface.displayName is ksco92" "$(jq -r '.interface.displayName' "$MKT")" "ksco92"
check "marketplace plugin name is dev-team" "$(jq -r '.plugins[0].name' "$MKT")" "dev-team"
check "marketplace plugin source.source is local" "$(jq -r '.plugins[0].source.source' "$MKT")" "local"
check "marketplace plugin source.path is ./plugins/dev-team" "$(jq -r '.plugins[0].source.path' "$MKT")" "./plugins/dev-team"
check "marketplace plugin policy.installation is AVAILABLE" "$(jq -r '.plugins[0].policy.installation' "$MKT")" "AVAILABLE"
check "marketplace plugin policy.authentication is ON_INSTALL" "$(jq -r '.plugins[0].policy.authentication' "$MKT")" "ON_INSTALL"
check "marketplace plugin category is Developer Tools" "$(jq -r '.plugins[0].category' "$MKT")" "Developer Tools"
plugin_rel="$(jq -r '.plugins[0].source.path' "$MKT")"
check "marketplace target directory exists" "$([[ -d "$REPO/$plugin_rel" ]] && echo yes || echo no)" "yes"

check "codex plugin name is dev-team" "$(jq -r '.name' "$CODEX_MF")" "dev-team"
check "codex plugin author.name is Rodrigo" "$(jq -r '.author.name' "$CODEX_MF")" "Rodrigo"
check "codex plugin repository matches GitHub repo" "$(jq -r '.repository' "$CODEX_MF")" "https://github.com/ksco92/my-dev-team"
check "codex plugin skills path is ./skills/" "$(jq -r '.skills' "$CODEX_MF")" "./skills/"
check "codex plugin skills directory exists" "$([[ -d "$REPO/plugins/dev-team/$(jq -r '.skills' "$CODEX_MF")" ]] && echo yes || echo no)" "yes"
check "codex plugin interface.displayName is Dev Team" "$(jq -r '.interface.displayName' "$CODEX_MF")" "Dev Team"
check "codex plugin interface.developerName is Rodrigo" "$(jq -r '.interface.developerName' "$CODEX_MF")" "Rodrigo"
check "codex plugin interface.category is Developer Tools" "$(jq -r '.interface.category' "$CODEX_MF")" "Developer Tools"
check "codex plugin interface.shortDescription is non-empty" "$(jq -r '(.interface.shortDescription // "") | length > 0' "$CODEX_MF")" "true"
check "codex plugin interface.longDescription is non-empty" "$(jq -r '(.interface.longDescription // "") | length > 0' "$CODEX_MF")" "true"
check "codex plugin interface.capabilities match" "$(jq -c '.interface.capabilities' "$CODEX_MF")" '["Interactive","Read","Write"]'
check "codex plugin interface.defaultPrompt has 3 entries" "$(jq -r '.interface.defaultPrompt | length' "$CODEX_MF")" "3"

codex_ver="$(jq -r '.version' "$CODEX_MF")"
claude_ver="$(jq -r '.version' "$CLAUDE_MF")"
pkg_ver="$(jq -r '.version' "$PKG")"
check "codex version matches .claude-plugin/plugin.json" "$codex_ver" "$claude_ver"
check "codex version matches package.json" "$codex_ver" "$pkg_ver"

codex_desc="$(jq -r '.description' "$CODEX_MF")"
claude_desc="$(jq -r '.description' "$CLAUDE_MF")"
pkg_desc="$(jq -r '.description' "$PKG")"
mkt_desc="$(jq -r '.description' "$CLAUDE_MKT")"
mkt_plugin_desc="$(jq -r '.plugins[0].description' "$CLAUDE_MKT")"
check "codex description matches .claude-plugin/plugin.json" "$codex_desc" "$claude_desc"
check "codex description matches package.json" "$codex_desc" "$pkg_desc"
check "codex description matches .claude-plugin/marketplace.json description" "$codex_desc" "$mkt_desc"
check "codex description matches .claude-plugin/marketplace.json plugin description" "$codex_desc" "$mkt_plugin_desc"

codex_lic="$(jq -r '.license' "$CODEX_MF")"
claude_lic="$(jq -r '.license' "$CLAUDE_MF")"
pkg_lic="$(jq -r '.license' "$PKG")"
mkt_lic="$(jq -r '.plugins[0].license' "$CLAUDE_MKT")"
check "codex license matches .claude-plugin/plugin.json" "$codex_lic" "$claude_lic"
check "codex license matches package.json" "$codex_lic" "$pkg_lic"
check "codex license matches .claude-plugin/marketplace.json" "$codex_lic" "$mkt_lic"

CODEX_CLI=""
if [[ -n "${CODEX_BIN:-}" && -x "${CODEX_BIN:-}" ]]; then
  CODEX_CLI="$CODEX_BIN"
elif command -v codex >/dev/null 2>&1; then
  CODEX_CLI="$(command -v codex)"
elif [[ -x "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" ]]; then
  CODEX_CLI="/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"
fi

if [[ -n "$CODEX_CLI" ]]; then
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  export CODEX_HOME="$TMP/codex-home"
  mkdir -p "$CODEX_HOME"

  mkt_out="$("$CODEX_CLI" plugin marketplace add "$REPO" --json 2>/dev/null)"
  check "codex plugin marketplace add exits 0" "$?" "0"
  check "codex marketplace add reports ksco92" "$(jq -r '.marketplaceName // empty' <<<"$mkt_out")" "ksco92"

  add_out="$("$CODEX_CLI" plugin add dev-team@ksco92 --json 2>/dev/null)"
  check "codex plugin add exits 0" "$?" "0"
  check "codex plugin add reports dev-team@ksco92" "$(jq -r '.pluginId // empty' <<<"$add_out")" "dev-team@ksco92"
  check "codex plugin add reports matching version" "$(jq -r '.version // empty' <<<"$add_out")" "$codex_ver"

  prompt_out="$("$CODEX_CLI" debug prompt-input 2>/dev/null)"
  check "codex debug prompt-input exits 0" "$?" "0"
  check "codex debug prompt-input exposes dev-team:tpm" "$(grep -c 'dev-team:tpm' <<<"$prompt_out" | grep -c '^[1-9]')" "1"
else
  echo "SKIP: codex binary not found; skipping live codex CLI installation checks"
fi

echo "$pass passed, $fail failed"
(( fail == 0 ))
