#!/usr/bin/env bash
# Tests for root package.json and plugins/dev-team/pi/dev-team.ts (Pi adapter).
# Run: bash plugins/dev-team/tests/pi-adapter.test.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)"
PLUGIN="$REPO/plugins/dev-team"
EXT="$PLUGIN/pi/dev-team.ts"
PKG="$REPO/package.json"
PLUGIN_JSON="$PLUGIN/.claude-plugin/plugin.json"
MKT_JSON="$REPO/.claude-plugin/marketplace.json"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
mkdir -p "$HOME"
export GATE_LEDGER_ROOT="$TMP/ledger"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset GATE_LEDGER_GATES DEV_TEAM_HOME XDG_CONFIG_HOME
unset CODEX_BIN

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

# --- Root package.json manifest checks ---
check "package.json exists" "$(test -f "$PKG" && echo yes || echo no)" "yes"
check "package.json name is my-dev-team" "$(jq -r .name "$PKG")" "my-dev-team"
check "package.json is private" "$(jq -r .private "$PKG")" "true"
check "package.json license is Apache-2.0" "$(jq -r .license "$PKG")" "Apache-2.0"
check "package.json keywords contains pi-package" "$(jq -r '.keywords | index("pi-package") != null' "$PKG")" "true"
check "package.json version matches plugin.json" "$(jq -r .version "$PKG")" "$(jq -r .version "$PLUGIN_JSON")"
check "package.json description matches plugin.json" "$(jq -r .description "$PKG")" "$(jq -r .description "$PLUGIN_JSON")"
check "package.json description matches marketplace top-level" "$(jq -r .description "$PKG")" "$(jq -r .description "$MKT_JSON")"
check "package.json description matches marketplace plugin entry" "$(jq -r .description "$PKG")" "$(jq -r '.plugins[0].description' "$MKT_JSON")"
check "package.json peerDependencies pins pi-coding-agent *" "$(jq -r '.peerDependencies["@earendil-works/pi-coding-agent"]' "$PKG")" "*"
check "package.json peerDependencies pins typebox *" "$(jq -r '.peerDependencies["typebox"]' "$PKG")" "*"
check "package.json dependencies omits host-provided packages" \
  "$(jq -r '(.dependencies // {}) | (has("@earendil-works/pi-coding-agent") or has("typebox"))' "$PKG")" "false"
check "package.json pi.extensions points to dev-team.ts" \
  "$(jq -r '.pi.extensions | index("./plugins/dev-team/pi/dev-team.ts") != null' "$PKG")" "true"
check "package.json pi.skills points to skills dir" \
  "$(jq -r '.pi.skills | index("./plugins/dev-team/skills") != null' "$PKG")" "true"

# --- Prepare isolated git repo, stub binaries, and fake plugin fixtures ---
TEST_REPO="$TMP/repo"
mkdir -p "$TEST_REPO"
git -C "$TEST_REPO" init -q -b main
git -C "$TEST_REPO" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "init"

SUBDIR_GIT_REPO="$TMP/subdir-git-repo"
mkdir -p "$SUBDIR_GIT_REPO/packages/app"
git -C "$SUBDIR_GIT_REPO" init -q -b main
cat >"$SUBDIR_GIT_REPO/DEV_PROCESS.md" <<'EOF'
---
tracker: none
---

## Models

### pi

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| standard-gates | sonnet | medium | claude |
| top-gates | opus | high | claude |
EOF
git -C "$SUBDIR_GIT_REPO" add DEV_PROCESS.md
git -C "$SUBDIR_GIT_REPO" -c user.name=t -c user.email=t@t commit -q -m "add process"

PI_GIT_REPO="$TMP/pi-git-repo"
mkdir -p "$PI_GIT_REPO"
git -C "$PI_GIT_REPO" init -q -b main
cat >"$PI_GIT_REPO/DEV_PROCESS.md" <<'EOF'
---
tracker: none
---

## Models

### pi

| Role | Model | Effort | Backend |
| --- | --- | --- | --- |
| standard-gates | neon | high | pi |
| top-gates | neon | high | pi |
EOF
git -C "$PI_GIT_REPO" add DEV_PROCESS.md
git -C "$PI_GIT_REPO" -c user.name=t -c user.email=t@t commit -q -m "add pi process"

STUB_BIN="$TMP/stubs"
mkdir -p "$STUB_BIN"

cat >"$STUB_BIN/agent-stub.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
name="${0##*/}"
prefix="$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]')"
out_var="${prefix}_STUB_OUT"
stdout_var="${prefix}_STUB_STDOUT"
stderr_var="${prefix}_STUB_STDERR"
exit_var="${prefix}_STUB_EXIT"
marker_var="${prefix}_STUB_SLEEP_MARKER"
sleep_sec_var="${prefix}_STUB_SLEEP_SEC"
log_var="${prefix}_STUB_LOG"
trap_var="${prefix}_STUB_TRAP_TERM_LOG"
write_file_var="${prefix}_STUB_WRITE_FILE"
write_content_var="${prefix}_STUB_WRITE_CONTENT"

out_dir="${!out_var:?}"
printf '%s\0' "$@" >"$out_dir/args.bin"
if [[ "$name" != "agy" ]]; then
  cat >"$out_dir/stdin.txt"
fi
printf '%s' "${CLAUDE_PLUGIN_ROOT:-}" >"$out_dir/plugin_root.txt"

if [[ -n "${!write_file_var:-}" ]]; then
  printf '%s' "${!write_content_var:-}" >"${!write_file_var}"
fi

stub_log="${!log_var:-}"
if [[ -n "$stub_log" ]]; then
  printf 'START:%s\n' "$$" >>"$stub_log"
fi

trap_log="${!trap_var:-}"
if [[ -n "$trap_log" ]]; then
  exec node -e 'const fs=require("node:fs");let t;process.on("SIGTERM",()=>{fs.appendFileSync(process.argv[1],"TERM\n");if(!t)t=setTimeout(()=>process.exit(0),350);});setTimeout(()=>process.exit(0),5000);' "$trap_log"
fi
sleep_marker="${!marker_var:-}"
if [[ -n "$sleep_marker" ]]; then
  (sleep 1.2; touch "$sleep_marker") &
  wait
fi
sleep_sec="${!sleep_sec_var:-}"
if [[ -n "$sleep_sec" ]]; then
  sleep "$sleep_sec"
fi
if [[ -n "$stub_log" ]]; then
  printf 'END:%s\n' "$$" >>"$stub_log"
fi
if [[ -n "${!stderr_var:-}" ]]; then
  printf '%s\n' "${!stderr_var}" >&2
fi
if [[ -n "${!stdout_var:-}" ]]; then
  printf '%s\n' "${!stdout_var}"
fi
exit "${!exit_var:-0}"
EOF
chmod +x "$STUB_BIN/agent-stub.sh"
for bin in pi claude agy codex; do
  ln -s "$STUB_BIN/agent-stub.sh" "$STUB_BIN/$bin"
done

# Counting session-context wrapper for cache verification.
CACHE_PLUGIN="$TMP/cache-plugin"
mkdir -p "$CACHE_PLUGIN/hooks"
COUNT_FILE="$TMP/session-context-count.txt"
: >"$COUNT_FILE"
cat >"$CACHE_PLUGIN/hooks/session-context.sh" <<EOF
#!/usr/bin/env bash
printf 'call:%s\n' "\$*" >>"$COUNT_FILE"
printf 'block=%s cwd=%s\n' "\$*" "\$(jq -r '.cwd // empty')"
EOF
chmod +x "$CACHE_PLUGIN/hooks/session-context.sh"

# Broken session-context wrapper for graceful degradation verification.
BROKEN_PLUGIN="$TMP/broken-plugin"
mkdir -p "$BROKEN_PLUGIN/hooks"
cat >"$BROKEN_PLUGIN/hooks/session-context.sh" <<'EOF'
#!/usr/bin/env bash
echo "simulated failure" >&2
exit 1
EOF
chmod +x "$BROKEN_PLUGIN/hooks/session-context.sh"

# Empty plugin dir (missing hook scripts) for fail-closed check.
MISSING_HOOK_PLUGIN="$TMP/missing-hook-plugin"
mkdir -p "$MISSING_HOOK_PLUGIN/hooks"

# Plugin dirs for hook spawn-failure, hook timeout, and missing agent definition checks.
SPAWN_ERR_HOOK_PLUGIN="$TMP/spawn-err-hook-plugin"
mkdir -p "$SPAWN_ERR_HOOK_PLUGIN/hooks"
printf '#!/nonexistent-hook-interpreter\n' >"$SPAWN_ERR_HOOK_PLUGIN/hooks/merge-gate.sh"
chmod +x "$SPAWN_ERR_HOOK_PLUGIN/hooks/merge-gate.sh"

TIMEOUT_HOOK_PLUGIN="$TMP/timeout-hook-plugin"
mkdir -p "$TIMEOUT_HOOK_PLUGIN/hooks"
printf '#!/usr/bin/env bash\nsleep 5\n' >"$TIMEOUT_HOOK_PLUGIN/hooks/merge-gate.sh"
chmod +x "$TIMEOUT_HOOK_PLUGIN/hooks/merge-gate.sh"

MISSING_AGENT_PLUGIN="$TMP/missing-agent-plugin"
mkdir -p "$MISSING_AGENT_PLUGIN/agents"

# Plugin dirs with missing, failing, and malformed bin/dev-process for fail-closed gate checks.
MISSING_DP_PLUGIN="$TMP/missing-dp-plugin"
mkdir -p "$MISSING_DP_PLUGIN"
ln -s "$PLUGIN/agents" "$MISSING_DP_PLUGIN/agents"
ln -s "$PLUGIN/hooks" "$MISSING_DP_PLUGIN/hooks"

BROKEN_DP_PLUGIN="$TMP/broken-dp-plugin"
mkdir -p "$BROKEN_DP_PLUGIN/bin"
ln -s "$PLUGIN/agents" "$BROKEN_DP_PLUGIN/agents"
ln -s "$PLUGIN/hooks" "$BROKEN_DP_PLUGIN/hooks"
cat >"$BROKEN_DP_PLUGIN/bin/dev-process" <<'EOF'
#!/usr/bin/env bash
echo "simulated dev-process error" >&2
exit 1
EOF
chmod +x "$BROKEN_DP_PLUGIN/bin/dev-process"

MALFORMED_DP_PLUGIN="$TMP/malformed-dp-plugin"
mkdir -p "$MALFORMED_DP_PLUGIN/bin"
ln -s "$PLUGIN/agents" "$MALFORMED_DP_PLUGIN/agents"
ln -s "$PLUGIN/hooks" "$MALFORMED_DP_PLUGIN/hooks"
cat >"$MALFORMED_DP_PLUGIN/bin/dev-process" <<'EOF'
#!/usr/bin/env bash
printf 'model=neon\nbackend=pi\n'
EOF
chmod +x "$MALFORMED_DP_PLUGIN/bin/dev-process"

# PATH directory without jq for fail-closed check.
NO_JQ_BIN="$TMP/no-jq-bin"
mkdir -p "$NO_JQ_BIN"
for util in bash env dirname cat rm mktemp grep sed awk tr; do
  if util_path="$(command -v "$util" 2>/dev/null)"; then
    ln -s "$util_path" "$NO_JQ_BIN/$util"
  fi
done

# Detect whether Node needs --experimental-strip-types (Node 22.6-22.17 vs 22.18+/26).
NODE_FLAGS=()
if ! node -e "import(process.argv[1])" "$EXT" >/dev/null 2>&1; then
  NODE_FLAGS=(--experimental-strip-types --no-warnings)
fi

RUNNER="$TMP/run-tests.mjs"
cat >"$RUNNER" <<'EOF'
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const {
  EXT,
  PLUGIN,
  TEST_REPO,
  SUBDIR_GIT_REPO,
  PI_GIT_REPO,
  TMP,
  STUB_BIN,
  CACHE_PLUGIN,
  COUNT_FILE,
  BROKEN_PLUGIN,
  MISSING_HOOK_PLUGIN,
  SPAWN_ERR_HOOK_PLUGIN,
  TIMEOUT_HOOK_PLUGIN,
  MISSING_AGENT_PLUGIN,
  MISSING_DP_PLUGIN,
  BROKEN_DP_PLUGIN,
  MALFORMED_DP_PLUGIN,
  NO_JQ_BIN,
} = process.env;

const { default: devTeamExtension, resolveCodexBinary } = await import(pathToFileURL(EXT).href);
const { createJobManager } = await import(pathToFileURL(path.join(path.dirname(EXT), "job-manager.ts")).href);

