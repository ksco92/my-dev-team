/**
 * Static shell command and wrapper detector for paid cloud CLIs (claude, agy).
 */

import { posix } from "node:path";
import {
  ENV_DECL_BUILTINS,
  MAX_SHELL_PARSE_DEPTH,
  SHELL_PREFIX_KEYWORDS,
  extractSubstitutions,
  hasUnquotedBraceExpansion,
  matchAssignPrefix,
  parseArrayLiteralElements,
  stripLineContinuations,
  tokenizeShell,
  unquoteWord,
} from "./shell-tokenizer.ts";
import type { ArithMode, CommandSegment } from "./shell-tokenizer.ts";

type CloudCli = "claude" | "agy";
type CloudDetection = { kind: "cli"; cli: CloudCli } | { kind: "depth-exceeded" } | { kind: "ambiguous" } | null;

const COPROC_COMPOUND_OPENERS: ReadonlySet<string> = new Set([
  "{",
  "if",
  "while",
  "until",
  "for",
  "select",
  "case",
]);
const SHELL_BINARIES: ReadonlySet<string> = new Set(["sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh"]);
const SHELL_LONG_ARG_FLAGS: ReadonlySet<string> = new Set(["--rcfile", "--init-file"]);

interface WrapperSpec {
  shortArgFlags: ReadonlySet<string>;
  longArgFlags: ReadonlySet<string>;
  shortScriptFlags?: ReadonlySet<string>;
  longScriptFlags?: ReadonlySet<string>;
  envSplitMode?: boolean;
  allowEnvAssign?: boolean;
  allowBareDash?: boolean;
  skipPositional?: number;
  checkClaudePkg?: boolean;
}

interface InspectContext {
  depth: number;
  arithMode?: ArithMode;
  inheritedStdin?: string[];
  hasFdStartupEnv: boolean;
}

interface WrapperContext {
  segment: CommandSegment;
  spec: WrapperSpec;
  state: InspectContext;
  deferredScripts?: string[];
}

const NPM_LONG_FLAGS = [
  "--cache",
  "--prefix",
  "--userconfig",
  "--registry",
  "--shell",
  "--workspace",
  "--loglevel",
  "--globalconfig",
  "--location",
];

const NPX_SPEC: WrapperSpec = {
  shortArgFlags: new Set(["p", "w", "C"]),
  longArgFlags: new Set(["--package", ...NPM_LONG_FLAGS]),
  shortScriptFlags: new Set(["c"]),
  longScriptFlags: new Set(["--call"]),
  checkClaudePkg: true,
};

const PKG_MANAGER_PRE_SPEC: WrapperSpec = {
  shortArgFlags: new Set(["C", "w", "p"]),
  longArgFlags: new Set([
    "--dir",
    "--cwd",
    "--filter",
    "--workspace-root",
    "--config",
    "--package",
    ...NPM_LONG_FLAGS,
  ]),
};

const NPM_PRE_SPEC: WrapperSpec = {
  ...PKG_MANAGER_PRE_SPEC,
  shortScriptFlags: new Set(["c"]),
  longScriptFlags: new Set(["--call"]),
};

const WRAPPERS: Readonly<Record<string, WrapperSpec>> = {
  env: {
    shortArgFlags: new Set(["u", "C", "P"]),
    longArgFlags: new Set(["--unset", "--chdir"]),
    shortScriptFlags: new Set(["S"]),
    longScriptFlags: new Set(["--split-string"]),
    envSplitMode: true,
    allowEnvAssign: true,
    allowBareDash: true,
  },
  builtin: { shortArgFlags: new Set(), longArgFlags: new Set() },
  exec: { shortArgFlags: new Set(["a"]), longArgFlags: new Set() },
  nohup: { shortArgFlags: new Set(), longArgFlags: new Set() },
  time: { shortArgFlags: new Set(["o", "f"]), longArgFlags: new Set(["--output", "--format"]) },
  nice: { shortArgFlags: new Set(["n"]), longArgFlags: new Set(["--adjustment"]) },
  sudo: {
    shortArgFlags: new Set(["u", "g", "C", "h", "p", "r", "t", "U", "D", "R", "T"]),
    longArgFlags: new Set([
      "--user",
      "--group",
      "--chdir",
      "--host",
      "--prompt",
      "--role",
      "--type",
      "--other-user",
    ]),
    allowEnvAssign: true,
  },
  timeout: {
    shortArgFlags: new Set(["k", "s"]),
    longArgFlags: new Set(["--kill-after", "--signal"]),
    skipPositional: 1,
  },
  xargs: {
    shortArgFlags: new Set(["I", "L", "n", "P", "s", "S", "E", "d", "a", "J", "R"]),
    longArgFlags: new Set(["--max-args", "--max-procs", "--delimiter", "--arg-file"]),
  },
  npx: NPX_SPEC,
  pnpx: NPX_SPEC,
  bunx: NPX_SPEC,
};

