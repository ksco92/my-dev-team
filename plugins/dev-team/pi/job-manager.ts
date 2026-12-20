/** Background job lifecycle manager and manage_agents tool handlers for the Pi adapter. */
export const MAX_AGENT_TIMEOUT_SECONDS = 3_600;
export const MAX_CONCURRENT_JOBS = 16;
export const MAX_STORED_JOBS = 64;
const CANCEL_SETTLE_TIMEOUT_SECONDS = 3;

export const MANAGE_ACTIONS = ["list", "wait", "cancel"] as const;
export type ManageAction = (typeof MANAGE_ACTIONS)[number];

export const MANAGE_AGENTS_SCHEMA = {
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

export type JobStatus = "running" | "completed" | "failed" | "timed_out" | "aborted";

export interface RunAgentAsyncLaunchDetails {
  jobId: string;
  status: "running";
  agent: string;
  backend: string;
  authoritative: false;
}

export interface JobTerminalDetails {
  jobId: string;
  status: Exclude<JobStatus, "running">;
  agent: string;
  backend: string;
  authoritative: boolean;
  exitCode: number | null;
  verdictValid?: boolean;
  verdictError?: string;
  error?: string;
}

export interface JobSummary {
  jobId: string;
  agent: string;
  backend: string;
  status: JobStatus;
  startedAt: string;
  finishedAt?: string;
  authoritative: boolean;
  exitCode?: number | null;
  verdictValid?: boolean;
}

export interface ToolTextResult<TDetails = Record<string, unknown>> {
  content: [{ type: "text"; text: string }];
  details: TDetails;
}

export interface PiMessageSender {
  sendMessage?: (
    message: { customType: string; content: string; display?: boolean; details?: unknown },
    options?: { triggerTurn?: boolean; deliverAs?: "steer" | "followUp" },
  ) => unknown;
}

export interface SettledJobResult {
  status: Exclude<JobStatus, "running">;
  text: string;
  details: Omit<JobTerminalDetails, "jobId">;
}

export interface JobLaunchSpec<TResult> {
  agent: string;
  backend: string;
  start: (signal: AbortSignal) => Promise<TResult>;
  finalize: (res: TResult) => Promise<SettledJobResult>;
}

export interface JobManager {
  assertCapacity: () => void;
  launch: <TResult>(spec: JobLaunchSpec<TResult>) => ToolTextResult<RunAgentAsyncLaunchDetails>;
  manage: (rawParams: unknown, signal: AbortSignal | undefined) => Promise<ToolTextResult>;
  shutdown: () => Promise<void>;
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

interface JobRecord {
  id: string;
  agent: string;
  backend: string;
  status: JobStatus;
  startedAt: string;
  finishedAt?: string;
  abortController: AbortController;
  suppressedWakeup: boolean;
  output?: string;
  details?: JobTerminalDetails;
  completion: Promise<void>;
}

interface JobManagerState {
  pi: PiMessageSender;
  jobs: Map<string, JobRecord>;
  nextJobId: number;
  shuttingDown: boolean;
}

export function parseTimeoutSeconds(tool: string, value: unknown): number {
  if (typeof value !== "number" || !Number.isFinite(value) || value <= 0 || value > MAX_AGENT_TIMEOUT_SECONDS) {
    throw new Error(`${tool}: timeoutSeconds must be a finite number > 0 and <= ${MAX_AGENT_TIMEOUT_SECONDS}.`);
  }
  return value;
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

  const timeoutSeconds =
    params.timeoutSeconds !== undefined ? parseTimeoutSeconds("manage_agents", params.timeoutSeconds) : undefined;
  return { action, jobId, timeoutSeconds };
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
      content: [{ type: "text", text: job.output ?? `Job ${job.id} (${job.agent}/${job.backend}) ${job.status}.` }],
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

function formatJobMessage(
  job: Pick<JobRecord, "id" | "agent" | "backend" | "status" | "output">,
  text?: string,
): string {
  return `[job ${job.id} (${job.agent}/${job.backend}) ${job.status}]\n\n${text ?? job.output ?? ""}`;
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
      Promise.allSettled(completions).then(() => resolve("done"));
      if (timeoutSeconds !== undefined) {
        timer = setTimeout(() => resolve("timed_out"), Math.round(timeoutSeconds * 1000));
        timer.unref?.();
      }
      if (signal) {
        onAbort = () => resolve("aborted");
        signal.addEventListener("abort", onAbort, { once: true });
      }
    });
  } finally {
    if (timer !== undefined) clearTimeout(timer);
    if (signal && onAbort) signal.removeEventListener("abort", onAbort);
  }
}