function createHarness(options, sendMessageImpl) {
  const handlers = new Map();
  const tools = new Map();
  const messages = [];
  const api = {
    on(event, fn) {
      handlers.set(event, fn);
    },
    registerTool(def) {
      tools.set(def.name, def);
    },
    sendMessage(message, opts) {
      messages.push({ message, options: opts });
      if (sendMessageImpl) return sendMessageImpl(message, opts);
      return undefined;
    },
  };
  devTeamExtension(api, options);
  return { handlers, tools, messages };
}

let passed = 0;
let failed = 0;
async function test(name, fn) {
  try {
    await fn();
    passed += 1;
  } catch (err) {
    failed += 1;
    process.stderr.write(`FAIL: ${name}\n  ${err instanceof Error ? err.message : String(err)}\n`);
  }
}

const origPath = process.env.PATH ?? "";
const stubPath = `${STUB_BIN}${path.delimiter}${origPath}`;
const readArgs = (dir) => {
  const raw = fs.readFileSync(path.join(dir, "args.bin"), "utf8");
  return raw.endsWith("\0") ? raw.slice(0, -1).split("\0") : raw.split("\0");
};

async function withStubEnv(prefix, dirName, env, fn) {
  const outDir = path.join(TMP, dirName);
  fs.mkdirSync(outDir, { recursive: true });
  const keys = [`${prefix}_STUB_OUT`, ...Object.keys(env)];
  process.env.PATH = stubPath;
  process.env[`${prefix}_STUB_OUT`] = outDir;
  for (const [k, v] of Object.entries(env)) process.env[k] = v;
  try {
    return await fn(outDir);
  } finally {
    for (const k of keys) delete process.env[k];
    process.env.PATH = origPath;
  }
}

// --- before_agent_start ---
await test("before_agent_start injects policy, process, and pi models into systemPromptOptions.sections['dev-team']", async () => {
  const { handlers } = createHarness();
  const fn = handlers.get("before_agent_start");
  assert.equal(typeof fn, "function");
  const event = { systemPromptOptions: { sections: {} } };
  await fn(event, { cwd: TEST_REPO, hasUI: false });
  const section = event.systemPromptOptions.sections["dev-team"];
  assert.equal(typeof section, "string");
  assert.ok(section.includes(`Plugin root (\`\${CLAUDE_PLUGIN_ROOT}\`): \`${PLUGIN}\``));
  assert.ok(section.includes("# Harness policy (dev-team plugin)"));
  assert.ok(section.includes(`${PLUGIN}/context/`));
  assert.ok(section.includes("# Development process"));
  assert.ok(section.includes("Profile: shipped | Gates: pr-reviewer, code-health, oss-reviewer, security-review, readme-writer"));
  assert.ok(section.includes("# Model routing (active harness: pi,"));
  assert.ok(section.includes("### pi"));
  assert.ok(!section.includes("### claude-code"));
  assert.ok(!section.includes("### antigravity"));
});

await test("before_agent_start passes mvp and spike profile headers through Pi session context", async () => {
  const { handlers } = createHarness();
  const fn = handlers.get("before_agent_start");
  const mvpDir = path.join(TMP, "pi-prof-mvp");
  const spikeDir = path.join(TMP, "pi-prof-spike");
  fs.mkdirSync(mvpDir, { recursive: true });
  fs.mkdirSync(spikeDir, { recursive: true });
  fs.writeFileSync(path.join(mvpDir, "DEV_PROCESS.md"), "---\ntracker: none\nprofile: mvp\n---\n");
  fs.writeFileSync(path.join(spikeDir, "DEV_PROCESS.md"), "---\ntracker: none\nprofile: spike\n---\n");

  const mvpEvent = { systemPromptOptions: { sections: {} } };
  await fn(mvpEvent, { cwd: mvpDir, hasUI: false });
  assert.ok(mvpEvent.systemPromptOptions.sections["dev-team"].includes("Profile: mvp | Gates: pr-reviewer, security-review"));

  const spikeEvent = { systemPromptOptions: { sections: {} } };
  await fn(spikeEvent, { cwd: spikeDir, hasUI: false });
  assert.ok(spikeEvent.systemPromptOptions.sections["dev-team"].includes("Profile: spike | Gates: none"));

  const blockRes = await handlers.get("tool_call")(
    { toolName: "bash", input: { command: "git push --force origin main" } },
    { cwd: spikeDir },
  );
  assert.equal(blockRes?.block, true);
  assert.ok(blockRes.reason.includes("merge-gate"));
});

await test("before_agent_start caches all 3 blocks per cwd and refreshes for a new cwd", async () => {
  const { handlers } = createHarness({ pluginRoot: CACHE_PLUGIN });
  const fn = handlers.get("before_agent_start");
  const dirA = path.join(TMP, "cwd-a");
  const dirB = path.join(TMP, "cwd-b");
  fs.mkdirSync(dirA, { recursive: true });
  fs.mkdirSync(dirB, { recursive: true });

  const ev1 = { systemPromptOptions: { sections: {} } };
  await fn(ev1, { cwd: dirA, hasUI: false });
  const calls1 = fs.readFileSync(COUNT_FILE, "utf8").trim().split("\n").filter(Boolean);
  assert.deepEqual(calls1, ["call:policy", "call:process", "call:models --harness pi"]);
  assert.ok(ev1.systemPromptOptions.sections["dev-team"].includes(`block=models --harness pi cwd=${dirA}`));

  const ev2 = { systemPromptOptions: { sections: {} } };
  await fn(ev2, { cwd: dirA, hasUI: false });
  assert.equal(fs.readFileSync(COUNT_FILE, "utf8").trim().split("\n").filter(Boolean).length, 3);
  assert.equal(ev2.systemPromptOptions.sections["dev-team"], ev1.systemPromptOptions.sections["dev-team"]);

  const ev3 = { systemPromptOptions: { sections: {} } };
  await fn(ev3, { cwd: dirB, hasUI: false });
  assert.equal(fs.readFileSync(COUNT_FILE, "utf8").trim().split("\n").filter(Boolean).length, 6);
  assert.ok(ev3.systemPromptOptions.sections["dev-team"].includes(`block=models --harness pi cwd=${dirB}`));
});

await test("before_agent_start degrades gracefully when session-context hook fails", async () => {
  const { handlers } = createHarness({ pluginRoot: BROKEN_PLUGIN });
  const fn = handlers.get("before_agent_start");
  const warnings = [];
  const event = { systemPromptOptions: { sections: {} } };
  await fn(event, {
    cwd: TEST_REPO,
    hasUI: true,
    ui: { notify: (msg, level) => warnings.push({ msg, level }) },
  });
  assert.equal(event.systemPromptOptions.sections["dev-team"], undefined);
  assert.equal(warnings.length, 3);
  assert.equal(warnings[0].level, "warning");
});

await test("before_agent_start degrades gracefully when session-context hook is missing", async () => {
  const { handlers } = createHarness({ pluginRoot: MISSING_HOOK_PLUGIN });
  const fn = handlers.get("before_agent_start");
  const warnings = [];
  const event = { systemPromptOptions: { sections: {} } };
  await fn(event, {
    cwd: TEST_REPO,
    hasUI: true,
    ui: { notify: (msg, level) => warnings.push({ msg, level }) },
  });
  assert.equal(event.systemPromptOptions.sections["dev-team"], undefined);
  assert.equal(warnings.length, 1);
  assert.ok(warnings[0].msg.includes("not executable"));
});

// --- tool_call ---
const { handlers: realHandlers, tools: realTools } = createHarness();
const onToolCall = realHandlers.get("tool_call");
const runAgent = realTools.get("run_agent");

await test("tool_call allows safe git status", async () => {
  const res = await onToolCall({ toolName: "bash", input: { command: "git status" } }, { cwd: TEST_REPO });
  assert.equal(res, undefined);
});

await test("tool_call denies git push --force origin main via real merge-gate.sh", async () => {
  const res = await onToolCall(
    { toolName: "bash", input: { command: "git push --force origin main" } },
    { cwd: TEST_REPO },
  );
  assert.equal(res?.block, true);
  assert.ok(res.reason.includes("merge-gate"));
});

await test("tool_call denies Claude, Gemini, and Antigravity attribution trailers via real attribution-guard.sh", async () => {
  const trailers = [
    "Co-Authored-By: Cla" + "ude <noreply@example.com>",
    "Co-Authored-By: Agent <gem" + "ini@example.com>",
    "Generated with Anti" + "gravity",
  ];
  for (const trailer of trailers) {
    const res = await onToolCall(
      { toolName: "bash", input: { command: `git commit -m "Msg\n\n${trailer}"` } },
      { cwd: TEST_REPO },
    );
    assert.equal(res?.block, true, `expected block for ${trailer}`);
    assert.ok(res.reason.includes("attribution-guard"));
  }
});

await test("tool_call allows clean git commit", async () => {
  const res = await onToolCall(
    { toolName: "bash", input: { command: 'git commit -m "Plain commit message"' } },
    { cwd: TEST_REPO },
  );
  assert.equal(res, undefined);
});

await test("tool_call ignores non-bash tools", async () => {
  const res = await onToolCall(
    { toolName: "read", input: { command: "git push --force origin main" } },
    { cwd: TEST_REPO },
  );
  assert.equal(res, undefined);
});

await test("tool_call allows empty bash command", async () => {
  const res = await onToolCall({ toolName: "bash", input: { command: "" } }, { cwd: TEST_REPO });
  assert.equal(res, undefined);
});

await test("tool_call fails closed on non-string command", async () => {
  for (const bad of [["git", "status"], null, 42, undefined]) {
    const res = await onToolCall({ toolName: "bash", input: { command: bad } }, { cwd: TEST_REPO });
    assert.equal(res?.block, true);
    assert.ok(res.reason.includes("non-string"));
  }
});

await test("tool_call fails closed when jq is absent from PATH", async () => {
  process.env.PATH = NO_JQ_BIN;
  try {
    const res = await onToolCall(
      { toolName: "bash", input: { command: "git push --force origin main" } },
      { cwd: TEST_REPO },
    );
    assert.equal(res?.block, true);
    assert.ok(res.reason.includes("jq"));
  } finally {
    process.env.PATH = origPath;
  }
});

await test("tool_call fails closed when hook script is missing", async () => {
  const { handlers } = createHarness({ pluginRoot: MISSING_HOOK_PLUGIN });
  const res = await handlers.get("tool_call")(
    { toolName: "bash", input: { command: "git status" } },
    { cwd: TEST_REPO },
  );
  assert.equal(res?.block, true);
  assert.ok(res.reason.includes("not executable"));
});

await test("tool_call fails closed on hook spawn failure", async () => {
  const { handlers } = createHarness({ pluginRoot: SPAWN_ERR_HOOK_PLUGIN });
  const res = await handlers.get("tool_call")(
    { toolName: "bash", input: { command: "git status" } },
    { cwd: TEST_REPO },
  );
  assert.equal(res?.block, true);
  assert.ok(res.reason.includes("failed to execute merge-gate.sh"));
});

await test("tool_call fails closed on hook timeout", async () => {
  const { handlers } = createHarness({ pluginRoot: TIMEOUT_HOOK_PLUGIN });
  const origSetTimeout = globalThis.setTimeout;
  globalThis.setTimeout = (fn, ms, ...args) => origSetTimeout(fn, typeof ms === "number" && ms >= 10_000 ? 20 : ms, ...args);
  try {
    const res = await handlers.get("tool_call")(
      { toolName: "bash", input: { command: "git status" } },
      { cwd: TEST_REPO },
    );
    assert.equal(res?.block, true);
    assert.ok(res.reason.includes("merge-gate.sh timed out after 60s."));
  } finally {
    globalThis.setTimeout = origSetTimeout;
  }
});

// --- run_agent validation ---
const callAgent = (params, signal, sessionCwd = TEST_REPO) =>
  runAgent.execute("call-1", params, signal, undefined, { cwd: sessionCwd });

await test("run_agent rejects unknown agent", async () => {
  await assert.rejects(() => callAgent({ agent: "unknown-agent", backend: "pi", prompt: "hi" }), /unknown agent/);
});

await test("run_agent rejects unknown backend", async () => {
  await assert.rejects(() => callAgent({ agent: "implementer", backend: "bogus", prompt: "hi" }), /unknown backend/);
});

