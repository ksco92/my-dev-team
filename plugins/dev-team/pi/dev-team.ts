/**
 * Pi extension adapter for the dev-team plugin.
 * Delegates session context and bash guards to plugins/dev-team/hooks/*.sh and
 * registers the run_agent and manage_agents tools over pi, claude, agy, and codex backends.
 */
import { spawn } from "node:child_process";
import type { ChildProcess } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import type { TSchema } from "typebox";

const EXTENSION_PATH = fileURLToPath(import.meta.url);
const DEFAULT_PLUGIN_ROOT = path.resolve(path.dirname(EXTENSION_PATH), "..");

const REVIEW_GATES_LIST = [
  "pr-reviewer",
  "code-health-reviewer",
  "oss-readiness-reviewer",
  "security-reviewer",
  "readme-reviewer",
] as const;

const CANONICAL_AGENTS = ["implementer", ...REVIEW_GATES_LIST, "cold-reader", "researcher"] as const;
type CanonicalAgent = (typeof CANONICAL_AGENTS)[number];

const REVIEW_GATES: ReadonlySet<string> = new Set(REVIEW_GATES_LIST);
const READ_ONLY_AGENTS: ReadonlySet<string> = new Set([...REVIEW_GATES_LIST, "cold-reader", "researcher"]);

const BACKENDS = ["pi", "claude", "agy", "codex"] as const;
type Backend = (typeof BACKENDS)[number];

const MANAGE_ACTIONS = ["list", "wait", "cancel"] as const;
type ManageAction = (typeof MANAGE_ACTIONS)[number];

const CLAUDE_MODEL_ALIASES_LIST = ["haiku", "sonnet", "opus", "fable"] as const;
const CLAUDE_MODEL_ALIASES: ReadonlySet<string> = new Set(CLAUDE_MODEL_ALIASES_LIST);
const EFFORT_LEVELS_LIST = ["off", "minimal", "low", "medium", "high", "xhigh", "max", "ultra"] as const;
type EffortLevel = (typeof EFFORT_LEVELS_LIST)[number];
const EFFORT_LEVELS: ReadonlySet<string> = new Set(EFFORT_LEVELS_LIST);
const WRITE_TOOLS_CLAUDE: ReadonlySet<string> = new Set(["Edit", "MultiEdit", "Write"]);
const CODEX_MACOS_BUNDLED_BIN = "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex";

const PI_TOOL_MAP: Readonly<Record<string, readonly string[]>> = {
  Read: ["read"],
  Glob: ["find", "ls"],
  Grep: ["grep"],
  Bash: ["bash"],
  Edit: ["edit"],
  MultiEdit: ["edit"],
  Write: ["write"],
};

const HOOK_TIMEOUT_MS = 10_000;
const MERGE_GATE_TIMEOUT_MS = 60_000;
const DEFAULT_AGENT_TIMEOUT_SECONDS = 600;
const MAX_AGENT_TIMEOUT_SECONDS = 3_600;
const MAX_OUTPUT_BYTES = 4 * 1024 * 1024;
const MAX_CONCURRENT_JOBS = 16;
const MAX_STORED_JOBS = 64;
const CANCEL_SETTLE_TIMEOUT_SECONDS = 3;

const SELF_CHECK_BANNER =
  "[SELF-CHECK ONLY - NON-AUTHORITATIVE: Do NOT record in gate-ledger; re-run without selfCheck using a configured gate model/effort (or claude/agy/codex backend) for authoritative merge-gate verdicts.]";

const RUN_AGENT_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["agent", "prompt"],
  properties: {
    agent: {
      type: "string",
      enum: [...CANONICAL_AGENTS],
      description: "Canonical dev-team agent name from plugins/dev-team/agents/*.md.",
    },
    backend: {
      type: "string",
      enum: [...BACKENDS],
      description:
        'Execution backend ("pi", "claude", "agy", or "codex"). Required for review-gate agents; defaults to "pi" for implementer, cold-reader, and researcher.',
    },
    prompt: {
      type: "string",
      description: "Task brief for the subagent.",
    },
    cwd: {
      type: "string",
      description: "Working directory for the subagent (defaults to the session cwd).",
    },
    model: {
      type: "string",
      description: `Optional model override. For backend "claude", alias-only (${CLAUDE_MODEL_ALIASES_LIST.map((a) => `"${a}"`).join(", ")}); "inherit" omits --model on "pi", "agy", and "codex".`,
    },
    effort: {
      type: "string",
      enum: [...EFFORT_LEVELS_LIST],
      description: "Optional reasoning effort level.",
    },
    selfCheck: {
      type: "boolean",
      description: "When true on a review-gate agent, marks the run non-authoritative regardless of ## Models config.",
    },
    async: {
      type: "boolean",
      description:
        "When true, launch the subagent in the background and return a jobId immediately; completion delivers the result via sendMessage.",
    },
    timeoutSeconds: {
      type: "number",
      description: `Execution timeout in seconds (default ${DEFAULT_AGENT_TIMEOUT_SECONDS}, max ${MAX_AGENT_TIMEOUT_SECONDS}).`,
    },
  },
} as const;

const MANAGE_AGENTS_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["action"],
  properties: {
    action: {
      type: "string",
      enum: [...MANAGE_ACTIONS],
      description: 'Operation on background run_agent jobs: "list", "wait", or "cancel".',
    },
    jobId: {
      type: "string",
      description: "Optional job ID; when omitted, applies to all tracked (list) or all running (wait, cancel) jobs.",
    },
    timeoutSeconds: {
      type: "number",
      description: `Optional wait timeout in seconds (> 0 and <= ${MAX_AGENT_TIMEOUT_SECONDS}); does not cancel running jobs on timeout.`,
    },
  },
} as const;

interface ExtensionOptions {
  pluginRoot?: string;
}

interface CommandResult {
  exitCode: number | null;
  stdout: string;
  stderr: string;
  timedOut: boolean;
  aborted: boolean;
  errorCode?: string;
  errorMessage?: string;
}

interface AgentDefinition {
  tools: string[];
  model?: string;
  skills: string[];
  body: string;
}

interface RunAgentParams {
  agent?: unknown;
  backend?: unknown;
  prompt?: unknown;
  cwd?: unknown;
  model?: unknown;
  effort?: unknown;
  selfCheck?: unknown;
  async?: unknown;
  timeoutSeconds?: unknown;
}

interface ValidatedRunAgentParams {
  agent: CanonicalAgent;
  backend: Backend;
  prompt: string;
  workDir: string;
  model?: string;
  effort?: EffortLevel;
  selfCheck: boolean;
  async: boolean;
  timeoutSeconds: number;
}

interface ManageAgentsParams {
  action?: unknown;
  jobId?: unknown;
  timeoutSeconds?: unknown;
}

interface ValidatedManageAgentsParams {
  action: ManageAction;
  jobId?: string;
  timeoutSeconds?: number;
}