async function deliverWakeup(pi: PiMessageSender, record: JobRecord, details: JobTerminalDetails): Promise<void> {
  try {
    await Promise.resolve(
      pi.sendMessage?.(
        {
          customType: "dev-team-agent-result",
          content: formatJobMessage(record),
          display: true,
          details,
        },
        { triggerTurn: true, deliverAs: "followUp" },
      ),
    );
  } catch {}
}

function runningJobs(state: JobManagerState): JobRecord[] {
  return [...state.jobs.values()].filter((j) => j.status === "running");
}

function assertCapacity(state: JobManagerState): void {
  if (state.shuttingDown) throw new Error("run_agent: session is shutting down.");
  if (runningJobs(state).length >= MAX_CONCURRENT_JOBS) {
    throw new Error(
      `run_agent: maximum concurrent background jobs (${MAX_CONCURRENT_JOBS}) reached. Use manage_agents to wait for or cancel running jobs.`,
    );
  }
}

async function cancelJobs(targets: readonly JobRecord[], signal?: AbortSignal): Promise<void> {
  for (const job of targets) {
    job.suppressedWakeup = true;
    job.abortController.abort();
  }
  if (targets.length > 0) {
    await awaitCompletion(
      targets.map((j) => j.completion),
      CANCEL_SETTLE_TIMEOUT_SECONDS,
      signal,
    );
  }
}

async function settleJob<TResult>(
  state: JobManagerState,
  record: JobRecord,
  spec: JobLaunchSpec<TResult>,
): Promise<void> {
  try {
    const res = await spec.start(record.abortController.signal);
    const settled = await spec.finalize(res);
    const details: JobTerminalDetails = { jobId: record.id, ...settled.details };
    record.output = settled.text;
    record.status = settled.status;
    record.finishedAt = new Date().toISOString();
    record.details = details;
    if (!record.suppressedWakeup && !state.shuttingDown) await deliverWakeup(state.pi, record, details);
  } catch (err) {
    const error = err instanceof Error ? err.message : String(err);
    const details: JobTerminalDetails = {
      jobId: record.id,
      status: "failed",
      agent: record.agent,
      backend: record.backend,
      authoritative: false,
      exitCode: 1,
      error,
    };
    record.output = error;
    record.status = "failed";
    record.finishedAt = new Date().toISOString();
    record.details = details;
    if (!record.suppressedWakeup && !state.shuttingDown) await deliverWakeup(state.pi, record, details);
  }
}

function launchJob<TResult>(
  state: JobManagerState,
  spec: JobLaunchSpec<TResult>,
): ToolTextResult<RunAgentAsyncLaunchDetails> {
  assertCapacity(state);
  for (const [id, existing] of state.jobs) {
    if (state.jobs.size < MAX_STORED_JOBS) break;
    if (existing.status !== "running") state.jobs.delete(id);
  }

  const jobId = `job-${state.nextJobId++}`;
  const record: JobRecord = {
    id: jobId,
    agent: spec.agent,
    backend: spec.backend,
    status: "running",
    startedAt: new Date().toISOString(),
    abortController: new AbortController(),
    suppressedWakeup: false,
    completion: Promise.resolve(),
  };
  state.jobs.set(jobId, record);
  record.completion = settleJob(state, record, spec);

  return {
    content: [
      {
        type: "text",
        text: `Started background job ${jobId} (${spec.agent}/${spec.backend}). Use manage_agents to list, wait, or cancel.`,
      },
    ],
    details: {
      jobId,
      status: "running",
      agent: spec.agent,
      backend: spec.backend,
      authoritative: false,
    },
  };
}