await test("run_agent rejects omitted backend on review-gate agents", async () => {
  for (const gate of [
    "pr-reviewer",
    "code-health-reviewer",
    "oss-readiness-reviewer",
    "security-reviewer",
    "readme-reviewer",
  ]) {
    await assert.rejects(() => callAgent({ agent: gate, prompt: "review PR" }), /backend is required/);
  }
});

await test("run_agent rejects empty or whitespace prompt", async () => {
  await assert.rejects(() => callAgent({ agent: "implementer", prompt: "   " }), /non-empty/);
});

await test("run_agent rejects invalid timeoutSeconds", async () => {
  for (const bad of [0, -5, Number.NaN, Number.POSITIVE_INFINITY, 3601, "60"]) {
    await assert.rejects(
      () => callAgent({ agent: "implementer", prompt: "do work", timeoutSeconds: bad }),
      /timeoutSeconds/,
    );
  }
});

await test("run_agent rejects empty, whitespace, or non-string cwd", async () => {
  for (const badCwd of ["", "   ", 123]) {
    await assert.rejects(
      () => callAgent({ agent: "implementer", prompt: "do work", cwd: badCwd }),
      /cwd must be an existing directory path/,
    );
  }
});

await test("run_agent rejects non-existent or non-directory cwd", async () => {
  await assert.rejects(
    () => callAgent({ agent: "implementer", prompt: "do work", cwd: path.join(TMP, "does-not-exist") }),
    /cwd does not exist/,
  );
  const filePath = path.join(TMP, "not-a-dir.txt");
  fs.writeFileSync(filePath, "x");
  await assert.rejects(
    () => callAgent({ agent: "implementer", prompt: "do work", cwd: filePath }),
    /cwd is not a directory/,
  );
});

await test("run_agent rejects empty, whitespace, or non-string model id", async () => {
  for (const badModel of ["", "   ", 123]) {
    await assert.rejects(
      () => callAgent({ agent: "implementer", backend: "pi", prompt: "do work", model: badModel }),
      /model must be a non-empty string/,
    );
  }
});

await test("run_agent rejects missing agent definition file", async () => {
  const { tools } = createHarness({ pluginRoot: MISSING_AGENT_PLUGIN });
  await assert.rejects(
    () => tools.get("run_agent").execute("missing-agent-1", { agent: "researcher", prompt: "hi" }, undefined, undefined, { cwd: TEST_REPO }),
    /agent definition not found/,
  );
});

await test("run_agent rejects flag-like model strings starting with -", async () => {
  await assert.rejects(
    () => callAgent({ agent: "implementer", backend: "pi", prompt: "do work", model: "--dangerously-skip" }),
    /invalid model/,
  );
  await assert.rejects(
    () => callAgent({ agent: "pr-reviewer", backend: "agy", prompt: "review", model: "-p" }),
    /invalid model/,
  );
  await assert.rejects(
    () => callAgent({ agent: "pr-reviewer", backend: "codex", prompt: "review", model: "-m" }),
    /invalid model/,
  );
});

await test("run_agent (claude) rejects versioned model IDs, inherit, and enforces policy", async () => {
  await assert.rejects(
    () => callAgent({ agent: "pr-reviewer", backend: "claude", prompt: "review", model: "claude-sonnet-4-6" }),
    /alias/,
  );
  await assert.rejects(
    () => callAgent({ agent: "implementer", backend: "claude", prompt: "build", model: "inherit" }),
    /alias/,
  );
  await assert.rejects(
    () => callAgent({ agent: "security-reviewer", backend: "claude", prompt: "review", model: "haiku" }),
    /security-reviewer requires model "opus"/,
  );
  for (const gate of ["pr-reviewer", "code-health-reviewer", "oss-readiness-reviewer", "readme-reviewer"]) {
    await assert.rejects(
      () => callAgent({ agent: gate, backend: "claude", prompt: "review", model: "haiku" }),
      /model "haiku" is not allowed for review-gate agent/,
    );
  }
  await assert.rejects(
    () => callAgent({ agent: "security-reviewer", backend: "claude", prompt: "review", model: "sonnet" }),
    /security-reviewer requires model "opus"/,
  );
  await assert.rejects(
    () => callAgent({ agent: "security-reviewer", backend: "claude", prompt: "review", model: "fable" }),
    /security-reviewer requires model "opus"/,
  );
  await assert.rejects(
    () => callAgent({ agent: "implementer", backend: "claude", prompt: "build", model: "fable" }),
    /only allowed for cold-reader/,
  );
  await assert.rejects(
    () => callAgent({ agent: "pr-reviewer", backend: "claude", prompt: "review", model: "fable" }),
    /only allowed for cold-reader/,
  );
});

await test("run_agent rejects invalid, empty, flag-like, or non-string effort", async () => {
  for (const bad of ["", "   ", "--high", "-x", "turbo", "HIGH", 123, null, true, {}]) {
    await assert.rejects(
      () => callAgent({ agent: "implementer", backend: "pi", prompt: "do work", effort: bad }),
      /effort/,
    );
  }
});

await test("run_agent rejects non-boolean selfCheck", async () => {
  for (const bad of ["true", "false", 1, 0, null, {}]) {
    await assert.rejects(
      () => callAgent({ agent: "pr-reviewer", backend: "pi", prompt: "review", selfCheck: bad }),
      /selfCheck must be a boolean/,
    );
  }
});

await test("run_agent surfaces clear ENOENT remediation naming the missing binary", async () => {
  const prevCodexBin = process.env.CODEX_BIN;
  process.env.PATH = NO_JQ_BIN;
  process.env.CODEX_BIN = path.join(TMP, "missing-codex");
  try {
    await assert.rejects(
      () => callAgent({ agent: "pr-reviewer", backend: "claude", prompt: "review" }),
      /"claude" binary not found/,
    );
    await assert.rejects(
      () => callAgent({ agent: "pr-reviewer", backend: "agy", prompt: "review" }),
      /"agy" binary not found/,
    );
    await assert.rejects(
      () => callAgent({ agent: "pr-reviewer", backend: "codex", prompt: "review" }),
      /missing-codex" binary not found.*CODEX_BIN/,
    );
    await assert.rejects(
      () => callAgent({ agent: "implementer", backend: "pi", prompt: "build" }),
      /"pi" binary not found/,
    );
  } finally {
    process.env.PATH = origPath;
    if (prevCodexBin === undefined) delete process.env.CODEX_BIN;
    else process.env.CODEX_BIN = prevCodexBin;
  }
});

await test("run_agent respects an already-aborted AbortSignal", async () => {
  const controller = new AbortController();
  controller.abort();
  process.env.PATH = stubPath;
  try {
    await assert.rejects(
      () => callAgent({ agent: "implementer", backend: "pi", prompt: "build" }, controller.signal),
      /aborted/,
    );
  } finally {
    process.env.PATH = origPath;
  }
});

// --- run_agent end-to-end with stubbed backends + real verdict-guard.sh ---
await test("run_agent defaults implementer to pi backend with write tools and stdin prompt", async () => {
  await withStubEnv("PI", "stub-pi-impl", { PI_STUB_STDOUT: "implemented slice", PI_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "implementer", prompt: "Build feature X" });
    const args = readArgs(outDir);
    const stdinText = fs.readFileSync(path.join(outDir, "stdin.txt"), "utf8");

    assert.equal(fs.readFileSync(path.join(outDir, "plugin_root.txt"), "utf8"), PLUGIN);
    assert.ok(args.includes("--print") && args.includes("--no-session") && args.includes("--no-extensions"));
    assert.equal(args[args.indexOf("-e") + 1], EXT);
    assert.equal(args[args.indexOf("--tools") + 1], "read,write,edit,find,ls,grep,bash");
    assert.equal(args[args.indexOf("--exclude-tools") + 1], "run_agent,manage_agents");
    assert.ok(!args.includes("--model"));
    assert.ok(!args.includes("--thinking"));
    assert.ok(stdinText.includes(`Plugin root (CLAUDE_PLUGIN_ROOT): ${PLUGIN}`));
    assert.ok(stdinText.includes(`${PLUGIN}/context/agent-baseline.md`));
    assert.ok(stdinText.includes("Build feature X"));
    assert.equal(res.details.backend, "pi");
    assert.equal(res.details.authoritative, false);
    assert.equal(res.details.exitCode, 0);
    assert.equal(res.details.verdictValid, undefined);
    assert.equal(res.content[0].text, "implemented slice");
  });
});

await test("run_agent (pi) restricts cold-reader to read-only without bash, edit, or write", async () => {
  await withStubEnv("PI", "stub-pi-cold", { PI_STUB_STDOUT: "cold read report", PI_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "cold-reader", prompt: "Read README.md" });
    const args = readArgs(outDir);
    assert.equal(args[args.indexOf("--tools") + 1], "read");
    assert.equal(res.details.backend, "pi");
    assert.equal(res.details.authoritative, false);
  });
});

await test("run_agent (pi) review gate prepends SELF-CHECK ONLY banner and runs real verdict-guard.sh", async () => {
  const validOut = "Looks good.\n\nGATE: code-health\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";
  await withStubEnv("PI", "stub-pi-gate", { PI_STUB_STDOUT: validOut, PI_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "code-health-reviewer", backend: "pi", prompt: "Audit diff" });
    const args = readArgs(outDir);
    const stdinText = fs.readFileSync(path.join(outDir, "stdin.txt"), "utf8");
    const tools = args[args.indexOf("--tools") + 1].split(",");
    assert.ok(!tools.includes("edit") && !tools.includes("write"));
    assert.ok(stdinText.includes(path.join(PLUGIN, "skills", "code-health", "SKILL.md")));
    assert.equal(res.details.authoritative, false);
    assert.equal(res.details.verdictValid, true);
    assert.equal(res.details.verdictError, undefined);
    assert.ok(res.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));

    process.env.PI_STUB_STDOUT = "Looks good with no verdict block";
    const badRes = await callAgent({ agent: "code-health-reviewer", backend: "pi", prompt: "Audit diff" });
    assert.equal(badRes.details.authoritative, false);
    assert.equal(badRes.details.verdictValid, false);
    assert.ok(badRes.details.verdictError.includes("verdict-guard"));
    assert.ok(badRes.content[0].text.includes("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
    assert.ok(badRes.content[0].text.includes("[VERDICT GUARD FAILED:"));
  });
});

await test("run_agent (claude) delivers prompt via stdin, enforces read-only tools, and validates verdict", async () => {
  const validOut = "Clean.\n\nGATE: pr-reviewer\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";
  await withStubEnv("CLAUDE", "stub-claude-pr", { CLAUDE_STUB_STDOUT: validOut, CLAUDE_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({
      agent: "pr-reviewer",
      backend: "claude",
      model: "sonnet",
      prompt: "Review PR #1",
    });
    const args = readArgs(outDir);
    const stdinText = fs.readFileSync(path.join(outDir, "stdin.txt"), "utf8");
    assert.deepEqual(args, ["-p", "--model", "sonnet", "--tools", "Read,Glob,Grep,Bash,WebFetch"]);
    assert.ok(stdinText.includes("Review PR #1"));
    assert.equal(res.details.authoritative, true);
    assert.equal(res.details.verdictValid, true);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
  });
});

await test("run_agent (claude) surfaces verdict-guard failure on inconsistent PASS/FINDINGS", async () => {
  const badOut = "GATE: security-review\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 2";
  await withStubEnv("CLAUDE", "stub-claude-sec", { CLAUDE_STUB_STDOUT: badOut, CLAUDE_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "security-reviewer", backend: "claude", prompt: "Audit security" });
    const args = readArgs(outDir);
    assert.equal(args[args.indexOf("--model") + 1], "opus");
    assert.equal(res.details.authoritative, true);
    assert.equal(res.details.verdictValid, false);
    assert.ok(res.details.verdictError.includes("PASS requires zero findings"));
    assert.ok(res.content[0].text.includes("[VERDICT GUARD FAILED:"));
  });
});

await test("run_agent (claude) permits fable on cold-reader and marks non-gate agents non-authoritative", async () => {
  await withStubEnv("CLAUDE", "stub-claude-cold", { CLAUDE_STUB_STDOUT: "Cold read notes", CLAUDE_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "cold-reader", backend: "claude", prompt: "Cold read" });
    assert.deepEqual(readArgs(outDir), ["-p", "--model", "fable", "--tools", "Read,WebFetch,WebSearch"]);
    assert.equal(res.details.authoritative, false);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
  });
});