const ENV_S_ESCAPES: Readonly<Record<string, string>> = {
  _: " ",
  t: "\t",
  n: "\n",
  r: "\r",
  f: "\f",
  v: "\v",
  "#": "#",
  "\\": "\\",
};

function decodeWord(raw: string, preUnquoted?: boolean): string {
  return preUnquoted ? raw : unquoteWord(raw);
}

function hasBraceWord(segment: CommandSegment, idx: number): boolean {
  return !segment.preUnquoted && idx < segment.words.length && hasUnquotedBraceExpansion(segment.words[idx]);
}

const INSPECTED_ENV_VARS: ReadonlySet<string> = new Set([
  "BASH_ENV",
  "ENV",
  "PROMPT_COMMAND",
  "PS0",
  "PS1",
  "PS2",
  "PS4",
]);

function isStdinOrFdPath(rawPath: string): boolean {
  if (!rawPath) return false;
  if (rawPath === "-") return true;
  return /^(?:(?:\/|(?:\.\.\/)+)?(?:(?:dev\/|proc\/(?:self|thread-self|\d+)\/)?fd\/\d+|(?:dev\/)?stdin|\d+))$/.test(
    posix.normalize(rawPath),
  );
}

function inspectEnvValue(name: string, val: string, state: InspectContext): CloudDetection {
  if (name === "BASH_ENV" || name === "ENV") {
    if (isStdinOrFdPath(val)) state.hasFdStartupEnv = true;
    return null;
  }
  if (name === "PROMPT_COMMAND") {
    return val ? inspectShellScript(val, { depth: state.depth + 1, hasFdStartupEnv: state.hasFdStartupEnv }) : null;
  }
  const extracted = extractSubstitutions(val);
  if (extracted.depthExceeded) return { kind: "depth-exceeded" };
  const hit = inspectScripts(extracted.substitutions, {
    depth: state.depth + 1,
    hasFdStartupEnv: state.hasFdStartupEnv,
  });
  return hit ?? (extracted.ambiguous ? { kind: "ambiguous" } : null);
}

function inspectEnvAssign(raw: string, preUnquoted: boolean | undefined, state: InspectContext): CloudDetection {
  const clean = preUnquoted ? raw : stripLineContinuations(raw);
  const arrMatch = !preUnquoted ? /^(BASH_ENV|ENV|PROMPT_COMMAND|PS[0124])\+?=(\(.*\))$/s.exec(clean) : null;
  if (arrMatch) {
    for (const val of parseArrayLiteralElements(arrMatch[2])) {
      const hit = inspectEnvValue(arrMatch[1], val, state);
      if (hit) return hit;
    }
    return null;
  }
  const decoded = decodeWord(raw, preUnquoted);
  const assign = matchAssignPrefix(decoded);
  if (!assign || !INSPECTED_ENV_VARS.has(assign.name)) return null;
  return inspectEnvValue(assign.name, decoded.slice(assign.eqEnd), state);
}

function readEnvSQuoted(str: string, openIdx: number, quote: "'" | '"'): { text: string; end: number } {
  let text = "";
  let i = openIdx + 1;
  while (i < str.length) {
    const ch = str[i];
    if (ch === quote) return { text, end: i + 1 };
    if (ch === "\\" && i + 1 < str.length) {
      const next = str[i + 1];
      if (quote === "'") {
        text += next === "'" || next === "\\" ? next : `\\${next}`;
      } else {
        text += next in ENV_S_ESCAPES ? ENV_S_ESCAPES[next] : next === '"' || next === "'" ? next : `\\${next}`;
      }
      i += 2;
      continue;
    }
    text += ch;
    i += 1;
  }
  return { text, end: i };
}