interface ResolvedRoleModel {
  model: string;
  effort: string;
  backend: string;
}

interface RunAgentDetails {
  agent: CanonicalAgent;
  backend: Backend;
  authoritative: boolean;
  exitCode: number;
  verdictValid?: boolean;
  verdictError?: string;
}

type JobStatus = "running" | "completed" | "failed" | "timed_out" | "aborted";

interface RunAgentAsyncLaunchDetails {
  jobId: string;
  status: "running";
  agent: CanonicalAgent;
  backend: Backend;
  authoritative: false;
}

interface JobTerminalDetails {
  jobId: string;
  status: Exclude<JobStatus, "running">;
  agent: CanonicalAgent;
  backend: Backend;
  authoritative: boolean;
  exitCode: number | null;
  verdictValid?: boolean;
  verdictError?: string;
  error?: string;
}

interface JobSummary {
  jobId: string;
  agent: CanonicalAgent;
  backend: Backend;
  status: JobStatus;
  startedAt: string;
  finishedAt?: string;
  authoritative: boolean;
  exitCode?: number | null;
  verdictValid?: boolean;
}

interface JobRecord {
  id: string;
  agent: CanonicalAgent;
  backend: Backend;
  status: JobStatus;
  startedAt: string;
  finishedAt?: string;
  abortController: AbortController;
  suppressedWakeup: boolean;
  output?: string;
  error?: string;
  details?: JobTerminalDetails;
  completion: Promise<void>;
}

interface ToolTextResult<TDetails = Record<string, unknown>> {
  content: [{ type: "text"; text: string }];
  details: TDetails;
}

interface VerdictResult {
  verdictValid: boolean;
  verdictError?: string;
}

function isExecutableFile(filePath: string): boolean {
  try {
    if (!fs.statSync(filePath).isFile()) return false;
    fs.accessSync(filePath, fs.constants.X_OK);
    return true;
  } catch {
    return false;
  }
}

function hasExecutableOnPath(pathEnv: string | undefined, name: string): boolean {
  for (const dir of (pathEnv ?? "").split(path.delimiter)) {
    if (dir && isExecutableFile(path.join(dir, name))) return true;
  }
  return false;
}

export function resolveCodexBinary(
  env: NodeJS.ProcessEnv,
  platform: NodeJS.Platform = process.platform,
  bundledBin: string = CODEX_MACOS_BUNDLED_BIN,
): string {
  const override = env.CODEX_BIN?.trim();
  if (override) return override;
  if (hasExecutableOnPath(env.PATH, "codex")) return "codex";
  if (platform === "darwin" && isExecutableFile(bundledBin)) return bundledBin;
  return "codex";
}

function collectStream(stream: NodeJS.ReadableStream | null): () => string {
  const chunks: Buffer[] = [];
  let bytes = 0;
  stream?.on("data", (chunk: Buffer) => {
    if (bytes >= MAX_OUTPUT_BYTES) return;
    const slice = bytes + chunk.length > MAX_OUTPUT_BYTES ? chunk.subarray(0, MAX_OUTPUT_BYTES - bytes) : chunk;
    chunks.push(slice);
    bytes += slice.length;
  });
  return () => Buffer.concat(chunks).toString("utf8");
}

interface RunCommandOptions {
  cwd?: string;
  env: NodeJS.ProcessEnv;
  stdin?: string;
  timeoutMs: number;
  signal?: AbortSignal;
}

function killProcessTree(child: ChildProcess, sig: NodeJS.Signals): void {
  try {
    if (process.platform !== "win32" && child.pid) process.kill(-child.pid, sig);
    else child.kill(sig);
  } catch {}
}

function runCommand(command: string, args: string[], options: RunCommandOptions): Promise<CommandResult> {
  if (options.signal?.aborted) {
    return Promise.resolve({ exitCode: null, stdout: "", stderr: "", timedOut: false, aborted: true });
  }

  return new Promise((resolve) => {
    const child = spawn(command, args, {
      cwd: options.cwd,
      env: options.env,
      detached: process.platform !== "win32",
      stdio: [options.stdin !== undefined ? "pipe" : "ignore", "pipe", "pipe"],
    });
    const readStdout = collectStream(child.stdout);
    const readStderr = collectStream(child.stderr);
    let timedOut = false;
    let aborted = false;
    let settled = false;
    let killTimer: ReturnType<typeof setTimeout> | undefined;

    const terminate = (reason: "abort" | "timeout"): void => {
      if (killTimer) return;
      if (reason === "abort") aborted = true;
      else timedOut = true;
      clearTimeout(timeoutHandle);
      options.signal?.removeEventListener("abort", onAbort);
      killProcessTree(child, "SIGTERM");
      killTimer = setTimeout(() => killProcessTree(child, "SIGKILL"), 2_000);
      killTimer.unref?.();
    };

    const finish = (exitCode: number | null, err?: NodeJS.ErrnoException): void => {
      if (settled) return;
      settled = true;
      clearTimeout(timeoutHandle);
      if (killTimer) clearTimeout(killTimer);
      options.signal?.removeEventListener("abort", onAbort);
      const base = { exitCode, stdout: readStdout(), stderr: readStderr(), timedOut, aborted };
      resolve(err ? { ...base, errorCode: err.code, errorMessage: err.message } : base);
    };

    const onAbort = (): void => terminate("abort");
    options.signal?.addEventListener("abort", onAbort, { once: true });

    const timeoutHandle = setTimeout(() => terminate("timeout"), options.timeoutMs);
    timeoutHandle.unref?.();

    child.on("error", (err: NodeJS.ErrnoException) => finish(null, err));
    child.on("close", (code) => finish(code));
    if (options.stdin !== undefined && child.stdin) {
      child.stdin.on("error", () => {});
      child.stdin.end(options.stdin);
    }
  });
}