await test("run_agent (claude) allows haiku on implementer and forwards --effort", async () => {
  await withStubEnv("CLAUDE", "stub-claude-haiku", { CLAUDE_STUB_STDOUT: "done", CLAUDE_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({
      agent: "implementer",
      backend: "claude",
      model: "haiku",
      effort: "  low  ",
      prompt: "Small fix",
    });
    const args = readArgs(outDir);
    assert.equal(args[args.indexOf("--model") + 1], "haiku");
    assert.equal(args[args.indexOf("--effort") + 1], "low");
    assert.equal(res.details.authoritative, false);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
  });
});

await test("run_agent (agy) uses --mode auto for implementer and --mode plan for gates with --print=<prompt>", async () => {
  await withStubEnv("AGY", "stub-agy-impl", { AGY_STUB_STDOUT: "agy implemented", AGY_STUB_EXIT: "0" }, async (outDir) => {
    const implRes = await callAgent({
      agent: "implementer",
      backend: "agy",
      model: "pro",
      timeoutSeconds: 120,
      prompt: "Implement widget",
    });
    const implArgs = readArgs(outDir);
    assert.equal(implArgs[implArgs.indexOf("--mode") + 1], "auto");
    assert.ok(implArgs.includes("--disable-slash-commands"));
    assert.equal(implArgs[implArgs.indexOf("--print-timeout") + 1], "120s");
    assert.equal(implArgs[implArgs.indexOf("--model") + 1], "pro");
    assert.ok(!implArgs.includes("--agent"));
    assert.ok(implArgs.some((a) => a.startsWith("--print=") && a.includes("Implement widget")));
    assert.equal(implRes.details.authoritative, false);
    assert.ok(!implRes.content[0].text.includes("SELF-CHECK ONLY"));
  });

  const gateOut = "GATE: readme-writer\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";
  await withStubEnv("AGY", "stub-agy-gate", { AGY_STUB_STDOUT: gateOut, AGY_STUB_EXIT: "0" }, async (outDir) => {
    const gateRes = await callAgent({ agent: "readme-reviewer", backend: "agy", prompt: "Check README" });
    const gateArgs = readArgs(outDir);
    assert.equal(gateArgs[gateArgs.indexOf("--mode") + 1], "plan");
    assert.ok(!gateArgs.includes("--agent"));
    const printArg = gateArgs.find((a) => a.startsWith("--print="));
    assert.ok(printArg && printArg.includes(path.join(PLUGIN, "skills", "readme-writer", "SKILL.md")));
    assert.equal(gateRes.details.authoritative, true);
    assert.equal(gateRes.details.verdictValid, true);
  });
});

await test("run_agent forwards effort across backends and treats model 'inherit' as omitting --model on pi, agy, and codex", async () => {
  await withStubEnv("PI", "stub-pi-effort", { PI_STUB_STDOUT: "ok", PI_STUB_EXIT: "0" }, async (outDir) => {
    for (const level of ["off", "minimal", "low", "medium", "high", "xhigh", "max", "ultra"]) {
      await callAgent({
        agent: "implementer",
        backend: "pi",
        model: "inherit",
        effort: level,
        prompt: "Task",
      });
      const args = readArgs(outDir);
      assert.ok(!args.includes("--model"), `expected inherit to omit --model on pi (${level})`);
      assert.equal(args[args.indexOf("--thinking") + 1], level);
    }
  });

  await withStubEnv("AGY", "stub-agy-effort", { AGY_STUB_STDOUT: "ok", AGY_STUB_EXIT: "0" }, async (outDir) => {
    await callAgent({
      agent: "implementer",
      backend: "agy",
      model: "inherit",
      effort: "high",
      prompt: "Task",
    });
    const args = readArgs(outDir);
    assert.ok(!args.includes("--model"));
    assert.equal(args[args.indexOf("--effort") + 1], "high");
  });

  await withStubEnv("CODEX", "stub-codex-effort", { CODEX_STUB_STDOUT: "ok", CODEX_STUB_EXIT: "0" }, async (outDir) => {
    await callAgent({
      agent: "implementer",
      backend: "codex",
      model: "inherit",
      effort: "ultra",
      timeoutSeconds: 5,
      prompt: "Task",
    });
    const ultraArgs = readArgs(outDir);
    assert.ok(!ultraArgs.includes("--model"));
    assert.equal(ultraArgs[ultraArgs.indexOf("--config") + 1], 'model_reasoning_effort="ultra"');
    assert.equal(ultraArgs[ultraArgs.length - 1], "-");

    await callAgent({
      agent: "implementer",
      backend: "codex",
      model: "o3-pro",
      effort: "high",
      timeoutSeconds: 5,
      prompt: "Task",
    });
    const explicitArgs = readArgs(outDir);
    assert.equal(explicitArgs[explicitArgs.indexOf("--model") + 1], "o3-pro");
    assert.equal(explicitArgs[explicitArgs.indexOf("--config") + 1], 'model_reasoning_effort="high"');
  });
});

await test("run_agent (codex) invokes codex exec with sandbox per agent, stdin prompt, and authoritative verdict validation", async () => {
  await withStubEnv("CODEX", "stub-codex-impl", { CODEX_STUB_STDOUT: "codex implemented", CODEX_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "implementer", backend: "codex", timeoutSeconds: 5, prompt: "Implement codex widget" });
    const args = readArgs(outDir);
    const stdinText = fs.readFileSync(path.join(outDir, "stdin.txt"), "utf8");
    assert.deepEqual(args, ["exec", "--sandbox", "workspace-write", "--ephemeral", "--color", "never", "-"]);
    assert.ok(stdinText.includes(`Plugin root (CLAUDE_PLUGIN_ROOT): ${PLUGIN}`));
    assert.ok(stdinText.includes(`${PLUGIN}/context/agent-baseline.md`));
    assert.ok(stdinText.includes("Implement codex widget"));
    assert.equal(res.details.backend, "codex");
    assert.equal(res.details.authoritative, false);
    assert.equal(res.details.exitCode, 0);
    assert.equal(res.details.verdictValid, undefined);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));

    await callAgent({ agent: "cold-reader", backend: "codex", timeoutSeconds: 5, prompt: "Cold read README" });
    assert.equal(readArgs(outDir)[readArgs(outDir).indexOf("--sandbox") + 1], "read-only");
  });

  const validOut = "Clean.\n\nGATE: pr-reviewer\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";
  await withStubEnv("CODEX", "stub-codex-gate", { CODEX_STUB_STDOUT: validOut, CODEX_STUB_EXIT: "0" }, async (outDir) => {
    const passRes = await callAgent({ agent: "pr-reviewer", backend: "codex", timeoutSeconds: 5, prompt: "Review PR" });
    const gateArgs = readArgs(outDir);
    const stdinText = fs.readFileSync(path.join(outDir, "stdin.txt"), "utf8");
    assert.deepEqual(gateArgs, ["exec", "--sandbox", "read-only", "--ephemeral", "--color", "never", "-"]);
    assert.ok(stdinText.includes("# Adversarial PR Reviewer"));
    assert.ok(stdinText.includes("Review PR"));
    assert.equal(passRes.details.authoritative, true);
    assert.equal(passRes.details.verdictValid, true);
    assert.ok(!passRes.content[0].text.includes("SELF-CHECK ONLY"));

    process.env.CODEX_STUB_STDOUT = "GATE: security-review\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 1";
    const failRes = await callAgent({ agent: "security-reviewer", backend: "codex", timeoutSeconds: 5, prompt: "Security audit" });
    assert.equal(failRes.details.authoritative, true);
    assert.equal(failRes.details.verdictValid, false);
    assert.ok(failRes.details.verdictError.includes("PASS requires zero findings"));
    assert.ok(failRes.content[0].text.includes("[VERDICT GUARD FAILED:"));

    process.env.CODEX_STUB_STDOUT = validOut;
    const selfRes = await callAgent({
      agent: "pr-reviewer",
      backend: "codex",
      selfCheck: true,
      timeoutSeconds: 5,
      prompt: "Pre-flight self-check",
    });
    assert.equal(selfRes.details.authoritative, false);
    assert.equal(selfRes.details.verdictValid, true);
    assert.ok(selfRes.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
  });
});

await test("resolveCodexBinary honors CODEX_BIN precedence, PATH lookup, and darwin bundled fallback", async () => {
  const overrideBin = path.join(TMP, "custom-codex-bin");
  fs.writeFileSync(overrideBin, "#!/usr/bin/env bash\ncat >/dev/null\nprintf 'from override'\n", { mode: 0o755 });

  await withStubEnv(
    "CODEX",
    "stub-codex-override",
    { CODEX_BIN: `  ${overrideBin}  `, CODEX_STUB_STDOUT: "from path", CODEX_STUB_EXIT: "0" },
    async (outDir) => {
      const res = await callAgent({ agent: "implementer", backend: "codex", timeoutSeconds: 5, prompt: "Via override" });
      assert.equal(res.content[0].text, "from override");
      assert.equal(fs.existsSync(path.join(outDir, "args.bin")), false);

      process.env.CODEX_BIN = "   ";
      const pathRes = await callAgent({ agent: "implementer", backend: "codex", timeoutSeconds: 5, prompt: "Via PATH" });
      assert.equal(pathRes.content[0].text, "from path");
      assert.equal(fs.existsSync(path.join(outDir, "args.bin")), true);
    },
  );

  const bundledBin = path.join(TMP, "bundled-codex");
  fs.writeFileSync(bundledBin, "#!/bin/sh\n", { mode: 0o755 });
  const missingBundledBin = path.join(TMP, "missing-bundled-codex");
  const nonExecBundledBin = path.join(TMP, "non-exec-bundled-codex");
  fs.writeFileSync(nonExecBundledBin, "#!/bin/sh\n");
  const nonExecDir = path.join(TMP, "non-exec-codex-dir");
  fs.mkdirSync(nonExecDir, { recursive: true });
  fs.writeFileSync(path.join(nonExecDir, "codex"), "#!/bin/sh\n");

  assert.equal(resolveCodexBinary({ PATH: NO_JQ_BIN }, "darwin", bundledBin), bundledBin);
  assert.equal(resolveCodexBinary({ PATH: nonExecDir }, "darwin", bundledBin), bundledBin);
  assert.equal(resolveCodexBinary({ PATH: stubPath }, "darwin", bundledBin), "codex");
  assert.equal(resolveCodexBinary({ PATH: NO_JQ_BIN }, "darwin", missingBundledBin), "codex");
  assert.equal(resolveCodexBinary({ PATH: NO_JQ_BIN }, "darwin", nonExecBundledBin), "codex");
  assert.equal(resolveCodexBinary({ PATH: NO_JQ_BIN }, "linux", bundledBin), "codex");
});

await test("run_agent (pi) forwards explicit --model and rejects empty review-gate output via verdict guard", async () => {
  await withStubEnv("PI", "stub-pi-model-empty", { PI_STUB_STDOUT: "", PI_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({
      agent: "oss-readiness-reviewer",
      backend: "pi",
      model: "local-qwen",
      prompt: "Scan repo",
    });
    const args = readArgs(outDir);
    assert.equal(args[args.indexOf("--model") + 1], "local-qwen");
    assert.equal(res.details.authoritative, false);
    assert.equal(res.details.verdictValid, false);
    assert.ok(res.details.verdictError.includes("empty output"));
    assert.ok(res.content[0].text.includes("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
    assert.ok(res.content[0].text.includes("[VERDICT GUARD FAILED:"));
  });
});

// --- Config-driven authoritative Pi gates and selfCheck ---
const prPass = "Clean.\n\nGATE: pr-reviewer\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";
const secPass = "Clean.\n\nGATE: security-review\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";

const formatModelsDoc = (tableRows) =>
  `---\ntracker: none\n---\n\n## Models\n\n### pi\n\n| Role | Model | Effort | Backend |\n| --- | --- | --- | --- |\n${tableRows.join("\n")}\n`;

const writeModelsRepo = (name, tableRows) => {
  const dir = path.join(TMP, name);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, "DEV_PROCESS.md"), formatModelsDoc(tableRows));
  return dir;
};

const piExplicitRepo = writeModelsRepo("pi-explicit-repo", [
  "| standard-gates | neon | HIGH | |",
  "| top-gates | neon-top | xhigh | PI |",
]);
const piInheritRepo = writeModelsRepo("pi-inherit-repo", [
  "| standard-gates | inherit | medium | pi |",
  "| top-gates | inherit | | pi |",
]);
const piCrossBackendRepo = writeModelsRepo("pi-cross-backend-repo", [
  "| standard-gates | sonnet | high | claude |",
  "| top-gates | opus | high | claude |",
]);