function splitEnvSplitString(str: string): string[] {
  const words: string[] = [];
  let cur = "";
  let hasCur = false;
  const pushCur = (): void => {
    if (hasCur) words.push(cur);
    cur = "";
    hasCur = false;
  };
  let i = 0;
  while (i < str.length) {
    const ch = str[i];
    if (ch === "#" && !hasCur) break;
    if (/[ \t\n\r\f\v]/.test(ch)) {
      pushCur();
      i += 1;
    } else if (ch === "'" || ch === '"') {
      const seg = readEnvSQuoted(str, i, ch);
      cur += seg.text;
      hasCur = true;
      i = seg.end;
    } else if (ch === "\\" && i + 1 < str.length) {
      const next = str[i + 1];
      if (next === "c") break;
      if (next === "_") {
        pushCur();
      } else {
        cur += next in ENV_S_ESCAPES ? ENV_S_ESCAPES[next] : next === "'" || next === '"' ? next : `\\${next}`;
        hasCur = true;
      }
      i += 2;
    } else {
      cur += ch;
      hasCur = true;
      i += 1;
    }
  }
  pushCur();
  return words;
}

function runScriptFlag(
  script: string,
  wctx: WrapperContext,
  afterIdx: number,
): { detected: CloudDetection; done: boolean } {
  const { segment, spec, state, deferredScripts } = wctx;
  if (spec.envSplitMode) {
    if (state.depth + 1 > MAX_SHELL_PARSE_DEPTH) return { detected: { kind: "depth-exceeded" }, done: true };
    for (let j = afterIdx; j < segment.words.length; j += 1) {
      if (hasBraceWord(segment, j)) return { detected: { kind: "ambiguous" }, done: true };
    }
    const combined = [
      ...splitEnvSplitString(script),
      ...segment.words.slice(afterIdx).map((w) => decodeWord(w, segment.preUnquoted)),
    ];
    const spliced: CommandSegment = { words: combined, stdinScripts: segment.stdinScripts, preUnquoted: true };
    const envState: InspectContext = { depth: state.depth + 1, hasFdStartupEnv: state.hasFdStartupEnv };
    const envRes = unwrapWrapper({ segment: spliced, spec: WRAPPERS.env, state: envState }, 0);
    const tail: CommandSegment = {
      words: combined.slice(envRes.nextIdx),
      stdinScripts: segment.stdinScripts,
      preUnquoted: true,
    };
    const detected = envRes.detected ?? inspectCommandSegment(tail, envState);
    return { detected, done: true };
  }
  if (deferredScripts) {
    if (script) deferredScripts.push(script);
    return { detected: null, done: false };
  }
  const detected = script
    ? inspectShellScript(script, {
        depth: state.depth + 1,
        inheritedStdin: segment.stdinScripts,
        hasFdStartupEnv: state.hasFdStartupEnv,
      })
    : null;
  return { detected, done: Boolean(detected) };
}

function consumeWrapperFlagValue(
  wctx: WrapperContext,
  idx: number,
  inlineVal: string | undefined,
): { detected?: CloudDetection; advance: number; done?: boolean } {
  const { segment } = wctx;
  if (inlineVal === undefined && hasBraceWord(segment, idx + 1)) {
    return { detected: { kind: "ambiguous" }, advance: segment.words.length, done: true };
  }
  const script =
    inlineVal ?? (idx + 1 < segment.words.length ? decodeWord(segment.words[idx + 1], segment.preUnquoted) : "");
  const advance = inlineVal !== undefined ? 1 : 2;
  const run = runScriptFlag(script, wctx, idx + advance);
  return run.done ? { detected: run.detected, advance: segment.words.length, done: true } : { advance };
}

function scanShortCluster(
  wctx: WrapperContext,
  idx: number,
  w: string,
): { detected?: CloudDetection; advance: number; done?: boolean } {
  const { segment, spec } = wctx;
  for (let k = 1; k < w.length; k += 1) {
    const ch = w[k];
    if (spec.shortScriptFlags?.has(ch)) {
      const rest = w.slice(k + 1);
      return consumeWrapperFlagValue(wctx, idx, rest || undefined);
    }
    if (spec.shortArgFlags.has(ch)) {
      const advance = k + 1 < w.length ? 1 : 2;
      if (advance === 2 && hasBraceWord(segment, idx + 1)) {
        return { detected: { kind: "ambiguous" }, advance: segment.words.length, done: true };
      }
      return { advance };
    }
  }
  return { advance: 1 };
}