function parseAgentFile(raw: string, pluginRoot: string): AgentDefinition {
  const normalized = raw.replace(/\r\n/g, "\n");
  const match = /^---\n([\s\S]*?)\n---\n?([\s\S]*)$/.exec(normalized);
  const frontmatter = match ? match[1] : "";
  const body = (match ? match[2] : normalized).replaceAll("${CLAUDE_PLUGIN_ROOT}", pluginRoot);

  const scalars = new Map<string, string>();
  const lists = new Map<string, string[]>();
  let currentListKey: string | undefined;

  for (const line of frontmatter.split("\n")) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;

    if (currentListKey && trimmed.startsWith("- ")) {
      lists.get(currentListKey)?.push(trimmed.slice(2).trim().replace(/^['"]|['"]$/g, ""));
      continue;
    }

    currentListKey = undefined;
    const colon = line.indexOf(":");
    if (colon === -1) continue;

    const key = line.slice(0, colon).trim();
    const val = line.slice(colon + 1).trim();
    if (!val) {
      lists.set(key, []);
      currentListKey = key;
    } else {
      scalars.set(key, val.replace(/^['"]|['"]$/g, ""));
    }
  }

  const toolsRaw = lists.get("tools") ?? (scalars.get("tools") ? scalars.get("tools")!.split(",") : []);
  const skillsRaw = lists.get("skills") ?? (scalars.get("skills") ? scalars.get("skills")!.split(",") : []);
  return {
    tools: toolsRaw.map((t) => t.trim()).filter(Boolean),
    model: scalars.get("model")?.trim() || undefined,
    skills: skillsRaw.map((s) => s.trim()).filter(Boolean),
    body,
  };
}

function mapPiTools(agent: CanonicalAgent, canonicalTools: string[]): string[] {
  const mapped: string[] = [];
  const seen = new Set<string>();
  const isReadOnly = READ_ONLY_AGENTS.has(agent);

  for (const tool of canonicalTools) {
    for (const piTool of PI_TOOL_MAP[tool] ?? []) {
      if (isReadOnly && (piTool === "edit" || piTool === "write")) continue;
      if (agent === "cold-reader" && piTool === "bash") continue;
      if (!seen.has(piTool)) {
        seen.add(piTool);
        mapped.push(piTool);
      }
    }
  }
  return mapped;
}

function extractHookReason(hookName: string, result: CommandResult): string {
  try {
    const parsed = JSON.parse(result.stdout) as {
      hookSpecificOutput?: { permissionDecisionReason?: unknown };
    };
    const reason = parsed?.hookSpecificOutput?.permissionDecisionReason;
    if (typeof reason === "string" && reason.trim()) return reason.trim();
  } catch {}
  return result.stderr.trim() || result.stdout.trim() || `blocked by ${hookName}`;
}

function resolveWorkDir(rawCwd: unknown, defaultCwd: string): string {
  const workDir = rawCwd === undefined ? defaultCwd : rawCwd;
  if (typeof workDir !== "string" || !workDir.trim()) {
    throw new Error("run_agent: cwd must be an existing directory path.");
  }
  let stat: fs.Stats;
  try {
    stat = fs.statSync(workDir);
  } catch {
    throw new Error(`run_agent: cwd does not exist: ${workDir}`);
  }
  if (!stat.isDirectory()) throw new Error(`run_agent: cwd is not a directory: ${workDir}`);
  return workDir;
}

function validateRunAgentParams(rawParams: unknown, defaultCwd: string): ValidatedRunAgentParams {
  const params = (rawParams ?? {}) as RunAgentParams;
  if (typeof params.agent !== "string" || !(CANONICAL_AGENTS as readonly string[]).includes(params.agent)) {
    throw new Error(
      `run_agent: unknown agent "${String(params.agent ?? "")}". Expected one of: ${CANONICAL_AGENTS.join(", ")}.`,
    );
  }
  const agent = params.agent as CanonicalAgent;

  let backend: Backend;
  if (params.backend === undefined) {
    if (REVIEW_GATES.has(agent)) {
      throw new Error(
        `run_agent: backend is required for review-gate agent "${agent}" (expected one of: ${BACKENDS.join(", ")}).`,
      );
    }
    backend = "pi";
  } else if (typeof params.backend === "string" && (BACKENDS as readonly string[]).includes(params.backend)) {
    backend = params.backend as Backend;
  } else {
    throw new Error(`run_agent: unknown backend "${String(params.backend)}". Expected one of: ${BACKENDS.join(", ")}.`);
  }

  if (typeof params.prompt !== "string" || params.prompt.trim().length === 0) {
    throw new Error("run_agent: prompt must be a non-empty string.");
  }

  const workDir = resolveWorkDir(params.cwd, defaultCwd);

  let model: string | undefined;
  if (params.model !== undefined) {
    if (typeof params.model !== "string" || !params.model.trim()) {
      throw new Error("run_agent: model must be a non-empty string when provided.");
    }
    const trimmedModel = params.model.trim();
    if (trimmedModel.startsWith("-") || /[\s\0]/.test(trimmedModel)) {
      throw new Error(`run_agent: invalid model "${trimmedModel}" (must not start with "-" or contain whitespace).`);
    }
    model = trimmedModel;
  }

  let effort: EffortLevel | undefined;
  if (params.effort !== undefined) {
    const trimmedEffort = typeof params.effort === "string" ? params.effort.trim() : "";
    if (!EFFORT_LEVELS.has(trimmedEffort)) {
      throw new Error(
        `run_agent: invalid effort "${String(params.effort)}". Expected one of: ${EFFORT_LEVELS_LIST.join(", ")}.`,
      );
    }
    effort = trimmedEffort as EffortLevel;
  }

  if (params.selfCheck !== undefined && typeof params.selfCheck !== "boolean") {
    throw new Error("run_agent: selfCheck must be a boolean when provided.");
  }
  const selfCheck = params.selfCheck ?? false;

  if (params.async !== undefined && typeof params.async !== "boolean") {
    throw new Error("run_agent: async must be a boolean when provided.");
  }
  const isAsync = params.async ?? false;

  const timeoutSeconds = params.timeoutSeconds ?? DEFAULT_AGENT_TIMEOUT_SECONDS;
  if (typeof timeoutSeconds !== "number" || !Number.isFinite(timeoutSeconds) || timeoutSeconds <= 0 || timeoutSeconds > MAX_AGENT_TIMEOUT_SECONDS) {
    throw new Error(`run_agent: timeoutSeconds must be a finite number > 0 and <= ${MAX_AGENT_TIMEOUT_SECONDS}.`);
  }

  return { agent, backend, prompt: params.prompt.trim(), workDir, model, effort, selfCheck, async: isAsync, timeoutSeconds };
}

function validateManageAgentsParams(rawParams: unknown): ValidatedManageAgentsParams {
  const params = (rawParams ?? {}) as ManageAgentsParams;
  if (typeof params.action !== "string" || !(MANAGE_ACTIONS as readonly string[]).includes(params.action)) {
    throw new Error(
      `manage_agents: unknown action "${String(params.action ?? "")}". Expected one of: ${MANAGE_ACTIONS.join(", ")}.`,
    );
  }
  const action = params.action as ManageAction;

  let jobId: string | undefined;
  if (params.jobId !== undefined) {
    if (typeof params.jobId !== "string" || !params.jobId.trim()) {
      throw new Error("manage_agents: jobId must be a non-empty string when provided.");
    }
    jobId = params.jobId.trim();
  }

  let timeoutSeconds: number | undefined;
  if (params.timeoutSeconds !== undefined) {
    if (
      typeof params.timeoutSeconds !== "number" ||
      !Number.isFinite(params.timeoutSeconds) ||
      params.timeoutSeconds <= 0 ||
      params.timeoutSeconds > MAX_AGENT_TIMEOUT_SECONDS
    ) {
      throw new Error(`manage_agents: timeoutSeconds must be a finite number > 0 and <= ${MAX_AGENT_TIMEOUT_SECONDS}.`);
    }
    timeoutSeconds = params.timeoutSeconds;
  }

  return { action, jobId, timeoutSeconds };
}

function assembleAgentPrompt(pluginRoot: string, agentDef: AgentDefinition, prompt: string): string {
  const sections = [`Plugin root (CLAUDE_PLUGIN_ROOT): ${pluginRoot}`];
  if (agentDef.skills.length > 0) {
    const skillPaths = agentDef.skills.map((skill) => path.join(pluginRoot, "skills", skill, "SKILL.md"));
    sections.push(`Preloaded skill(s): read ${skillPaths.join(", ")} before starting.`);
  }
  sections.push(agentDef.body.trim(), `## Task\n\n${prompt}`);
  return sections.join("\n\n");
}

function buildClaudeInvocation(
  params: ValidatedRunAgentParams,
  agentDef: AgentDefinition,
  assembledPrompt: string,
): { binary: string; args: string[]; stdin: string } {
  const resolvedModel = params.model ?? agentDef.model;
  if (!resolvedModel || !CLAUDE_MODEL_ALIASES.has(resolvedModel)) {
    const allowed = CLAUDE_MODEL_ALIASES_LIST.map((a) => `"${a}"`).join(", ");
    throw new Error(`run_agent (claude): model must be an alias (${allowed}), got "${resolvedModel ?? ""}".`);
  }
  if (params.agent === "security-reviewer" && resolvedModel !== "opus") {
    throw new Error(`run_agent (claude): security-reviewer requires model "opus" (got "${resolvedModel}").`);
  }
  if (REVIEW_GATES.has(params.agent) && resolvedModel === "haiku") {
    throw new Error(`run_agent (claude): model "haiku" is not allowed for review-gate agent "${params.agent}".`);
  }
  if (params.agent !== "cold-reader" && resolvedModel === "fable") {
    throw new Error(`run_agent (claude): model "fable" is only allowed for cold-reader (got "${params.agent}").`);
  }
  const claudeTools = READ_ONLY_AGENTS.has(params.agent)
    ? agentDef.tools.filter((t) => !WRITE_TOOLS_CLAUDE.has(t))
    : agentDef.tools;
  return {
    binary: "claude",
    args: [
      "-p",
      "--model",
      resolvedModel,
      ...(params.effort ? ["--effort", params.effort] : []),
      ...(claudeTools.length > 0 ? ["--tools", claudeTools.join(",")] : []),
    ],
    stdin: assembledPrompt,
  };
}

function buildCodexInvocation(
  params: ValidatedRunAgentParams,
  explicitModel: string | undefined,
  assembledPrompt: string,
  env: NodeJS.ProcessEnv,
): { binary: string; args: string[]; stdin: string } {
  return {
    binary: resolveCodexBinary(env),
    args: [
      "exec",
      "--sandbox",
      READ_ONLY_AGENTS.has(params.agent) ? "read-only" : "workspace-write",
      "--ephemeral",
      "--color",
      "never",
      ...(explicitModel ? ["--model", explicitModel] : []),
      ...(params.effort ? ["--config", `model_reasoning_effort="${params.effort}"`] : []),
      "-",
    ],
    stdin: assembledPrompt,
  };
}

function buildBackendInvocation(
  params: ValidatedRunAgentParams,
  agentDef: AgentDefinition,
  assembledPrompt: string,
  env: NodeJS.ProcessEnv,
): { binary: string; args: string[]; stdin?: string } {
  if (params.backend === "claude") {
    return buildClaudeInvocation(params, agentDef, assembledPrompt);
  }
  const explicitModel = params.model && params.model !== "inherit" ? params.model : undefined;
  if (params.backend === "codex") {
    return buildCodexInvocation(params, explicitModel, assembledPrompt, env);
  }
  if (params.backend === "agy") {
    return {
      binary: "agy",
      args: [
        "--mode",
        READ_ONLY_AGENTS.has(params.agent) ? "plan" : "auto",
        "--disable-slash-commands",
        "--print-timeout",
        `${Math.ceil(params.timeoutSeconds)}s`,
        ...(explicitModel ? ["--model", explicitModel] : []),
        ...(params.effort ? ["--effort", params.effort] : []),
        `--print=${assembledPrompt}`,
      ],
    };
  }
  const piTools = mapPiTools(params.agent, agentDef.tools);
  return {
    binary: "pi",
    args: [
      "--print",
      "--no-session",
      "--no-extensions",
      "-e",
      EXTENSION_PATH,
      "--tools",
      piTools.join(","),
      "--exclude-tools",
      "run_agent,manage_agents",
      ...(explicitModel ? ["--model", explicitModel] : []),
      ...(params.effort ? ["--thinking", params.effort] : []),
      "--",
      "Follow the agent instructions and task provided on stdin.",
    ],
    stdin: assembledPrompt,
  };
}

function parseModelOutput(stdout: string): ResolvedRoleModel | undefined {
  const fields = new Map<string, string>();
  for (const rawLine of stdout.replace(/\r\n/g, "\n").split("\n")) {
    if (!rawLine) continue;
    const eq = rawLine.indexOf("=");
    if (eq <= 0) return undefined;
    const key = rawLine.slice(0, eq);
    if (fields.has(key)) return undefined;
    fields.set(key, rawLine.slice(eq + 1).trim());
  }
  const model = fields.get("model");
  const effort = fields.get("effort");
  const backend = fields.get("backend");
  if (!model || effort === undefined || !backend) return undefined;
  return { model, effort, backend };
}

async function matchesPiGateRole(
  devProcessPath: string,
  cwd: string,
  extraArgs: readonly string[],
  env: NodeJS.ProcessEnv,
  roles: readonly string[],
  params: ValidatedRunAgentParams,
  signal: AbortSignal | undefined,
): Promise<boolean> {
  for (const role of roles) {
    const res = await runCommand(devProcessPath, ["model", "pi", role, ...extraArgs], {
      cwd,
      env,
      timeoutMs: HOOK_TIMEOUT_MS,
      signal,
    });
    if (res.aborted) return false;
    if (res.errorCode || res.timedOut || res.exitCode !== 0) continue;
    const resolved = parseModelOutput(res.stdout);
    if (!resolved || resolved.backend.toLowerCase() !== "pi") continue;
    const modelMatches =
      resolved.model === "inherit" ||
      (params.model !== undefined && params.model !== "inherit" && params.model === resolved.model);
    const resolvedEffort = resolved.effort.toLowerCase();
    const effortMatches = !resolvedEffort || params.effort === resolvedEffort;
    if (modelMatches && effortMatches) return true;
  }
  return false;
}

async function resolveGateAuthoritative(
  pluginRoot: string,
  defaultCwd: string,
  params: ValidatedRunAgentParams,
  signal: AbortSignal | undefined,
): Promise<boolean> {
  if (!REVIEW_GATES.has(params.agent) || params.selfCheck) return false;
  if (params.backend !== "pi") return true;

  const devProcessPath = path.join(pluginRoot, "bin", "dev-process");
  if (!isExecutableFile(devProcessPath) || !defaultCwd) return false;
  try {
    if (!fs.statSync(defaultCwd).isDirectory()) return false;
  } catch {
    return false;
  }

  const dpEnv: NodeJS.ProcessEnv = { ...process.env, CLAUDE_PLUGIN_ROOT: pluginRoot };
  delete dpEnv.CLAUDE_PROJECT_DIR;
  delete dpEnv.GIT_DIR;
  delete dpEnv.GIT_WORK_TREE;
  delete dpEnv.GIT_COMMON_DIR;

  const roles =
    params.agent === "security-reviewer" ? (["top-gates"] as const) : (["standard-gates", "top-gates"] as const);
  if (!(await matchesPiGateRole(devProcessPath, defaultCwd, [], dpEnv, roles, params, signal))) return false;

  const devTeamHome = process.env.DEV_TEAM_HOME;
  const xdgConfigHome = process.env.XDG_CONFIG_HOME;
  const home = process.env.HOME;
  const userCandidates: string[] = [];
  if (devTeamHome) {
    userCandidates.push(path.join(devTeamHome, "DEV_PROCESS.md"));
  } else {
    const configRoot = xdgConfigHome || (home ? path.join(home, ".config") : undefined);
    if (configRoot) userCandidates.push(path.join(configRoot, "dev-team", "DEV_PROCESS.md"));
    if (home) userCandidates.push(path.join(home, ".claude", "DEV_PROCESS.md"));
  }
  const existingUserFiles = new Set(userCandidates.filter((f) => fs.existsSync(f)).map((f) => path.resolve(f)));
  if (existingUserFiles.size === 0) return true;

  const queryModelsPath = async (cwd: string, extraArgs: readonly string[]): Promise<string | undefined> => {
    const res = await runCommand(devProcessPath, ["models-path", ...extraArgs], {
      cwd,
      env: dpEnv,
      timeoutMs: HOOK_TIMEOUT_MS,
      signal,
    });
    if (res.aborted || res.errorCode || res.timedOut || res.exitCode !== 0) return undefined;
    const out = res.stdout.trim();
    return out ? path.resolve(out) : undefined;
  };

  const activeModelsPath = await queryModelsPath(defaultCwd, []);
  if (!activeModelsPath) return false;
  if (existingUserFiles.has(activeModelsPath)) return true;

  const tier2Dir = path.join(pluginRoot, "context");
  const machineModelsPath = await queryModelsPath(tier2Dir, ["--repo", tier2Dir]);
  if (!machineModelsPath) return false;
  if (!existingUserFiles.has(machineModelsPath)) return true;
  return matchesPiGateRole(devProcessPath, tier2Dir, ["--repo", tier2Dir], dpEnv, roles, params, signal);
}

async function validateGateVerdict(
  agent: CanonicalAgent,
  stdout: string,
  pluginRoot: string,
  workDir: string,
  env: NodeJS.ProcessEnv,
): Promise<VerdictResult> {
  if (!stdout.trim()) {
    return { verdictValid: false, verdictError: "verdict-guard: review gate produced empty output with no verdict block." };
  }
  if (!hasExecutableOnPath(env.PATH, "jq")) {
    return { verdictValid: false, verdictError: "verdict-guard: jq is required on PATH to validate review-gate verdicts." };
  }
  const guardPath = path.join(pluginRoot, "hooks", "verdict-guard.sh");
  const guardRes = await runCommand(guardPath, [], {
    cwd: workDir,
    env,
    stdin: JSON.stringify({ agent_type: agent, stop_hook_active: false, last_assistant_message: stdout }),
    timeoutMs: HOOK_TIMEOUT_MS,
  });
  if (guardRes.errorCode || guardRes.timedOut) {
    return {
      verdictValid: false,
      verdictError: guardRes.timedOut
        ? "verdict-guard timed out."
        : `verdict-guard failed to run: ${guardRes.errorMessage ?? guardRes.errorCode}`,
    };
  }
  if (guardRes.exitCode === 0) return { verdictValid: true };
  return {
    verdictValid: false,
    verdictError:
      guardRes.stderr.trim() || guardRes.stdout.trim() || `verdict-guard exited with code ${guardRes.exitCode}`,
  };
}

function formatRunAgentResult(
  params: ValidatedRunAgentParams,
  binary: string,
  res: CommandResult,
  authoritative: boolean,
  verdict: VerdictResult | undefined,
): { content: [{ type: "text"; text: string }]; details: RunAgentDetails } {
  const exitCode = res.exitCode ?? 1;
  const isGate = REVIEW_GATES.has(params.agent);
  const banners: string[] = [];
  if (isGate && !authoritative) banners.push(SELF_CHECK_BANNER);
  if (verdict && !verdict.verdictValid) {
    banners.push(`[VERDICT GUARD FAILED: ${verdict.verdictError ?? "missing or invalid verdict block"}]`);
  }

  let body = res.stdout.trimEnd();
  if (exitCode !== 0) {
    const parts = [`[${binary} exited with code ${exitCode}]`];
    if (body) parts.push(body);
    if (res.stderr.trim()) parts.push(res.stderr.trim());
    body = parts.join("\n\n");
  } else if (!body && res.stderr.trim()) {
    body = res.stderr.trim();
  }

  const details: RunAgentDetails = {
    agent: params.agent,
    backend: params.backend,
    authoritative,
    exitCode,
    ...(verdict
      ? { verdictValid: verdict.verdictValid, ...(verdict.verdictError ? { verdictError: verdict.verdictError } : {}) }
      : {}),
  };
  return {
    content: [{ type: "text", text: [...banners, body].filter(Boolean).join("\n\n") }],
    details,
  };
}

async function loadSessionContext(
  pluginRoot: string,
  cwd: string,
  contextCache: Map<string, string>,
  notifyWarn: (message: string) => void,
): Promise<string | undefined> {
  const cached = contextCache.get(cwd);
  if (cached) return cached;

  const scriptPath = path.join(pluginRoot, "hooks", "session-context.sh");
  if (!isExecutableFile(scriptPath)) {
    notifyWarn(`dev-team: session-context hook not executable: ${scriptPath}`);
    return undefined;
  }

  const hookEnv: NodeJS.ProcessEnv = { ...process.env, CLAUDE_PLUGIN_ROOT: pluginRoot };
  delete hookEnv.CLAUDE_PROJECT_DIR;
  const payload = JSON.stringify({ cwd });
  const spawnCwd = fs.existsSync(cwd) ? cwd : undefined;

  const blocks: ReadonlyArray<readonly [string, string[]]> = [
    ["policy", ["policy"]],
    ["process", ["process"]],
    ["models", ["models", "--harness", "pi"]],
  ];
  const parts: string[] = [];
  let hadError = false;
  for (const [label, args] of blocks) {
    const res = await runCommand(scriptPath, args, {
      cwd: spawnCwd,
      env: hookEnv,
      stdin: payload,
      timeoutMs: HOOK_TIMEOUT_MS,
    });
    if (res.errorCode || res.timedOut || res.exitCode !== 0) {
      hadError = true;
      const detail = res.timedOut ? "timed out" : res.errorMessage || res.stderr.trim() || `exit ${res.exitCode}`;
      notifyWarn(`dev-team: session-context (${label}) failed: ${detail}`);
      continue;
    }
    const text = res.stdout.trim();
    if (!text) continue;
    parts.push(label === "policy" ? `Plugin root (\`\${CLAUDE_PLUGIN_ROOT}\`): \`${pluginRoot}\`\n\n${text}` : text);
  }

  const combined = parts.join("\n\n");
  if (!combined) return undefined;
  if (!hadError) contextCache.set(cwd, combined);
  return combined;
}

async function runBashHooks(
  pluginRoot: string,
  command: unknown,
  cwd: string,
): Promise<{ block: true; reason: string } | undefined> {
  if (typeof command !== "string") {
    return { block: true, reason: "dev-team: unexpected non-string bash command." };
  }
  if (command === "") return undefined;
  if (!hasExecutableOnPath(process.env.PATH, "jq")) {
    return { block: true, reason: "dev-team: jq is required on PATH to run bash security hooks." };
  }

  const payload = JSON.stringify({ tool_input: { command }, cwd });
  const hookEnv: NodeJS.ProcessEnv = { ...process.env, CLAUDE_PLUGIN_ROOT: pluginRoot };
  const spawnCwd = cwd && fs.existsSync(cwd) ? cwd : undefined;
  const hooks: ReadonlyArray<readonly [string, number]> = [
    ["merge-gate.sh", MERGE_GATE_TIMEOUT_MS],
    ["attribution-guard.sh", HOOK_TIMEOUT_MS],
  ];

  for (const [hookFile, timeoutMs] of hooks) {
    const scriptPath = path.join(pluginRoot, "hooks", hookFile);
    if (!isExecutableFile(scriptPath)) {
      return { block: true, reason: `dev-team: hook script not executable: ${scriptPath}` };
    }
    const res = await runCommand(scriptPath, [], { cwd: spawnCwd, env: hookEnv, stdin: payload, timeoutMs });
    if (res.timedOut) return { block: true, reason: `dev-team: ${hookFile} timed out after ${timeoutMs / 1000}s.` };
    if (res.errorCode) {
      return { block: true, reason: `dev-team: failed to execute ${hookFile}: ${res.errorMessage ?? res.errorCode}` };
    }
    if (res.exitCode !== 0) return { block: true, reason: extractHookReason(hookFile, res) };
  }
  return undefined;
}

function formatCommandError(params: ValidatedRunAgentParams, binary: string, res: CommandResult): string | undefined {
  if (res.errorCode === "ENOENT") {
    const remediation: Record<Backend, string> = {
      claude: 'Install Claude Code ("claude") on PATH, or run with backend="agy" or backend="codex".',
      agy: 'Install Antigravity CLI ("agy") on PATH, or run with backend="claude" or backend="codex".',
      codex: 'Install Codex CLI ("codex") on PATH, set CODEX_BIN, or run with backend="claude" or backend="agy".',
      pi: 'Install Pi ("pi") and ensure it is on PATH.',
    };
    return `run_agent: "${binary}" binary not found (ENOENT). ${remediation[params.backend]}`;
  }
  if (res.errorCode) return `run_agent: failed to spawn "${binary}": ${res.errorMessage ?? res.errorCode}`;
  if (res.aborted) return `run_agent: aborted "${params.agent}" on backend "${params.backend}".`;
  if (res.timedOut) {
    return `run_agent: "${params.agent}" on backend "${params.backend}" timed out after ${params.timeoutSeconds}s.`;
  }
  return undefined;
}

function summarizeJob(job: JobRecord): JobSummary {
  return {
    jobId: job.id,
    agent: job.agent,
    backend: job.backend,
    status: job.status,
    startedAt: job.startedAt,
    ...(job.finishedAt ? { finishedAt: job.finishedAt } : {}),
    authoritative: job.details?.authoritative ?? false,
    ...(job.details ? { exitCode: job.details.exitCode } : {}),
    ...(job.details?.verdictValid !== undefined ? { verdictValid: job.details.verdictValid } : {}),
  };
}

function formatSingleJobResult(job: JobRecord): ToolTextResult<JobTerminalDetails | Record<string, unknown>> {
  if (job.details) {
    return {
      content: [{ type: "text", text: job.output ?? job.error ?? `Job ${job.id} (${job.agent}/${job.backend}) ${job.status}.` }],
      details: job.details,
    };
  }
  return {
    content: [{ type: "text", text: `Job ${job.id} (${job.agent}/${job.backend}) is running (started ${job.startedAt}).` }],
    details: {
      jobId: job.id,
      status: job.status,
      agent: job.agent,
      backend: job.backend,
      authoritative: false,
      startedAt: job.startedAt,
    },
  };
}

async function awaitCompletion(
  completions: readonly Promise<void>[],
  timeoutSeconds: number | undefined,
  signal: AbortSignal | undefined,
): Promise<"done" | "timed_out" | "aborted"> {
  if (signal?.aborted) return "aborted";
  let timer: ReturnType<typeof setTimeout> | undefined;
  let onAbort: (() => void) | undefined;
  try {
    return await new Promise<"done" | "timed_out" | "aborted">((resolve) => {
      let settled = false;
      const done = (outcome: "done" | "timed_out" | "aborted"): void => {
        if (settled) return;
        settled = true;
        resolve(outcome);
      };
      Promise.all(completions).then(
        () => done("done"),
        () => done("done"),
      );
      if (timeoutSeconds !== undefined) {
        timer = setTimeout(() => done("timed_out"), Math.round(timeoutSeconds * 1000));
        timer.unref?.();
      }
      if (signal) {
        onAbort = () => done("aborted");
        signal.addEventListener("abort", onAbort, { once: true });
      }
    });
  } finally {
    if (timer !== undefined) clearTimeout(timer);
    if (signal && onAbort) signal.removeEventListener("abort", onAbort);
  }
}

interface PiMessageSender {
  sendMessage?: (
    message: { customType: string; content: string; display?: boolean; details?: unknown },
    options?: { triggerTurn?: boolean; deliverAs?: "steer" | "followUp" },
  ) => unknown;
}

function createJobManager(pi: PiMessageSender, pluginRoot: string) {
  const jobs = new Map<string, JobRecord>();
  let nextJobId = 1;
  let shuttingDown = false;

  const assertCapacity = (): void => {
    if (shuttingDown) throw new Error("run_agent: session is shutting down.");
    let running = 0;
    for (const job of jobs.values()) {
      if (job.status === "running") running += 1;
    }
    if (running >= MAX_CONCURRENT_JOBS) {
      throw new Error(
        `run_agent: maximum concurrent background jobs (${MAX_CONCURRENT_JOBS}) reached. Use manage_agents to wait for or cancel running jobs.`,
      );
    }
  };

  const launch = (
    params: ValidatedRunAgentParams,
    binary: string,
    args: string[],
    stdin: string | undefined,
    childEnv: NodeJS.ProcessEnv,
    authoritative: boolean,
  ): ToolTextResult<RunAgentAsyncLaunchDetails> => {
    assertCapacity();
    for (const [id, existing] of jobs) {
      if (jobs.size < MAX_STORED_JOBS) break;
      if (existing.status !== "running") jobs.delete(id);
    }

    const jobId = `job-${nextJobId++}`;
    const abortController = new AbortController();
    const cmdPromise = runCommand(binary, args, {
      cwd: params.workDir,
      env: childEnv,
      stdin,
      timeoutMs: Math.round(params.timeoutSeconds * 1000),
      signal: abortController.signal,
    });

    const record: JobRecord = {
      id: jobId,
      agent: params.agent,
      backend: params.backend,
      status: "running",
      startedAt: new Date().toISOString(),
      abortController,
      suppressedWakeup: false,
      completion: Promise.resolve(),
    };

    record.completion = cmdPromise
      .then(async (res) => {
        let status: Exclude<JobStatus, "running">;
        let text: string;
        let details: JobTerminalDetails;

        const errMsg = formatCommandError(params, binary, res);
        if (errMsg) {
          status = res.aborted ? "aborted" : res.timedOut ? "timed_out" : "failed";
          text = errMsg;
          details = {
            jobId,
            status,
            agent: params.agent,
            backend: params.backend,
            authoritative: false,
            exitCode: res.exitCode ?? null,
            error: errMsg,
          };
          record.error = errMsg;
        } else {
          const verdict =
            REVIEW_GATES.has(params.agent) && (res.exitCode ?? 1) === 0
              ? await validateGateVerdict(params.agent, res.stdout, pluginRoot, params.workDir, childEnv)
              : undefined;
          const formatted = formatRunAgentResult(params, binary, res, authoritative, verdict);
          status = formatted.details.exitCode === 0 ? "completed" : "failed";
          text = formatted.content[0].text;
          details = { jobId, status, ...formatted.details };
          record.output = text;
          if (status === "failed") record.error = text;
        }

        record.status = status;
        record.finishedAt = new Date().toISOString();
        record.details = details;

        if (!record.suppressedWakeup && !shuttingDown) {
          try {
            await Promise.resolve(
              pi.sendMessage?.(
                {
                  customType: "dev-team-agent-result",
                  content: `[job ${jobId} (${params.agent}/${params.backend}) ${status}]\n\n${text}`,
                  display: true,
                  details,
                },
                { triggerTurn: true, deliverAs: "followUp" },
              ),
            );
          } catch {}
        }
      })
      .catch(() => {});

    jobs.set(jobId, record);
    return {
      content: [
        {
          type: "text",
          text: `Started background job ${jobId} (${params.agent}/${params.backend}). Use manage_agents to list, wait, or cancel.`,
        },
      ],
      details: {
        jobId,
        status: "running",
        agent: params.agent,
        backend: params.backend,
        authoritative: false,
      },
    };
  };

  const handleList = (target: JobRecord | undefined): ToolTextResult => {
    if (target) return formatSingleJobResult(target);
    const summaries = [...jobs.values()].map(summarizeJob);
    if (summaries.length === 0) {
      return { content: [{ type: "text", text: "No tracked jobs." }], details: { jobs: [] } };
    }
    const lines = summaries.map(
      (j) =>
        `${j.jobId}: ${j.agent}/${j.backend} [${j.status}]${j.exitCode !== undefined && j.exitCode !== null ? ` (exit ${j.exitCode})` : ""}`,
    );
    return { content: [{ type: "text", text: lines.join("\n") }], details: { jobs: summaries } };
  };

  const handleWait = async (
    target: JobRecord | undefined,
    timeoutSeconds: number | undefined,
    signal: AbortSignal | undefined,
  ): Promise<ToolTextResult> => {
    if (target) {
      if (target.status === "running") {
        const outcome = await awaitCompletion([target.completion], timeoutSeconds, signal);
        if (outcome === "aborted") {
          throw new Error(`manage_agents: wait aborted; background job ${target.id} continues running.`);
        }
        if (outcome === "timed_out") {
          return {
            content: [
              {
                type: "text",
                text: `Wait timed out after ${timeoutSeconds}s; job ${target.id} (${target.agent}/${target.backend}) is still running.`,
              },
            ],
            details: {
              jobId: target.id,
              status: target.status,
              agent: target.agent,
              backend: target.backend,
              authoritative: false,
              timedOut: true,
            },
          };
        }
      }
      return formatSingleJobResult(target);
    }

    const running = [...jobs.values()].filter((j) => j.status === "running");
    if (running.length === 0) {
      return { content: [{ type: "text", text: "No running jobs." }], details: { jobs: [], timedOut: false } };
    }
    const outcome = await awaitCompletion(
      running.map((j) => j.completion),
      timeoutSeconds,
      signal,
    );
    if (outcome === "aborted") {
      throw new Error("manage_agents: wait aborted; background job(s) continue running.");
    }
    if (outcome === "timed_out") {
      const stillRunning = running.filter((j) => j.status === "running").map((j) => j.id);
      return {
        content: [
          {
            type: "text",
            text: `Wait timed out after ${timeoutSeconds}s; still running: ${stillRunning.join(", ")}.`,
          },
        ],
        details: { jobs: running.map(summarizeJob), timedOut: true },
      };
    }
    const text = running
      .map((j) => `[job ${j.id} (${j.agent}/${j.backend}) ${j.status}]\n\n${j.output ?? j.error ?? ""}`.trimEnd())
      .join("\n\n---\n\n");
    return { content: [{ type: "text", text }], details: { jobs: running.map(summarizeJob), timedOut: false } };
  };

  const handleCancel = async (
    target: JobRecord | undefined,
    signal: AbortSignal | undefined,
  ): Promise<ToolTextResult> => {
    if (target) {
      const prefix = target.status === "running" ? "Cancelled" : "Job";
      if (target.status === "running") {
        target.suppressedWakeup = true;
        target.abortController.abort();
        await awaitCompletion([target.completion], CANCEL_SETTLE_TIMEOUT_SECONDS, signal);
      }
      const suffix = prefix === "Cancelled" ? `: ${target.status}.` : ` already ${target.status}.`;
      return {
        content: [{ type: "text", text: `${prefix} ${prefix === "Cancelled" ? "job " : ""}${target.id} (${target.agent}/${target.backend})${suffix}` }],
        details: target.details ?? {
          jobId: target.id,
          status: target.status,
          agent: target.agent,
          backend: target.backend,
          authoritative: false,
        },
      };
    }

    const running = [...jobs.values()].filter((j) => j.status === "running");
    if (running.length === 0) {
      return { content: [{ type: "text", text: "No running jobs to cancel." }], details: { cancelled: [], jobs: [] } };
    }
    for (const job of running) {
      job.suppressedWakeup = true;
      job.abortController.abort();
    }
    await awaitCompletion(
      running.map((j) => j.completion),
      CANCEL_SETTLE_TIMEOUT_SECONDS,
      signal,
    );
    return {
      content: [
        {
          type: "text",
          text: `Cancelled ${running.length} job(s): ${running.map((j) => `${j.id} (${j.status})`).join(", ")}.`,
        },
      ],
      details: { cancelled: running.map((j) => j.id), jobs: running.map(summarizeJob) },
    };
  };

  const manage = async (rawParams: unknown, signal: AbortSignal | undefined): Promise<ToolTextResult> => {
    const { action, jobId, timeoutSeconds } = validateManageAgentsParams(rawParams);
    let target: JobRecord | undefined;
    if (jobId !== undefined) {
      target = jobs.get(jobId);
      if (!target) {
        throw new Error(
          `manage_agents: unknown jobId "${jobId}". Call manage_agents with action "list" to inspect tracked jobs.`,
        );
      }
    }
    if (action === "list") return handleList(target);
    if (action === "wait") return handleWait(target, timeoutSeconds, signal);
    return handleCancel(target, signal);
  };

  const shutdown = async (): Promise<void> => {
    shuttingDown = true;
    const running = [...jobs.values()].filter((j) => j.status === "running");
    for (const job of running) {
      job.suppressedWakeup = true;
      job.abortController.abort();
    }
    if (running.length > 0) {
      await awaitCompletion(
        running.map((j) => j.completion),
        CANCEL_SETTLE_TIMEOUT_SECONDS,
        undefined,
      );
    }
  };

  return { assertCapacity, launch, manage, shutdown };
}

type JobManager = ReturnType<typeof createJobManager>;

async function executeRunAgent(
  pluginRoot: string,
  jobManager: JobManager,
  rawParams: unknown,
  signal: AbortSignal | undefined,
  defaultCwd: string,
): Promise<ToolTextResult<RunAgentDetails | RunAgentAsyncLaunchDetails>> {
  const params = validateRunAgentParams(rawParams, defaultCwd);
  const agentPath = path.join(pluginRoot, "agents", `${params.agent}.md`);
  if (!fs.existsSync(agentPath)) {
    throw new Error(`run_agent: agent definition not found: ${agentPath}`);
  }
  const agentDef = parseAgentFile(fs.readFileSync(agentPath, "utf8"), pluginRoot);
  const assembledPrompt = assembleAgentPrompt(pluginRoot, agentDef, params.prompt);
  const childEnv: NodeJS.ProcessEnv = { ...process.env, CLAUDE_PLUGIN_ROOT: pluginRoot };
  const { binary, args, stdin } = buildBackendInvocation(params, agentDef, assembledPrompt, childEnv);

  if (params.async) {
    jobManager.assertCapacity();
    if (signal?.aborted) {
      throw new Error(`run_agent: aborted "${params.agent}" on backend "${params.backend}".`);
    }
    const authoritative = await resolveGateAuthoritative(pluginRoot, defaultCwd, params, signal);
    if (signal?.aborted) {
      throw new Error(`run_agent: aborted "${params.agent}" on backend "${params.backend}".`);
    }
    return jobManager.launch(params, binary, args, stdin, childEnv, authoritative);
  }

  const authoritative = await resolveGateAuthoritative(pluginRoot, defaultCwd, params, signal);
  const res = await runCommand(binary, args, {
    cwd: params.workDir,
    env: childEnv,
    stdin,
    timeoutMs: Math.round(params.timeoutSeconds * 1000),
    signal,
  });

  const errMsg = formatCommandError(params, binary, res);
  if (errMsg) throw new Error(errMsg);

  const verdict =
    REVIEW_GATES.has(params.agent) && (res.exitCode ?? 1) === 0
      ? await validateGateVerdict(params.agent, res.stdout, pluginRoot, params.workDir, childEnv)
      : undefined;
  return formatRunAgentResult(params, binary, res, authoritative, verdict);
}

export default function devTeamExtension(pi: ExtensionAPI, options?: ExtensionOptions): void {
  const pluginRoot = options?.pluginRoot ?? DEFAULT_PLUGIN_ROOT;
  const contextCache = new Map<string, string>();
  const jobManager = createJobManager(pi as unknown as PiMessageSender, pluginRoot);

  pi.on("before_agent_start", async (event, ctx) => {
    const notifyWarn = (message: string): void => {
      if (ctx.hasUI && ctx.ui?.notify) ctx.ui.notify(message, "warning");
      else process.stderr.write(`${message}\n`);
    };
    const combined = await loadSessionContext(pluginRoot, ctx.cwd || process.cwd(), contextCache, notifyWarn);
    if (!combined) return;
    const target = event as { systemPromptOptions?: { sections?: Record<string, string> } };
    target.systemPromptOptions ??= {};
    target.systemPromptOptions.sections ??= {};
    target.systemPromptOptions.sections["dev-team"] = combined;
  });

  pi.on("tool_call", async (event, ctx) => {
    if (event.toolName !== "bash") return;
    const input = event.input as Record<string, unknown> | undefined;
    return runBashHooks(pluginRoot, input?.command, ctx.cwd);
  });

  pi.on("session_shutdown", async () => {
    await jobManager.shutdown();
  });

  pi.registerTool({
    name: "run_agent",
    label: "Run dev-team agent",
    description:
      "Run a canonical dev-team subagent (implementer, five review gates, cold-reader, or researcher) on pi, claude, agy, or codex backends, synchronously or in the background (async: true).",
    parameters: RUN_AGENT_SCHEMA as unknown as TSchema,
    execute: (_toolCallId, rawParams, signal, _onUpdate, ctx) =>
      executeRunAgent(pluginRoot, jobManager, rawParams, signal, ctx.cwd),
  });

  pi.registerTool({
    name: "manage_agents",
    label: "Manage background dev-team agents",
    description: "List, wait for, or cancel background run_agent jobs started with async: true.",
    parameters: MANAGE_AGENTS_SCHEMA as unknown as TSchema,
    execute: (_toolCallId, rawParams, signal) => jobManager.manage(rawParams, signal),
  });
}