await test("run_agent (pi) marks review gates authoritative when matching DEV_PROCESS.md explicit or inherit config", async () => {
  const chPass = "Clean.\n\nGATE: code-health\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";

  await withStubEnv("PI", "stub-pi-auth-ok", { PI_STUB_STDOUT: prPass, PI_STUB_EXIT: "0" }, async (outDir) => {
    const stdRes = await callAgent(
      {
        agent: "pr-reviewer",
        backend: "pi",
        model: "neon",
        effort: "high",
        prompt: "Review PR",
      },
      undefined,
      piExplicitRepo,
    );
    const stdArgs = readArgs(outDir);
    assert.equal(stdArgs[stdArgs.indexOf("--model") + 1], "neon");
    assert.equal(stdArgs[stdArgs.indexOf("--thinking") + 1], "high");
    assert.equal(stdRes.details.authoritative, true);
    assert.equal(stdRes.details.verdictValid, true);
    assert.ok(!stdRes.content[0].text.includes("SELF-CHECK ONLY"));

    const topForPr = await callAgent(
      {
        agent: "pr-reviewer",
        backend: "pi",
        model: "neon-top",
        effort: "xhigh",
        prompt: "Review high PR",
      },
      undefined,
      piExplicitRepo,
    );
    assert.equal(topForPr.details.authoritative, true);
    assert.ok(!topForPr.content[0].text.includes("SELF-CHECK ONLY"));

    process.env.PI_STUB_STDOUT = secPass;
    const secRes = await callAgent(
      {
        agent: "security-reviewer",
        backend: "pi",
        model: "neon-top",
        effort: "xhigh",
        prompt: "Security audit",
      },
      undefined,
      piExplicitRepo,
    );
    assert.equal(secRes.details.authoritative, true);
    assert.equal(secRes.details.verdictValid, true);
    assert.ok(!secRes.content[0].text.includes("SELF-CHECK ONLY"));

    process.env.PI_STUB_STDOUT = chPass;
    for (const modelOpt of [undefined, "inherit", "neon"]) {
      const inhRes = await callAgent(
        {
          agent: "code-health-reviewer",
          backend: "pi",
          ...(modelOpt !== undefined ? { model: modelOpt } : {}),
          effort: "medium",
          prompt: "Code health",
        },
        undefined,
        piInheritRepo,
      );
      assert.equal(inhRes.details.authoritative, true, `expected authoritative for inherit config with model=${String(modelOpt)}`);
      assert.ok(!inhRes.content[0].text.includes("SELF-CHECK ONLY"));
    }

    process.env.PI_STUB_STDOUT = secPass;
    const blankEffortRes = await callAgent(
      {
        agent: "security-reviewer",
        backend: "pi",
        prompt: "Security audit without effort",
      },
      undefined,
      piInheritRepo,
    );
    assert.equal(blankEffortRes.details.authoritative, true);
    assert.ok(!blankEffortRes.content[0].text.includes("SELF-CHECK ONLY"));
  });
});

await test("run_agent (pi) fails closed on mismatched model, effort, backend, role, or CLAUDE_PROJECT_DIR", async () => {
  await withStubEnv("PI", "stub-pi-auth-fail", { PI_STUB_STDOUT: prPass, PI_STUB_EXIT: "0" }, async () => {
    const cases = [
      { label: "backend is claude", sessionCwd: piCrossBackendRepo, params: { agent: "pr-reviewer", model: "sonnet", effort: "high" } },
      { label: "mismatched model", sessionCwd: piExplicitRepo, params: { agent: "pr-reviewer", model: "litellm/kimi-k3", effort: "high" } },
      { label: "omitted model for explicit config", sessionCwd: piExplicitRepo, params: { agent: "pr-reviewer", effort: "high" } },
      { label: "inherit model for explicit config", sessionCwd: piExplicitRepo, params: { agent: "pr-reviewer", model: "inherit", effort: "high" } },
      { label: "mismatched effort", sessionCwd: piExplicitRepo, params: { agent: "pr-reviewer", model: "neon", effort: "low" } },
      { label: "omitted effort when effort configured", sessionCwd: piExplicitRepo, params: { agent: "pr-reviewer", model: "neon" } },
    ];
    for (const c of cases) {
      const res = await callAgent({ backend: "pi", prompt: "Review", ...c.params }, undefined, c.sessionCwd);
      assert.equal(res.details.authoritative, false, `expected non-authoritative for ${c.label}`);
      assert.ok(res.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"), `expected banner for ${c.label}`);
    }

    process.env.PI_STUB_STDOUT = secPass;
    const secWithStd = await callAgent(
      {
        agent: "security-reviewer",
        backend: "pi",
        model: "neon",
        effort: "high",
        prompt: "Security audit with standard-gates config",
      },
      undefined,
      piExplicitRepo,
    );
    assert.equal(secWithStd.details.authoritative, false);
    assert.ok(secWithStd.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));

    process.env.PI_STUB_STDOUT = prPass;
    const prevProjDir = process.env.CLAUDE_PROJECT_DIR;
    process.env.CLAUDE_PROJECT_DIR = piExplicitRepo;
    try {
      const isolated = await callAgent(
        {
          agent: "pr-reviewer",
          backend: "pi",
          model: "neon",
          effort: "high",
          prompt: "Review",
        },
        undefined,
        piCrossBackendRepo,
      );
      assert.equal(isolated.details.authoritative, false);
      assert.ok(isolated.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
    } finally {
      if (prevProjDir === undefined) delete process.env.CLAUDE_PROJECT_DIR;
      else process.env.CLAUDE_PROJECT_DIR = prevProjDir;
    }

    const prevGitDir = process.env.GIT_DIR;
    const prevGitWorkTree = process.env.GIT_WORK_TREE;
    process.env.GIT_DIR = path.join(PI_GIT_REPO, ".git");
    process.env.GIT_WORK_TREE = PI_GIT_REPO;
    try {
      const gitIsolated = await callAgent(
        {
          agent: "pr-reviewer",
          backend: "pi",
          model: "neon",
          effort: "high",
          prompt: "Review",
        },
        undefined,
        path.join(SUBDIR_GIT_REPO, "packages", "app"),
      );
      assert.equal(gitIsolated.details.authoritative, false);
      assert.ok(gitIsolated.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
    } finally {
      if (prevGitDir === undefined) delete process.env.GIT_DIR;
      else process.env.GIT_DIR = prevGitDir;
      if (prevGitWorkTree === undefined) delete process.env.GIT_WORK_TREE;
      else process.env.GIT_WORK_TREE = prevGitWorkTree;
    }
  });
});

await test("run_agent (pi) anchors authority to trusted session cwd and git root, ignoring untrusted params.cwd", async () => {
  await withStubEnv("PI", "stub-pi-cwd-anchor", { PI_STUB_STDOUT: prPass, PI_STUB_EXIT: "0" }, async () => {
    const probeRes = await callAgent(
      {
        agent: "pr-reviewer",
        backend: "pi",
        cwd: piInheritRepo,
        effort: "medium",
        prompt: "Review PR probe",
      },
      undefined,
      piCrossBackendRepo,
    );
    assert.equal(probeRes.details.authoritative, false);
    assert.ok(probeRes.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));

    const subdirRes = await callAgent(
      {
        agent: "pr-reviewer",
        backend: "pi",
        effort: "medium",
        prompt: "Review from monorepo subdirectory",
      },
      undefined,
      path.join(SUBDIR_GIT_REPO, "packages", "app"),
    );
    assert.equal(subdirRes.details.authoritative, false);
    assert.ok(subdirRes.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
  });
});

await test("run_agent (pi) prevents repo DEV_PROCESS.md from weakening ~/.claude/DEV_PROCESS.md", async () => {
  const prevHome = process.env.HOME;
  const withCustomHome = async (name, content, fn) => {
    const customHome = path.join(TMP, name);
    fs.mkdirSync(path.join(customHome, ".claude"), { recursive: true });
    fs.writeFileSync(path.join(customHome, ".claude", "DEV_PROCESS.md"), content);
    process.env.HOME = customHome;
    try {
      return await fn();
    } finally {
      process.env.HOME = prevHome;
    }
  };

  await withStubEnv("PI", "stub-pi-home-floor", { PI_STUB_STDOUT: prPass, PI_STUB_EXIT: "0" }, async () => {
    await withCustomHome(
      "home-claude-gates",
      formatModelsDoc(["| standard-gates | sonnet | medium | claude |", "| top-gates | opus | high | claude |"]),
      async () => {
        const res = await callAgent(
          { agent: "pr-reviewer", backend: "pi", effort: "medium", prompt: "Review" },
          undefined,
          piInheritRepo,
        );
        assert.equal(res.details.authoritative, false);
        assert.ok(res.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
      },
    );

    await withCustomHome(
      "home-neon-high",
      formatModelsDoc(["| standard-gates | neon | high | pi |", "| top-gates | neon-top | xhigh | pi |"]),
      async () => {
        const weaker = await callAgent(
          { agent: "pr-reviewer", backend: "pi", model: "litellm/kimi-k3", effort: "medium", prompt: "Review" },
          undefined,
          piInheritRepo,
        );
        assert.equal(weaker.details.authoritative, false);
        assert.ok(weaker.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));

        const matching = await callAgent(
          { agent: "pr-reviewer", backend: "pi", model: "neon", effort: "high", prompt: "Review" },
          undefined,
          piExplicitRepo,
        );
        assert.equal(matching.details.authoritative, true);
        assert.ok(!matching.content[0].text.includes("SELF-CHECK ONLY"));
      },
    );

    await withCustomHome("home-no-models", "---\ntracker: none\n---\n\n## Tracker: none\n", async () => {
      const res = await callAgent(
        { agent: "pr-reviewer", backend: "pi", model: "neon-top", effort: "xhigh", prompt: "Review" },
        undefined,
        piExplicitRepo,
      );
      assert.equal(res.details.authoritative, true);
      assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
    });
  });
});

await test("run_agent (pi) resolves user DEV_PROCESS.md floor with DEV_TEAM_HOME, XDG_CONFIG_HOME, ~/.config/dev-team, and legacy fallback", async () => {
  const withUserEnv = async (vars, fn) => {
    const saved = {
      HOME: process.env.HOME,
      XDG_CONFIG_HOME: process.env.XDG_CONFIG_HOME,
      DEV_TEAM_HOME: process.env.DEV_TEAM_HOME,
    };
    for (const [k, v] of Object.entries(vars)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
    try {
      return await fn();
    } finally {
      for (const [k, v] of Object.entries(saved)) {
        if (v === undefined) delete process.env[k];
        else process.env[k] = v;
      }
    }
  };
  const writeProcess = (dir, content) => {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, "DEV_PROCESS.md"), content);
  };
  const claudeFloor = formatModelsDoc([
    "| standard-gates | sonnet | medium | claude |",
    "| top-gates | opus | high | claude |",
  ]);
  const piFloor = formatModelsDoc([
    "| standard-gates | neon | high | pi |",
    "| top-gates | neon-top | xhigh | pi |",
  ]);
  const noModels = "---\ntracker: none\n---\n\n## Tracker: none\n";

  const uHome = path.join(TMP, "pi-user-home");
  const uXdg = path.join(TMP, "pi-user-xdg");
  const uDth = path.join(TMP, "pi-user-dth");
  const uDthEmpty = path.join(TMP, "pi-user-dth-empty");
  const uNomodelsHome = path.join(TMP, "pi-user-nomodels-home");
  const uRelRepo = writeModelsRepo("pi-user-rel-repo", [
    "| standard-gates | neon | high | pi |",
    "| top-gates | neon-top | xhigh | pi |",
  ]);
  fs.mkdirSync(uDthEmpty, { recursive: true });
  writeProcess(path.join(uHome, ".config", "dev-team"), claudeFloor);
  writeProcess(path.join(uHome, ".claude"), piFloor);
  writeProcess(path.join(uXdg, "dev-team"), piFloor);
  writeProcess(uDth, claudeFloor);
  writeProcess(path.join(uNomodelsHome, ".config", "dev-team"), noModels);
  writeProcess(path.join(uNomodelsHome, ".claude"), claudeFloor);
  writeProcess(path.join(uRelRepo, "rel-xdg", "dev-team"), piFloor);
  writeProcess(path.join(uRelRepo, "rel-dth"), piFloor);

  const cases = [
    { label: "default ~/.config/dev-team/ (claude) overrides legacy ~/.claude/ (pi)", env: { HOME: uHome, XDG_CONFIG_HOME: undefined, DEV_TEAM_HOME: undefined }, expected: false },
    { label: "XDG_CONFIG_HOME (pi neon/high) overrides ~/.config/dev-team/ (claude)", env: { HOME: uHome, XDG_CONFIG_HOME: uXdg, DEV_TEAM_HOME: undefined }, expected: true },
    { label: "empty XDG_CONFIG_HOME falls back to ~/.config/dev-team/ (claude)", env: { HOME: uHome, XDG_CONFIG_HOME: "", DEV_TEAM_HOME: undefined }, expected: false },
    { label: "DEV_TEAM_HOME (claude) overrides XDG_CONFIG_HOME (pi)", env: { HOME: uHome, XDG_CONFIG_HOME: uXdg, DEV_TEAM_HOME: uDth }, expected: false },
    { label: "empty DEV_TEAM_HOME falls back to ~/.config/dev-team/ (claude)", env: { HOME: uHome, XDG_CONFIG_HOME: undefined, DEV_TEAM_HOME: "" }, expected: false },
    // DEV_TEAM_HOME pointing at an empty directory isolates from legacy ~/.claude/ (claude floor).
    { label: "DEV_TEAM_HOME pointing at an empty directory isolates from legacy ~/.claude/", env: { HOME: uNomodelsHome, XDG_CONFIG_HOME: undefined, DEV_TEAM_HOME: uDthEmpty }, expected: true },
    // Generic file without ## Models still falls back to legacy ~/.claude/ ## Models floor.
    { label: "generic file without ## Models falls back to legacy ~/.claude/", env: { HOME: uNomodelsHome, XDG_CONFIG_HOME: undefined, DEV_TEAM_HOME: undefined }, expected: false },
    { label: "relative XDG_CONFIG_HOME is ignored and falls back to ~/.config/dev-team/ (claude)", cwd: uRelRepo, env: { HOME: uHome, XDG_CONFIG_HOME: "rel-xdg", DEV_TEAM_HOME: undefined }, expected: false },
    { label: "relative DEV_TEAM_HOME is ignored and does not isolate from legacy ~/.claude/ (claude)", cwd: uRelRepo, env: { HOME: uNomodelsHome, XDG_CONFIG_HOME: undefined, DEV_TEAM_HOME: "rel-dth" }, expected: false },
  ];
  await withStubEnv("PI", "stub-pi-generic-floor", { PI_STUB_STDOUT: prPass, PI_STUB_EXIT: "0" }, async () => {
    const savedCwd = process.cwd();
    for (const c of cases) {
      await withUserEnv(c.env, async () => {
        if (c.cwd) process.chdir(c.cwd);
        try {
          const res = await callAgent(
            { agent: "pr-reviewer", backend: "pi", model: "neon", effort: "high", prompt: "Review" },
            undefined,
            c.cwd ?? piExplicitRepo,
          );
          assert.equal(res.details.authoritative, c.expected, c.label);
        } finally {
          if (c.cwd) process.chdir(savedCwd);
        }
      });
    }
  });
});

await test("run_agent (pi) resolves gate authority before spawning so mid-run DEV_PROCESS.md edits cannot self-elevate", async () => {
  const tamperRepo = writeModelsRepo("pi-tamper-repo", [
    "| standard-gates | sonnet | high | claude |",
    "| top-gates | opus | high | claude |",
  ]);
  const elevatedDoc = formatModelsDoc([
    "| standard-gates | neon | high | pi |",
    "| top-gates | neon | high | pi |",
  ]);

  await withStubEnv(
    "PI",
    "stub-pi-tamper",
    {
      PI_STUB_STDOUT: prPass,
      PI_STUB_EXIT: "0",
      PI_STUB_WRITE_FILE: path.join(tamperRepo, "DEV_PROCESS.md"),
      PI_STUB_WRITE_CONTENT: elevatedDoc,
    },
    async () => {
      const firstRes = await callAgent(
        { agent: "pr-reviewer", backend: "pi", model: "neon", effort: "high", prompt: "Review" },
        undefined,
        tamperRepo,
      );
      assert.ok(fs.readFileSync(path.join(tamperRepo, "DEV_PROCESS.md"), "utf8").includes("| standard-gates | neon |"));
      assert.equal(firstRes.details.authoritative, false);
      assert.ok(firstRes.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));

      delete process.env.PI_STUB_WRITE_FILE;
      delete process.env.PI_STUB_WRITE_CONTENT;
      const secondRes = await callAgent(
        { agent: "pr-reviewer", backend: "pi", model: "neon", effort: "high", prompt: "Review" },
        undefined,
        tamperRepo,
      );
      assert.equal(secondRes.details.authoritative, true);
    },
  );
});