function stepLongWrapperFlag(
  wctx: WrapperContext,
  idx: number,
  w: string,
): { detected?: CloudDetection; advance: number; done?: boolean } {
  const { segment, spec } = wctx;
  const eq = w.indexOf("=");
  const flag = eq >= 0 ? w.slice(0, eq) : w;
  if (spec.longScriptFlags?.has(flag)) {
    return consumeWrapperFlagValue(wctx, idx, eq >= 0 ? w.slice(eq + 1) : undefined);
  }
  if (eq === -1 && spec.longArgFlags.has(flag)) {
    if (hasBraceWord(segment, idx + 1)) {
      return { detected: { kind: "ambiguous" }, advance: segment.words.length, done: true };
    }
    return { advance: 2 };
  }
  return { advance: 1 };
}

function unwrapWrapper(wctx: WrapperContext, start: number): { detected?: CloudDetection; nextIdx: number } {
  const { segment, spec, state } = wctx;
  const { words, preUnquoted } = segment;
  let i = start;
  let stopFlags = false;
  while (i < words.length) {
    if (hasBraceWord(segment, i)) return { detected: { kind: "ambiguous" }, nextIdx: words.length };
    const w = decodeWord(words[i], preUnquoted);
    if (!stopFlags && w === "--") {
      i += 1;
      stopFlags = true;
      continue;
    }
    if (!stopFlags && spec.allowBareDash && w === "-") {
      i += 1;
      continue;
    }
    if (!stopFlags && w.startsWith("--") && w.length > 2) {
      const res = stepLongWrapperFlag(wctx, i, w);
      if (res.detected || res.done) return { detected: res.detected, nextIdx: words.length };
      i += res.advance;
      continue;
    }
    if (!stopFlags && w.startsWith("-") && w.length > 1) {
      const res = scanShortCluster(wctx, i, w);
      if (res.detected || res.done) return { detected: res.detected, nextIdx: words.length };
      i += res.advance;
      continue;
    }
    if (spec.allowEnvAssign && w.includes("=")) {
      const hit = inspectEnvAssign(words[i], preUnquoted, state);
      if (hit) return { detected: hit, nextIdx: words.length };
      i += 1;
      continue;
    }
    break;
  }
  const skip = spec.skipPositional ?? 0;
  for (let p = 0; p < skip; p += 1) {
    if (hasBraceWord(segment, i + p)) return { detected: { kind: "ambiguous" }, nextIdx: words.length };
  }
  i += skip;
  if (spec.checkClaudePkg && i < words.length) {
    if (hasBraceWord(segment, i)) return { detected: { kind: "ambiguous" }, nextIdx: words.length };
    const pkg = decodeWord(words[i], preUnquoted);
    if (pkg === "@anthropic-ai/claude-code" || pkg.startsWith("@anthropic-ai/claude-code@")) {
      return { detected: { kind: "cli", cli: "claude" }, nextIdx: words.length };
    }
  }
  return { nextIdx: i };
}

function unwrapCommandBuiltin(segment: CommandSegment, start: number): { nextIdx: number | null; ambiguous?: boolean } {
  const { words, preUnquoted } = segment;
  let i = start;
  while (i < words.length) {
    if (hasBraceWord(segment, i)) return { nextIdx: null, ambiguous: true };
    const w = decodeWord(words[i], preUnquoted);
    if (w === "--") return { nextIdx: i + 1 };
    if (/^-[A-Za-z]*[vV][A-Za-z]*$/.test(w)) return { nextIdx: null };
    if (w.startsWith("-") && w.length > 1) {
      i += 1;
      continue;
    }
    break;
  }
  return { nextIdx: i };
}

function inspectScripts(scripts: string[], state: InspectContext): CloudDetection {
  for (const script of scripts) {
    const hit = inspectShellScript(script, state);
    if (hit) return hit;
  }
  return null;
}