function handleList(state: JobManagerState, target: JobRecord | undefined): ToolTextResult {
  if (target) return formatSingleJobResult(target);
  const summaries = [...state.jobs.values()].map(summarizeJob);
  if (summaries.length === 0) {
    return { content: [{ type: "text", text: "No tracked jobs." }], details: { jobs: [] } };
  }
  const lines = summaries.map(
    (j) =>
      `${j.jobId}: ${j.agent}/${j.backend} [${j.status}]${j.exitCode !== undefined && j.exitCode !== null ? ` (exit ${j.exitCode})` : ""}`,
  );
  return { content: [{ type: "text", text: lines.join("\n") }], details: { jobs: summaries } };
}

async function waitSingleJob(
  target: JobRecord,
  timeoutSeconds: number | undefined,
  signal: AbortSignal | undefined,
): Promise<ToolTextResult> {
  if (target.status === "running") {
    const outcome = await awaitCompletion([target.completion], timeoutSeconds, signal);
    if (outcome === "aborted") {
      throw new Error(`manage_agents: wait aborted; background job ${target.id} continues running.`);
    }
    if (outcome === "timed_out" && target.status === "running") {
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

async function waitAllJobs(
  running: JobRecord[],
  timeoutSeconds: number | undefined,
  signal: AbortSignal | undefined,
): Promise<ToolTextResult> {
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
  const stillRunning = running.filter((j) => j.status === "running").map((j) => j.id);
  if (outcome === "timed_out" && stillRunning.length > 0) {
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
  const text = running.map((j) => formatJobMessage(j).trimEnd()).join("\n\n---\n\n");
  return { content: [{ type: "text", text }], details: { jobs: running.map(summarizeJob), timedOut: false } };
}

async function handleCancel(
  state: JobManagerState,
  target: JobRecord | undefined,
  signal: AbortSignal | undefined,
): Promise<ToolTextResult> {
  if (target) {
    const wasRunning = target.status === "running";
    if (wasRunning) await cancelJobs([target], signal);
    const text = wasRunning
      ? `Cancelled job ${target.id} (${target.agent}/${target.backend}): ${target.status}.`
      : `Job ${target.id} (${target.agent}/${target.backend}) already ${target.status}.`;
    return {
      content: [{ type: "text", text }],
      details: target.details ?? {
        jobId: target.id,
        status: target.status,
        agent: target.agent,
        backend: target.backend,
        authoritative: false,
      },
    };
  }

  const running = runningJobs(state);
  if (running.length === 0) {
    return { content: [{ type: "text", text: "No running jobs to cancel." }], details: { cancelled: [], jobs: [] } };
  }
  await cancelJobs(running, signal);
  return {
    content: [
      {
        type: "text",
        text: `Cancelled ${running.length} job(s): ${running.map((j) => `${j.id} (${j.status})`).join(", ")}.`,
      },
    ],
    details: { cancelled: running.map((j) => j.id), jobs: running.map(summarizeJob) },
  };
}

export function createJobManager(pi: PiMessageSender): JobManager {
  const state: JobManagerState = { pi, jobs: new Map(), nextJobId: 1, shuttingDown: false };
  return {
    assertCapacity: () => assertCapacity(state),
    launch: (spec) => launchJob(state, spec),
    manage: async (rawParams, signal) => {
      const { action, jobId, timeoutSeconds } = validateManageAgentsParams(rawParams);
      let target: JobRecord | undefined;
      if (jobId !== undefined) {
        target = state.jobs.get(jobId);
        if (!target) {
          throw new Error(
            `manage_agents: unknown jobId "${jobId}". Call manage_agents with action "list" to inspect tracked jobs.`,
          );
        }
      }
      if (action === "list") return handleList(state, target);
      if (action === "wait") {
        return target
          ? waitSingleJob(target, timeoutSeconds, signal)
          : waitAllJobs(runningJobs(state), timeoutSeconds, signal);
      }
      return handleCancel(state, target, signal);
    },
    shutdown: async () => {
      state.shuttingDown = true;
      await cancelJobs(runningJobs(state));
    },
  };
}