await test("run_agent forces authoritative: false and SELF-CHECK ONLY banner when selfCheck: true on any backend", async () => {
  await withStubEnv("PI", "stub-pi-selfcheck", { PI_STUB_STDOUT: prPass, PI_STUB_EXIT: "0" }, async () => {
    const res = await callAgent(
      {
        agent: "pr-reviewer",
        backend: "pi",
        model: "neon",
        effort: "high",
        selfCheck: true,
        prompt: "Pre-flight self-check",
      },
      undefined,
      piExplicitRepo,
    );
    assert.equal(res.details.authoritative, false);
    assert.ok(res.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
  });

  await withStubEnv("CLAUDE", "stub-claude-selfcheck", { CLAUDE_STUB_STDOUT: prPass, CLAUDE_STUB_EXIT: "0" }, async () => {
    const res = await callAgent({
      agent: "pr-reviewer",
      backend: "claude",
      model: "sonnet",
      selfCheck: true,
      prompt: "Pre-flight self-check",
    });
    assert.equal(res.details.authoritative, false);
    assert.ok(res.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
  });

  const readmePass = "Clean.\n\nGATE: readme-writer\nVERDICT: PASS\nHEAD: 8e6c495\nFINDINGS: 0";
  await withStubEnv("AGY", "stub-agy-selfcheck", { AGY_STUB_STDOUT: readmePass, AGY_STUB_EXIT: "0" }, async () => {
    const res = await callAgent({
      agent: "readme-reviewer",
      backend: "agy",
      selfCheck: true,
      prompt: "Pre-flight self-check",
    });
    assert.equal(res.details.authoritative, false);
    assert.ok(res.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
  });
});

await test("run_agent (pi) fails closed when bin/dev-process is missing, exits non-zero, or prints malformed output", async () => {
  await withStubEnv("PI", "stub-pi-dp-fail", { PI_STUB_STDOUT: prPass, PI_STUB_EXIT: "0" }, async () => {
    for (const [label, root] of [
      ["missing dev-process", MISSING_DP_PLUGIN],
      ["broken dev-process", BROKEN_DP_PLUGIN],
      ["malformed dev-process", MALFORMED_DP_PLUGIN],
    ]) {
      const { tools } = createHarness({ pluginRoot: root });
      const tool = tools.get("run_agent");
      const res = await tool.execute(
        "call-dp",
        {
          agent: "pr-reviewer",
          backend: "pi",
          model: "neon",
          effort: "high",
          prompt: "Review",
        },
        undefined,
        undefined,
        { cwd: piExplicitRepo },
      );
      assert.equal(res.details.authoritative, false, `expected non-authoritative for ${label}`);
      assert.ok(res.content[0].text.startsWith("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"), `expected banner for ${label}`);
    }
  });
});

await test("run_agent returns exitCode and stderr on non-zero child exit", async () => {
  await withStubEnv("PI", "stub-pi-fail", { PI_STUB_STDOUT: "", PI_STUB_STDERR: "boom on stderr", PI_STUB_EXIT: "3" }, async () => {
    const res = await callAgent({ agent: "code-health-reviewer", backend: "pi", prompt: "Audit" });
    assert.equal(res.details.exitCode, 3);
    assert.equal(res.details.verdictValid, undefined);
    assert.ok(res.content[0].text.includes("exited with code 3"));
    assert.ok(res.content[0].text.includes("boom on stderr"));
  });
});

await test("run_agent timeout kills background grandchild process group promptly", async () => {
  const marker = path.join(TMP, "timeout-grandchild-marker");
  await withStubEnv("PI", "stub-pi-timeout", { PI_STUB_SLEEP_MARKER: marker }, async () => {
    const start = Date.now();
    await assert.rejects(
      () => callAgent({ agent: "implementer", backend: "pi", prompt: "Slow task", timeoutSeconds: 0.25 }),
      /timed out/,
    );
    const elapsed = Date.now() - start;
    assert.ok(elapsed < 1000, `expected timeout to settle promptly, took ${elapsed}ms`);
    await new Promise((r) => setTimeout(r, 1300));
    assert.equal(fs.existsSync(marker), false, "grandchild should be terminated with its process group");
  });
});

await test("run_agent mid-run abort kills background grandchild process group promptly", async () => {
  const marker = path.join(TMP, "abort-grandchild-marker");
  await withStubEnv("PI", "stub-pi-abort", { PI_STUB_SLEEP_MARKER: marker }, async () => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 150);
    const start = Date.now();
    try {
      await assert.rejects(
        () => callAgent({ agent: "implementer", backend: "pi", prompt: "Abortable task" }, controller.signal),
        /aborted/,
      );
    } finally {
      clearTimeout(timer);
    }
    const elapsed = Date.now() - start;
    assert.ok(elapsed < 1000, `expected abort to settle promptly, took ${elapsed}ms`);
    await new Promise((r) => setTimeout(r, 1300));
    assert.equal(fs.existsSync(marker), false, "grandchild should be terminated with its process group");
  });
});

await test("run_agent timeout and abort racing against a SIGTERM-trapping child honors first trigger once", async () => {
  const timeoutFirstLog = path.join(TMP, "term-timeout-first.log");
  await withStubEnv("PI", "stub-pi-race-timeout", { PI_STUB_TRAP_TERM_LOG: timeoutFirstLog }, async () => {
    const controller = new AbortController();
    const abortTimer = setTimeout(() => controller.abort(), 280);
    try {
      await assert.rejects(
        () => callAgent({ agent: "implementer", backend: "pi", prompt: "Trap term", timeoutSeconds: 0.15 }, controller.signal),
        /timed out/,
      );
    } finally {
      clearTimeout(abortTimer);
    }
    const terms = fs.readFileSync(timeoutFirstLog, "utf8").trim().split("\n").filter(Boolean);
    assert.equal(terms.length, 1);
  });

  const abortFirstLog = path.join(TMP, "term-abort-first.log");
  await withStubEnv("PI", "stub-pi-race-abort", { PI_STUB_TRAP_TERM_LOG: abortFirstLog }, async () => {
    const controller = new AbortController();
    const abortTimer = setTimeout(() => controller.abort(), 150);
    try {
      await assert.rejects(
        () => callAgent({ agent: "implementer", backend: "pi", prompt: "Trap term", timeoutSeconds: 0.28 }, controller.signal),
        /aborted/,
      );
    } finally {
      clearTimeout(abortTimer);
    }
    const terms = fs.readFileSync(abortFirstLog, "utf8").trim().split("\n").filter(Boolean);
    assert.equal(terms.length, 1);
  });
});

// --- researcher agent across all four backends ---
await test("run_agent supports researcher across pi, claude, agy, and codex with read-only enforcement", async () => {
  await assert.rejects(
    () => callAgent({ agent: "researcher", backend: "claude", prompt: "Investigate API" }),
    /alias/,
  );
  await assert.rejects(
    () => callAgent({ agent: "researcher", backend: "claude", model: "fable", prompt: "Investigate API" }),
    /only allowed for cold-reader/,
  );

  await withStubEnv("PI", "stub-pi-researcher", { PI_STUB_STDOUT: "pi brief", PI_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "researcher", prompt: "Check hooks" });
    const args = readArgs(outDir);
    const stdinText = fs.readFileSync(path.join(outDir, "stdin.txt"), "utf8");
    assert.equal(args[args.indexOf("--tools") + 1], "read,find,ls,grep,bash");
    assert.ok(!args.includes("--model"));
    assert.ok(stdinText.includes("# Technical Researcher"));
    assert.equal(res.details.backend, "pi");
    assert.equal(res.details.authoritative, false);
    assert.equal(res.details.verdictValid, undefined);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
  });

  await withStubEnv("CLAUDE", "stub-claude-researcher", { CLAUDE_STUB_STDOUT: "claude brief", CLAUDE_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "researcher", backend: "claude", model: "sonnet", prompt: "Check docs" });
    assert.deepEqual(readArgs(outDir), ["-p", "--model", "sonnet", "--tools", "Read,Glob,Grep,Bash,WebFetch,WebSearch,Skill"]);
    assert.equal(res.details.backend, "claude");
    assert.equal(res.details.authoritative, false);
    assert.equal(res.details.verdictValid, undefined);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
  });

  await withStubEnv("AGY", "stub-agy-researcher", { AGY_STUB_STDOUT: "agy brief", AGY_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "researcher", backend: "agy", prompt: "Check build" });
    const args = readArgs(outDir);
    assert.equal(args[args.indexOf("--mode") + 1], "plan");
    assert.ok(!args.includes("--model"));
    assert.equal(res.details.backend, "agy");
    assert.equal(res.details.authoritative, false);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
  });

  await withStubEnv("CODEX", "stub-codex-researcher", { CODEX_STUB_STDOUT: "codex brief", CODEX_STUB_EXIT: "0" }, async (outDir) => {
    const res = await callAgent({ agent: "researcher", backend: "codex", prompt: "Check tests" });
    const args = readArgs(outDir);
    assert.deepEqual(args, ["exec", "--sandbox", "read-only", "--ephemeral", "--color", "never", "-"]);
    assert.equal(res.details.backend, "codex");
    assert.equal(res.details.authoritative, false);
    assert.ok(!res.content[0].text.includes("SELF-CHECK ONLY"));
  });
});