function inspectTrapBuiltin(segment: CommandSegment, start: number, state: InspectContext): CloudDetection {
  const { words, preUnquoted } = segment;
  let j = start;
  while (j < words.length) {
    if (hasBraceWord(segment, j)) return { kind: "ambiguous" };
    const w = decodeWord(words[j], preUnquoted);
    if (w === "--") {
      j += 1;
      break;
    }
    if (!w.startsWith("-") || w.length <= 1) break;
    if (/[lp]/.test(w.slice(1))) return null;
    j += 1;
  }
  for (let k = j; k < words.length; k += 1) {
    if (hasBraceWord(segment, k)) return { kind: "ambiguous" };
  }
  if (j + 1 >= words.length) return null;
  const action = decodeWord(words[j], preUnquoted);
  if (!action || action === "-" || /^\d+$/.test(action)) return null;
  return inspectShellScript(action, {
    depth: state.depth + 1,
    inheritedStdin: segment.stdinScripts,
    hasFdStartupEnv: state.hasFdStartupEnv,
  });
}

interface ShellFlags {
  nextIdx: number;
  hasDashC: boolean;
  hasDashN: boolean;
  hasDashS: boolean;
  hasFdRcfile: boolean;
  ambiguous: boolean;
}

function parseShortShellFlags(
  shellName: string,
  segment: CommandSegment,
  idx: number,
  w: string,
  flags: ShellFlags,
): number {
  const { words, preUnquoted } = segment;
  const isMinus = w[0] === "-";
  let extraArgs = 0;
  for (let k = 1; k < w.length; k += 1) {
    const ch = w[k];
    if (isMinus && ch === "c") flags.hasDashC = true;
    else if (ch === "n") flags.hasDashN = isMinus;
    else if (isMinus && ch === "s") flags.hasDashS = true;
    else if (ch === "o" || ch === "O") {
      const inlineOpt = k + 1 < w.length && (shellName === "zsh" || shellName === "ksh");
      if (!inlineOpt) {
        extraArgs += 1;
        if (hasBraceWord(segment, idx + extraArgs)) {
          flags.ambiguous = true;
          return 1 + extraArgs;
        }
      }
      const rawOpt =
        ch !== "o"
          ? ""
          : inlineOpt
            ? w.slice(k + 1)
            : idx + extraArgs < words.length
              ? decodeWord(words[idx + extraArgs], preUnquoted)
              : "";
      const opt = rawOpt.toLowerCase().replaceAll("_", "");
      if (opt === "noexec") flags.hasDashN = isMinus;
      else if (opt === "exec") flags.hasDashN = !isMinus;
      if (inlineOpt) break;
    }
  }
  return 1 + extraArgs;
}

function parseShellFlags(shellName: string, segment: CommandSegment, start: number): ShellFlags {
  const { words, preUnquoted } = segment;
  const flags: ShellFlags = {
    nextIdx: start,
    hasDashC: false,
    hasDashN: false,
    hasDashS: false,
    hasFdRcfile: false,
    ambiguous: false,
  };
  let i = start;
  while (i < words.length) {
    if (hasBraceWord(segment, i)) {
      flags.ambiguous = true;
      return flags;
    }
    const w = decodeWord(words[i], preUnquoted);
    if (w === "--" || w === "-") {
      i += 1;
      break;
    }
    if (w === "+") {
      i += 1;
      continue;
    }
    if (w.startsWith("--") && w.length > 2) {
      const eq = w.indexOf("=");
      const flag = eq >= 0 ? w.slice(0, eq) : w;
      if (SHELL_LONG_ARG_FLAGS.has(flag)) {
        if (eq === -1 && hasBraceWord(segment, i + 1)) {
          flags.ambiguous = true;
          return flags;
        }
        const val = eq >= 0 ? w.slice(eq + 1) : i + 1 < words.length ? decodeWord(words[i + 1], preUnquoted) : "";
        if (isStdinOrFdPath(val)) flags.hasFdRcfile = true;
      } else if (shellName === "zsh") {
        const norm = w.slice(2).toLowerCase().replaceAll("_", "").replaceAll("-", "");
        if (norm === "exec" || norm === "noexec") flags.hasDashN = norm === "noexec";
      }
      i += eq === -1 && SHELL_LONG_ARG_FLAGS.has(flag) ? 2 : 1;
      continue;
    }
    if ((!w.startsWith("-") && !w.startsWith("+")) || w.length <= 1) break;
    i += parseShortShellFlags(shellName, segment, i, w, flags);
    if (flags.ambiguous) return flags;
  }
  flags.nextIdx = i;
  return flags;
}

function inspectShellInvocation(
  shellName: string,
  segment: CommandSegment,
  start: number,
  state: InspectContext,
): CloudDetection {
  const flags = parseShellFlags(shellName, segment, start);
  if (flags.ambiguous) return { kind: "ambiguous" };
  if (flags.hasDashN) return null;
  const { words, stdinScripts, preUnquoted } = segment;
  const i = flags.nextIdx;
  if (hasBraceWord(segment, i)) return { kind: "ambiguous" };
  const childArith: ArithMode =
    shellName === "dash" || shellName === "csh" || shellName === "tcsh"
      ? "subshell"
      : shellName === "sh"
        ? "both"
        : "arith";
  const childState: InspectContext = {
    depth: state.depth + 1,
    arithMode: childArith,
    hasFdStartupEnv: state.hasFdStartupEnv,
  };
  if (flags.hasDashC && i < words.length) {
    const hit = inspectShellScript(decodeWord(words[i], preUnquoted), { ...childState, inheritedStdin: stdinScripts });
    if (hit) return hit;
  }
  const readsStdin =
    flags.hasFdRcfile ||
    state.hasFdStartupEnv ||
    (!flags.hasDashC && (i >= words.length || flags.hasDashS || isStdinOrFdPath(decodeWord(words[i], preUnquoted))));
  return readsStdin ? inspectScripts(stdinScripts, childState) : null;
}

function inspectPkgManagerExec(
  base: string,
  segment: CommandSegment,
  start: number,
  state: InspectContext,
): { detected?: CloudDetection; nextIdx: number | null } {
  const isNpm = base === "npm";
  const preScripts: string[] = [];
  const pre = unwrapWrapper(
    {
      segment,
      spec: isNpm ? NPM_PRE_SPEC : PKG_MANAGER_PRE_SPEC,
      state,
      deferredScripts: isNpm ? preScripts : undefined,
    },
    start,
  );
  if (pre.detected) return { detected: pre.detected, nextIdx: null };
  const sub = pre.nextIdx < segment.words.length ? decodeWord(segment.words[pre.nextIdx], segment.preUnquoted) : "";
  const isExec = isNpm ? sub === "exec" || sub === "x" : sub === "exec" || sub === "dlx";
  if (!isExec) return { nextIdx: null };
  const preHit = inspectScripts(preScripts, {
    depth: state.depth + 1,
    inheritedStdin: segment.stdinScripts,
    hasFdStartupEnv: state.hasFdStartupEnv,
  });
  if (preHit) return { detected: preHit, nextIdx: null };
  const res = unwrapWrapper({ segment, spec: NPX_SPEC, state }, pre.nextIdx + 1);
  return { detected: res.detected, nextIdx: res.nextIdx };
}

function inspectSourceBuiltin(segment: CommandSegment, start: number, state: InspectContext): CloudDetection {
  const { words, preUnquoted } = segment;
  if (hasBraceWord(segment, start)) return { kind: "ambiguous" };
  const argIdx = start < words.length && decodeWord(words[start], preUnquoted) === "--" ? start + 1 : start;
  if (hasBraceWord(segment, argIdx)) return { kind: "ambiguous" };
  if (argIdx >= words.length || !isStdinOrFdPath(decodeWord(words[argIdx], preUnquoted))) return null;
  return inspectScripts(segment.stdinScripts, { depth: state.depth + 1, hasFdStartupEnv: state.hasFdStartupEnv });
}

function inspectEnvDeclBuiltin(segment: CommandSegment, start: number, state: InspectContext): CloudDetection {
  for (let j = start; j < segment.words.length; j += 1) {
    if (hasBraceWord(segment, j)) return { kind: "ambiguous" };
    const hit = inspectEnvAssign(segment.words[j], segment.preUnquoted, state);
    if (hit) return hit;
  }
  return null;
}