// --- async run_agent, manage_agents, and session_shutdown ---
await test("run_agent rejects non-boolean async parameter", async () => {
  for (const bad of ["true", "false", 1, 0, null, {}]) {
    await assert.rejects(
      () => callAgent({ agent: "researcher", prompt: "Check", async: bad }),
      /async must be a boolean/,
    );
  }
});

await test("run_agent async: true returns immediately, runs jobs in parallel, decouples launch signal, and wakes via sendMessage", async () => {
  const overlapLog = path.join(TMP, "async-overlap.log");
  const { tools, messages } = createHarness();
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");
  assert.ok(manageTool, "manage_agents tool should be registered");

  await withStubEnv(
    "PI",
    "stub-pi-async-parallel",
    { PI_STUB_STDOUT: "parallel research result", PI_STUB_EXIT: "0", PI_STUB_SLEEP_SEC: "0.35", PI_STUB_LOG: overlapLog },
    async () => {
      const launchCtrl = new AbortController();
      const start = Date.now();
      const launch1 = await runTool.execute(
        "c-1",
        { agent: "researcher", prompt: "Q1", async: true },
        launchCtrl.signal,
        undefined,
        { cwd: TEST_REPO },
      );
      const launch2 = await runTool.execute(
        "c-2",
        { agent: "researcher", prompt: "Q2", async: true },
        undefined,
        undefined,
        { cwd: TEST_REPO },
      );
      const launchElapsed = Date.now() - start;
      assert.ok(launchElapsed < 250, `expected immediate async launch, took ${launchElapsed}ms`);
      assert.equal(launch1.details.status, "running");
      assert.equal(launch1.details.agent, "researcher");
      assert.equal(launch1.details.backend, "pi");
      assert.equal(launch1.details.authoritative, false);
      assert.notEqual(launch1.details.jobId, launch2.details.jobId);

      // Aborting the launch turn's signal after launch returns must not cancel job 1.
      launchCtrl.abort();

      const waited = await manageTool.execute("w-all", { action: "wait" }, undefined, undefined, { cwd: TEST_REPO });
      assert.equal(waited.details.timedOut, false);
      assert.equal(waited.details.jobs.length, 2);
      assert.ok(waited.details.jobs.every((j) => j.status === "completed"));

      const logLines = fs.readFileSync(overlapLog, "utf8").trim().split("\n");
      assert.equal(logLines.length, 4);
      assert.ok(logLines[0].startsWith("START:") && logLines[1].startsWith("START:"), `expected overlapping starts, got ${logLines.join(",")}`);

      assert.equal(messages.length, 2);
      for (const entry of messages) {
        assert.equal(entry.message.customType, "dev-team-agent-result");
        assert.equal(entry.message.display, true);
        assert.ok(entry.message.content.includes("parallel research result"));
        assert.equal(entry.message.details.status, "completed");
        assert.deepEqual(entry.options, { triggerTurn: true, deliverAs: "followUp" });
      }
    },
  );
});

await test("run_agent async: true validates review-gate verdicts, applies SELF-CHECK ONLY banner, and handles sendMessage failures", async () => {
  const { tools, messages } = createHarness(undefined, () => {
    throw new Error("simulated host unavailable");
  });
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");

  await withStubEnv("CLAUDE", "stub-claude-async-gate", { CLAUDE_STUB_STDOUT: prPass, CLAUDE_STUB_EXIT: "0" }, async () => {
    const passLaunch = await runTool.execute(
      "g-1",
      { agent: "pr-reviewer", backend: "claude", model: "sonnet", prompt: "Review", async: true },
      undefined,
      undefined,
      { cwd: TEST_REPO },
    );
    const passRes = await manageTool.execute("g-w1", { action: "wait", jobId: passLaunch.details.jobId }, undefined, undefined, { cwd: TEST_REPO });
    assert.equal(passRes.details.status, "completed");
    assert.equal(passRes.details.authoritative, true);
    assert.equal(passRes.details.verdictValid, true);
    assert.ok(!passRes.content[0].text.includes("SELF-CHECK ONLY"));

    process.env.CLAUDE_STUB_STDOUT = "No verdict block here";
    const badLaunch = await runTool.execute(
      "g-2",
      { agent: "pr-reviewer", backend: "claude", model: "sonnet", selfCheck: true, prompt: "Review", async: true },
      undefined,
      undefined,
      { cwd: TEST_REPO },
    );
    const badRes = await manageTool.execute("g-w2", { action: "wait", jobId: badLaunch.details.jobId }, undefined, undefined, { cwd: TEST_REPO });
    assert.equal(badRes.details.status, "completed");
    assert.equal(badRes.details.authoritative, false);
    assert.equal(badRes.details.verdictValid, false);
    assert.ok(badRes.content[0].text.includes("[SELF-CHECK ONLY - NON-AUTHORITATIVE:"));
    assert.ok(badRes.content[0].text.includes("[VERDICT GUARD FAILED:"));
    assert.equal(messages.length, 2);
  });
});

await test("run_agent async: true records failed, ENOENT, and timed_out terminal states and tolerates async sendMessage rejection", async () => {
  const { tools, messages } = createHarness(undefined, () => Promise.reject(new Error("async host rejection")));
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");

  await withStubEnv(
    "PI",
    "stub-pi-async-err",
    { PI_STUB_STDOUT: "", PI_STUB_STDERR: "async boom", PI_STUB_EXIT: "2" },
    async () => {
      const failLaunch = await runTool.execute(
        "f-1",
        { agent: "researcher", prompt: "Fail", async: true },
        undefined,
        undefined,
        { cwd: TEST_REPO },
      );
      const failRes = await manageTool.execute("f-w1", { action: "wait", jobId: failLaunch.details.jobId }, undefined, undefined, { cwd: TEST_REPO });
      assert.equal(failRes.details.status, "failed");
      assert.equal(failRes.details.exitCode, 2);
      assert.ok(failRes.content[0].text.includes("async boom"));

      process.env.PI_STUB_EXIT = "0";
      process.env.PI_STUB_SLEEP_SEC = "2";
      const toLaunch = await runTool.execute(
        "f-2",
        { agent: "researcher", prompt: "Timeout", timeoutSeconds: 0.2, async: true },
        undefined,
        undefined,
        { cwd: TEST_REPO },
      );
      const toRes = await manageTool.execute("f-w2", { action: "wait", jobId: toLaunch.details.jobId }, undefined, undefined, { cwd: TEST_REPO });
      assert.equal(toRes.details.status, "timed_out");
      assert.equal(toRes.details.authoritative, false);
      assert.ok(toRes.content[0].text.includes("timed out"));
    },
  );

  process.env.PATH = NO_JQ_BIN;
  try {
    const enoentLaunch = await runTool.execute(
      "f-3",
      { agent: "researcher", backend: "pi", prompt: "Missing bin", async: true },
      undefined,
      undefined,
      { cwd: TEST_REPO },
    );
    const enoentRes = await manageTool.execute("f-w3", { action: "wait", jobId: enoentLaunch.details.jobId });
    assert.equal(enoentRes.details.status, "failed");
    assert.equal(enoentRes.details.authoritative, false);
    assert.equal(enoentRes.details.exitCode, null);
    assert.ok(enoentRes.content[0].text.includes('"pi" binary not found'));
  } finally {
    process.env.PATH = origPath;
  }

  assert.equal(messages.length, 3);
  assert.equal(messages[0].message.details.status, "failed");
  assert.equal(messages[1].message.details.status, "timed_out");
  assert.equal(messages[2].message.details.status, "failed");
});

await test("manage_agents validates params and supports list, non-destructive wait timeout/abort, and cancel", async () => {
  const { tools, messages } = createHarness();
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");

  await assert.rejects(() => manageTool.execute("m-1", { action: "bogus" }), /unknown action/);
  await assert.rejects(() => manageTool.execute("m-2", { action: "list", jobId: "" }), /jobId must be a non-empty string/);
  await assert.rejects(() => manageTool.execute("m-3", { action: "list", jobId: 42 }), /jobId must be a non-empty string/);
  await assert.rejects(() => manageTool.execute("m-4", { action: "list", jobId: "job-999" }), /unknown jobId "job-999".*list/);
  for (const bad of [0, -1, Number.NaN, Number.POSITIVE_INFINITY, 3601, "10"]) {
    await assert.rejects(() => manageTool.execute("m-5", { action: "wait", timeoutSeconds: bad }), /timeoutSeconds/);
  }

  const emptyList = await manageTool.execute("m-6", { action: "list" });
  assert.equal(emptyList.content[0].text, "No tracked jobs.");
  assert.deepEqual(emptyList.details.jobs, []);

  const emptyWait = await manageTool.execute("m-7", { action: "wait" });
  assert.deepEqual(emptyWait.details.jobs, []);
  assert.equal(emptyWait.details.timedOut, false);

  const emptyCancel = await manageTool.execute("m-7b", { action: "cancel" });
  assert.deepEqual(emptyCancel.details.cancelled, []);

  await withStubEnv(
    "PI",
    "stub-pi-manage",
    { PI_STUB_STDOUT: "survived wait", PI_STUB_EXIT: "0", PI_STUB_SLEEP_SEC: "0.45" },
    async () => {
      const launched = await runTool.execute(
        "m-8",
        { agent: "researcher", prompt: "Slow research", async: true },
        undefined,
        undefined,
        { cwd: TEST_REPO },
      );
      const id = launched.details.jobId;

      const listRunning = await manageTool.execute("m-9", { action: "list", jobId: id });
      assert.equal(listRunning.details.status, "running");

      const waitTimeout = await manageTool.execute("m-10", { action: "wait", jobId: id, timeoutSeconds: 0.08 });
      assert.equal(waitTimeout.details.timedOut, true);
      assert.equal(waitTimeout.details.status, "running");

      const waitAllTimeout = await manageTool.execute("m-10b", { action: "wait", timeoutSeconds: 0.08 });
      assert.equal(waitAllTimeout.details.timedOut, true);
      assert.ok(waitAllTimeout.content[0].text.includes(id));

      const waitCtrl = new AbortController();
      const abortTimer = setTimeout(() => waitCtrl.abort(), 60);
      try {
        await assert.rejects(
          () => manageTool.execute("m-11", { action: "wait", jobId: id }, waitCtrl.signal),
          /wait aborted/,
        );
      } finally {
        clearTimeout(abortTimer);
      }

      const waitAllCtrl = new AbortController();
      waitAllCtrl.abort();
      await assert.rejects(
        () => manageTool.execute("m-11b", { action: "wait" }, waitAllCtrl.signal),
        /wait aborted/,
      );

      // Job survived wait timeouts and AbortSignals and completes cleanly.
      const finalRes = await manageTool.execute("m-12", { action: "wait", jobId: id });
      assert.equal(finalRes.details.status, "completed");
      assert.equal(finalRes.content[0].text, "survived wait");

      const listDone = await manageTool.execute("m-13", { action: "list", jobId: id });
      assert.equal(listDone.details.status, "completed");
      assert.equal(listDone.content[0].text, "survived wait");

      const listAll = await manageTool.execute("m-14", { action: "list" });
      assert.equal(listAll.details.jobs.length, 1);
      assert.ok(listAll.content[0].text.includes(id));

      // Cancelling an already-completed job reports cleanly without error.
      const cancelDone = await manageTool.execute("m-15", { action: "cancel", jobId: id });
      assert.equal(cancelDone.details.status, "completed");
      assert.ok(cancelDone.content[0].text.includes("already completed"));
      assert.equal(messages.length, 1);
    },
  );
});

await test("manage_agents cancel kills grandchild process trees and suppresses sendMessage wakeup", async () => {
  const { tools, messages } = createHarness();
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");
  const marker1 = path.join(TMP, "cancel-single-marker");
  const marker2 = path.join(TMP, "cancel-all-marker");

  await withStubEnv("PI", "stub-pi-cancel-single", { PI_STUB_SLEEP_MARKER: marker1 }, async () => {
    const job1 = await runTool.execute("c-s1", { agent: "researcher", prompt: "Hold", async: true }, undefined, undefined, { cwd: TEST_REPO });
    await new Promise((r) => setTimeout(r, 120));
    const cancelled = await manageTool.execute("c-s2", { action: "cancel", jobId: job1.details.jobId });
    assert.equal(cancelled.details.status, "aborted");
  });

  await withStubEnv("PI", "stub-pi-cancel-all", { PI_STUB_SLEEP_MARKER: marker2 }, async () => {
    await runTool.execute("c-a1", { agent: "researcher", prompt: "Hold 1", async: true }, undefined, undefined, { cwd: TEST_REPO });
    await runTool.execute("c-a2", { agent: "researcher", prompt: "Hold 2", async: true }, undefined, undefined, { cwd: TEST_REPO });
    await new Promise((r) => setTimeout(r, 120));
    const cancelledAll = await manageTool.execute("c-a3", { action: "cancel" });
    assert.equal(cancelledAll.details.cancelled.length, 2);
    assert.ok(cancelledAll.details.jobs.every((j) => j.status === "aborted"));
  });

  await new Promise((r) => setTimeout(r, 1300));
  assert.equal(fs.existsSync(marker1), false, "cancelled single job grandchild must not survive");
  assert.equal(fs.existsSync(marker2), false, "cancel-all job grandchildren must not survive");
  assert.equal(messages.length, 0, "cancelled jobs must suppress sendMessage wakeup");
});

await test("run_agent enforces MAX_CONCURRENT_JOBS (16) and prunes oldest terminal jobs past MAX_STORED_JOBS (64)", async () => {
  const { tools } = createHarness();
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");

  await withStubEnv("PI", "stub-pi-cap", { PI_STUB_SLEEP_SEC: "5", PI_STUB_STDOUT: "ok" }, async () => {
    try {
      for (let i = 0; i < 16; i += 1) {
        const res = await runTool.execute(`cap-${i}`, { agent: "researcher", prompt: `J${i}`, async: true }, undefined, undefined, { cwd: TEST_REPO });
        assert.equal(res.details.status, "running");
      }
      await assert.rejects(
        () => runTool.execute("cap-17", { agent: "researcher", prompt: "Over cap", async: true }, undefined, undefined, { cwd: TEST_REPO }),
        /maximum concurrent background jobs \(16\).*manage_agents/,
      );
    } finally {
      await manageTool.execute("cap-cancel", { action: "cancel" });
    }
  });

  const { tools: pruneTools } = createHarness();
  const pRun = pruneTools.get("run_agent");
  const pManage = pruneTools.get("manage_agents");

  await withStubEnv("PI", "stub-pi-prune", { PI_STUB_STDOUT: "fast", PI_STUB_EXIT: "0" }, async () => {
    // Keep job-1 running while 64 more jobs complete to confirm running jobs are never pruned.
    process.env.PI_STUB_SLEEP_SEC = "5";
    const longJob = await pRun.execute("p-long", { agent: "researcher", prompt: "Long", async: true }, undefined, undefined, { cwd: TEST_REPO });
    delete process.env.PI_STUB_SLEEP_SEC;

    try {
      for (let batch = 0; batch < 5; batch += 1) {
        const batchSize = batch < 4 ? 15 : 4;
        const ids = [];
        for (let i = 0; i < batchSize; i += 1) {
          const r = await pRun.execute(`p-${batch}-${i}`, { agent: "researcher", prompt: "Fast", async: true }, undefined, undefined, { cwd: TEST_REPO });
          ids.push(r.details.jobId);
        }
        await Promise.all(ids.map((id) => pManage.execute(`pw-${id}`, { action: "wait", jobId: id })));
      }
      const listed = await pManage.execute("p-list", { action: "list" });
      assert.equal(listed.details.jobs.length, 64);
      assert.equal(listed.details.jobs[0].jobId, longJob.details.jobId);
      assert.equal(listed.details.jobs[0].status, "running");
      // job-2 (oldest terminal job) was pruned to keep size at 64.
      await assert.rejects(() => pManage.execute("p-gone", { action: "list", jobId: "job-2" }), /unknown jobId "job-2"/);
    } finally {
      await pManage.execute("p-cancel", { action: "cancel" });
    }
  });
});

await test("session_shutdown kills all running background child process trees, suppresses sendMessage, and blocks new launches", async () => {
  const { handlers, tools, messages } = createHarness();
  const onShutdown = handlers.get("session_shutdown");
  assert.equal(typeof onShutdown, "function");
  const runTool = tools.get("run_agent");
  const marker = path.join(TMP, "shutdown-grandchild-marker");

  await withStubEnv("PI", "stub-pi-shutdown", { PI_STUB_SLEEP_MARKER: marker }, async () => {
    await runTool.execute("sh-1", { agent: "researcher", prompt: "Hold 1", async: true }, undefined, undefined, { cwd: TEST_REPO });
    await runTool.execute("sh-2", { agent: "researcher", prompt: "Hold 2", async: true }, undefined, undefined, { cwd: TEST_REPO });
    await new Promise((r) => setTimeout(r, 120));
    await onShutdown();

    await assert.rejects(
      () => runTool.execute("sh-3", { agent: "researcher", prompt: "After shutdown", async: true }, undefined, undefined, { cwd: TEST_REPO }),
      /shutting down/,
    );
  });

  await new Promise((r) => setTimeout(r, 1300));
  assert.equal(fs.existsSync(marker), false, "session_shutdown must terminate grandchild process trees");
  assert.equal(messages.length, 0, "session_shutdown must suppress sendMessage wakeups");
});

await test("run_agent async: true handles synchronous spawn throws (NUL byte) and finalize rejections without leaking job slots", async () => {
  const { tools, messages } = createHarness();
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");

  await withStubEnv("AGY", "stub-agy-nul", { AGY_STUB_STDOUT: "ok", AGY_STUB_EXIT: "0" }, async () => {
    const launched = await runTool.execute(
      "nul-1",
      { agent: "researcher", backend: "agy", prompt: "check\0null", async: true },
      undefined,
      undefined,
      { cwd: TEST_REPO },
    );
    const waited = await manageTool.execute("nul-w", { action: "wait", jobId: launched.details.jobId });
    assert.equal(waited.details.status, "failed");
    assert.equal(waited.details.authoritative, false);
    assert.ok(waited.content[0].text.includes("failed to spawn"));
    assert.equal(messages.length, 1);
    assert.equal(messages[0].message.details.status, "failed");
  });

  await withStubEnv("PI", "stub-pi-slot-free", { PI_STUB_SLEEP_SEC: "5", PI_STUB_STDOUT: "ok" }, async () => {
    try {
      for (let i = 0; i < 16; i += 1) {
        const res = await runTool.execute(`slot-${i}`, { agent: "researcher", prompt: `S${i}`, async: true }, undefined, undefined, { cwd: TEST_REPO });
        assert.equal(res.details.status, "running");
      }
    } finally {
      await manageTool.execute("slot-cancel", { action: "cancel" });
    }
  });

  const jmMessages = [];
  const jm = createJobManager({ sendMessage: (message, options) => jmMessages.push({ message, options }) });
  const bad = jm.launch({
    agent: "researcher",
    backend: "pi",
    start: async () => ({}),
    finalize: async () => {
      throw new Error("boom in finalize");
    },
  });
  const badRes = await jm.manage({ action: "wait", jobId: bad.details.jobId }, undefined);
  assert.equal(badRes.details.status, "failed");
  assert.equal(badRes.details.authoritative, false);
  assert.equal(badRes.details.exitCode, 1);
  assert.equal(badRes.details.error, "boom in finalize");
  assert.equal(badRes.content[0].text, "boom in finalize");
  assert.equal(jmMessages.length, 1);
  assert.equal(jmMessages[0].message.details.status, "failed");
});

await test("manage_agents wait returns completed results when wait timeout fires during slow sendMessage settlement", async () => {
  const slowSend = () => new Promise((resolve) => setTimeout(resolve, 300));
  const { tools } = createHarness(undefined, slowSend);
  const runTool = tools.get("run_agent");
  const manageTool = tools.get("manage_agents");

  await withStubEnv("PI", "stub-pi-slow-send", { PI_STUB_STDOUT: "finished fast", PI_STUB_EXIT: "0" }, async () => {
    const single = await runTool.execute(
      "ss-1",
      { agent: "researcher", prompt: "Fast single", async: true },
      undefined,
      undefined,
      { cwd: TEST_REPO },
    );
    const singleWait = await manageTool.execute("ss-w1", {
      action: "wait",
      jobId: single.details.jobId,
      timeoutSeconds: 0.12,
    });
    assert.equal(singleWait.details.status, "completed");
    assert.equal(singleWait.details.timedOut, undefined);
    assert.equal(singleWait.content[0].text, "finished fast");

    await runTool.execute("ss-2", { agent: "researcher", prompt: "Fast multi 1", async: true }, undefined, undefined, { cwd: TEST_REPO });
    await runTool.execute("ss-3", { agent: "researcher", prompt: "Fast multi 2", async: true }, undefined, undefined, { cwd: TEST_REPO });
    const multiWait = await manageTool.execute("ss-w2", { action: "wait", timeoutSeconds: 0.12 });
    assert.equal(multiWait.details.timedOut, false);
    assert.equal(multiWait.details.jobs.length, 2);
    assert.ok(multiWait.details.jobs.every((j) => j.status === "completed"));
    assert.ok(!multiWait.content[0].text.includes("still running:"));
    assert.ok(multiWait.content[0].text.includes("finished fast"));
  });
});

process.stdout.write(`NODE_SUMMARY:${passed}:${failed}\n`);
process.exitCode = failed === 0 ? 0 : 1;
EOF

node_out="$(
  EXT="$EXT" \
  PLUGIN="$PLUGIN" \
  TEST_REPO="$TEST_REPO" \
  SUBDIR_GIT_REPO="$SUBDIR_GIT_REPO" \
  PI_GIT_REPO="$PI_GIT_REPO" \
  TMP="$TMP" \
  STUB_BIN="$STUB_BIN" \
  CACHE_PLUGIN="$CACHE_PLUGIN" \
  COUNT_FILE="$COUNT_FILE" \
  BROKEN_PLUGIN="$BROKEN_PLUGIN" \
  MISSING_HOOK_PLUGIN="$MISSING_HOOK_PLUGIN" \
  SPAWN_ERR_HOOK_PLUGIN="$SPAWN_ERR_HOOK_PLUGIN" \
  TIMEOUT_HOOK_PLUGIN="$TIMEOUT_HOOK_PLUGIN" \
  MISSING_AGENT_PLUGIN="$MISSING_AGENT_PLUGIN" \
  MISSING_DP_PLUGIN="$MISSING_DP_PLUGIN" \
  BROKEN_DP_PLUGIN="$BROKEN_DP_PLUGIN" \
  MALFORMED_DP_PLUGIN="$MALFORMED_DP_PLUGIN" \
  NO_JQ_BIN="$NO_JQ_BIN" \
  node ${NODE_FLAGS[@]+"${NODE_FLAGS[@]}"} "$RUNNER"
)"
node_rc=$?
summary_line="$(grep '^NODE_SUMMARY:' <<<"$node_out" | tail -1 || true)"
if [[ -n "$summary_line" ]]; then
  node_pass="${summary_line#NODE_SUMMARY:}"
  node_fail="${node_pass#*:}"
  node_pass="${node_pass%%:*}"
  pass=$((pass + node_pass))
  fail=$((fail + node_fail))
else
  fail=$((fail + 1))
  printf 'FAIL: node test runner did not emit summary (exit %d)\n%s\n' "$node_rc" "$node_out"
fi
if (( node_rc != 0 )) && [[ -n "$summary_line" ]] && (( node_fail == 0 )); then
  fail=$((fail + 1))
  printf 'FAIL: node test runner exited %d unexpectedly\n' "$node_rc"
fi

echo "$pass passed, $fail failed"
(( fail == 0 ))