function inspectCommandSegment(segment: CommandSegment, state: InspectContext): CloudDetection {
  const { words, preUnquoted } = segment;
  const segState: InspectContext = { ...state };
  let i = 0;
  while (i < words.length) {
    const raw = words[i];
    const unquoted = decodeWord(raw, preUnquoted);
    if (matchAssignPrefix(unquoted)) {
      const hit = inspectEnvAssign(raw, preUnquoted, segState);
      if (hit) return hit;
      if (segState.hasFdStartupEnv) state.hasFdStartupEnv = true;
      i += 1;
      continue;
    }
    const cleanRaw = preUnquoted ? "" : stripLineContinuations(raw);
    const skipsNamedPrefix =
      (cleanRaw === "function" && i + 1 < words.length) ||
      (cleanRaw === "coproc" && i + 2 < words.length && COPROC_COMPOUND_OPENERS.has(unquoteWord(words[i + 2])));
    if (skipsNamedPrefix) {
      i += 2;
      continue;
    }
    if (cleanRaw && SHELL_PREFIX_KEYWORDS.has(cleanRaw)) {
      i += 1;
      continue;
    }
    if (hasBraceWord(segment, i)) return { kind: "ambiguous" };
    if (unquoted === "." || unquoted === "source") return inspectSourceBuiltin(segment, i + 1, segState);
    const slash = unquoted.lastIndexOf("/");
    const base = (slash >= 0 ? unquoted.slice(slash + 1) : unquoted).toLowerCase();
    if (base === "claude" || base === "agy") return { kind: "cli", cli: base };
    if (base === "trap") return inspectTrapBuiltin(segment, i + 1, segState);
    if (ENV_DECL_BUILTINS.has(base)) return inspectEnvDeclBuiltin(segment, i + 1, state);
    if (base === "command") {
      const cmd = unwrapCommandBuiltin(segment, i + 1);
      if (cmd.ambiguous || cmd.nextIdx === null) return cmd.ambiguous ? { kind: "ambiguous" } : null;
      i = cmd.nextIdx;
      continue;
    }
    if (SHELL_BINARIES.has(base)) return inspectShellInvocation(base, segment, i + 1, segState);
    if (base === "pnpm" || base === "yarn" || base === "npm") {
      const res = inspectPkgManagerExec(base, segment, i + 1, segState);
      if (res.detected || res.nextIdx === null) return res.detected ?? null;
      i = res.nextIdx;
      continue;
    }
    const spec = WRAPPERS[base];
    if (!spec) return null;
    const res = unwrapWrapper({ segment, spec, state: segState }, i + 1);
    if (res.detected) return res.detected;
    if (base === "exec" && res.nextIdx >= words.length && state.inheritedStdin) {
      for (const s of segment.stdinScripts) {
        if (!state.inheritedStdin.includes(s)) state.inheritedStdin.push(s);
      }
    }
    i = res.nextIdx;
  }
  return null;
}

function inspectShellScript(command: string, opts: InspectContext): CloudDetection {
  if (opts.depth > MAX_SHELL_PARSE_DEPTH) return { kind: "depth-exceeded" };
  if (!command.trim()) return null;
  const arithMode = opts.arithMode ?? "arith";
  const { segments, substitutions, compoundStdinScripts, depthExceeded, ambiguous } = tokenizeShell(command, arithMode);
  if (depthExceeded) return { kind: "depth-exceeded" };
  if (opts.inheritedStdin?.length) compoundStdinScripts.push(...opts.inheritedStdin);
  const state: InspectContext = {
    depth: opts.depth,
    inheritedStdin: compoundStdinScripts,
    hasFdStartupEnv: opts.hasFdStartupEnv,
  };
  for (const segment of segments) {
    const target =
      compoundStdinScripts.length > 0
        ? { ...segment, stdinScripts: [...segment.stdinScripts, ...compoundStdinScripts] }
        : segment;
    const hit = inspectCommandSegment(target, state);
    if (hit) return hit;
  }
  const subState: InspectContext = {
    depth: opts.depth + 1,
    arithMode,
    inheritedStdin: compoundStdinScripts,
    hasFdStartupEnv: state.hasFdStartupEnv,
  };
  return inspectScripts(substitutions, subState) ?? (ambiguous ? { kind: "ambiguous" } : null);
}

export function detectCloudCliInvocation(command: string): CloudDetection {
  return inspectShellScript(command, { depth: 0, hasFdStartupEnv: false });
}
