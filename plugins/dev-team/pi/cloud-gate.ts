/**
 * Session cloud-mode state, /cloud command handler, and quote-aware bash cloud-CLI detector.
 */

import { posix } from "node:path";

const CLOUD_MODES = ["off", "ask", "once", "on"] as const;
type CloudMode = (typeof CLOUD_MODES)[number];
type CloudBaseMode = "off" | "ask";
type CloudCli = "claude" | "agy";
type ArithMode = "arith" | "subshell" | "both";
type CloudDetection = { kind: "cli"; cli: CloudCli } | { kind: "depth-exceeded" } | { kind: "ambiguous" } | null;

export interface CloudGateState {
  mode: CloudMode;
  baseMode: CloudBaseMode;
}

export interface CloudUiContext {
  hasUI?: boolean;
  ui?: {
    confirm?: (title: string, message: string) => Promise<boolean>;
    notify?: (message: string, type?: "info" | "warning" | "error") => void;
  };
}

export const CLOUD_MODE_NOTICES: Readonly<Partial<Record<CloudMode, string>>> = {
  off: 'Cloud backends (claude, agy) are DISABLED in this session. Stay local on backend="pi" and never invoke claude or agy via run_agent or bash.',
  ask: 'Cloud backends (claude, agy) require explicit user approval. Stay local on backend="pi" and do NOT call backend="claude", backend="agy", or the claude/agy CLIs unless the user explicitly asks you to.',
};

const MAX_SHELL_PARSE_DEPTH = 8;
const ENV_ASSIGN_RE = /^[A-Za-z_][A-Za-z0-9_]*(?:\[[^\]]*\])?\+?=/;
const SHELL_PREFIX_KEYWORDS: ReadonlySet<string> = new Set([
  "!", "{", "if", "then", "else", "elif", "do", "while", "until", "coproc",
]);
const CMD_POS_KEYWORDS: ReadonlySet<string> = new Set([...SHELL_PREFIX_KEYWORDS, "time"]);
const COMPOUND_CLOSERS: ReadonlySet<string> = new Set(["}", "fi", "done", "esac"]);
const COPROC_COMPOUND_OPENERS: ReadonlySet<string> = new Set(["{", "if", "while", "until", "for", "select", "case", "("]);
const SHELL_BINARIES: ReadonlySet<string> = new Set(["sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh"]);
const SHELL_LONG_ARG_FLAGS: ReadonlySet<string> = new Set(["--rcfile", "--init-file"]);

interface ParseContext {
  input: string;
  substitutions?: string[];
  depthExceeded: boolean;
  ambiguous: boolean;
}

interface PendingHeredoc {
  delimiter: string;
  quoted: boolean;
  stripTabs: boolean;
  targetScripts: string[];
}

interface CommandSegment {
  words: string[];
  stdinScripts: string[];
  preUnquoted?: boolean;
}

interface TokenizedShell {
  segments: CommandSegment[];
  substitutions: string[];
  compoundStdinScripts: string[];
  depthExceeded: boolean;
  ambiguous: boolean;
}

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

const NPM_LONG_FLAGS = [
  "--cache", "--prefix", "--userconfig", "--registry", "--shell", "--workspace", "--loglevel", "--globalconfig", "--location",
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
  longArgFlags: new Set(["--dir", "--cwd", "--filter", "--workspace-root", "--config", "--package", ...NPM_LONG_FLAGS]),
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
    longArgFlags: new Set(["--user", "--group", "--chdir", "--host", "--prompt", "--role", "--type", "--other-user"]),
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

const ANSI_C_SIMPLE: Readonly<Record<string, string>> = {
  a: "\x07", b: "\b", e: "\x1b", E: "\x1b", f: "\f", n: "\n", r: "\r", t: "\t", v: "\v", "\\": "\\", "'": "'", '"': '"',
};

const ENV_S_ESCAPES: Readonly<Record<string, string>> = {
  _: " ", t: "\t", n: "\n", r: "\r", f: "\f", v: "\v", "#": "#", "\\": "\\",
};

function parseCloudMode(raw: string | undefined): CloudMode | undefined {
  const normalized = raw?.trim().toLowerCase();
  if (normalized && (CLOUD_MODES as readonly string[]).includes(normalized)) {
    return normalized as CloudMode;
  }
  return undefined;
}

export function resetCloudState(state: CloudGateState): void {
  const initial = parseCloudMode(process.env.DEV_TEAM_CLOUD_MODE) ?? "ask";
  state.mode = initial;
  state.baseMode = initial === "off" ? "off" : "ask";
}

export async function authorizeCloudCall(
  state: CloudGateState,
  uiCtx: CloudUiContext,
  subject: string,
  title: string,
  detail: string,
): Promise<string | undefined> {
  if (state.mode === "on") return undefined;
  if (state.mode === "once") {
    state.mode = state.baseMode;
    return undefined;
  }
  if (state.mode === "off") {
    return `${subject} disabled (cloud mode is "off"; run /cloud ask, /cloud once, or /cloud on to allow).`;
  }
  if (!uiCtx.hasUI || !uiCtx.ui?.confirm) {
    return `${subject} requires interactive approval (no UI available); run /cloud on or stay on backend="pi".`;
  }
  try {
    const approved = await uiCtx.ui.confirm(title, detail);
    if (approved === true) return undefined;
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    return `${subject} denied (confirmation failed: ${msg}).`;
  }
  return `${subject} denied by user.`;
}

export function handleCloudCommand(state: CloudGateState, rawArgs: string | undefined, ctx: CloudUiContext): void {
  const notify = (message: string, level: "info" | "warning"): void => {
    if (ctx.ui?.notify) ctx.ui.notify(message, level);
    else process.stderr.write(`${message}\n`);
  };
  const trimmed = (rawArgs ?? "").trim().toLowerCase();
  if (!trimmed || trimmed === "status") {
    notify(`Cloud backend mode: \`${state.mode}\``, "info");
    return;
  }
  const next = parseCloudMode(trimmed);
  if (next) {
    state.mode = next;
    if (next === "off" || next === "ask") state.baseMode = next;
    notify(`Cloud backend mode set to \`${state.mode}\`.`, "info");
    return;
  }
  notify("Usage: /cloud [off|ask|once|on|status]", "warning");
}

function lineContinuationLen(input: string, idx: number): number {
  return input[idx] === "\\" && input[idx + 1] === "\n" ? 2 : 0;
}

function nextNonContIdx(input: string, idx: number): number {
  let i = idx;
  while (i < input.length) {
    const cont = lineContinuationLen(input, i);
    if (cont === 0) break;
    i += cont;
  }
  return i;
}

function skipHorizontalSpace(input: string, start: number): number {
  let i = start;
  while (i < input.length) {
    const cont = lineContinuationLen(input, i);
    if (cont > 0) i += cont;
    else if (input[i] === " " || input[i] === "\t") i += 1;
    else break;
  }
  return i;
}

function decodeAnsiCEscape(raw: string, slashIdx: number): { ch: string; end: number } {
  const next = raw[slashIdx + 1];
  if (next === undefined) return { ch: "\\", end: slashIdx + 1 };
  if (next in ANSI_C_SIMPLE) return { ch: ANSI_C_SIMPLE[next], end: slashIdx + 2 };
  if (next === "c" && slashIdx + 2 < raw.length) {
    const dblSlash = raw[slashIdx + 2] === "\\" && raw[slashIdx + 3] === "\\";
    const ctrlChar = dblSlash ? "\\" : raw[slashIdx + 2];
    return { ch: String.fromCharCode(ctrlChar.toUpperCase().charCodeAt(0) ^ 0x40), end: slashIdx + (dblSlash ? 4 : 3) };
  }
  if (next === "x" || next === "u" || next === "U") {
    const maxDigits = next === "x" ? 2 : next === "u" ? 4 : 8;
    const hex = /^[0-9A-Fa-f]+/.exec(raw.slice(slashIdx + 2, slashIdx + 2 + maxDigits))?.[0];
    if (hex) {
      const code = Number.parseInt(hex, 16);
      const ch = next === "x" ? String.fromCharCode(code) : code <= 0x10ffff ? String.fromCodePoint(code) : "";
      return { ch, end: slashIdx + 2 + hex.length };
    }
  }
  const oct = /^[0-7]{1,3}/.exec(raw.slice(slashIdx + 1, slashIdx + 4))?.[0];
  if (oct) return { ch: String.fromCharCode(Number.parseInt(oct, 8) & 0xff), end: slashIdx + 1 + oct.length };
  return { ch: `\\${next}`, end: slashIdx + 2 };
}

function skipSingleQuoted(input: string, openQuoteIdx: number, ctx?: ParseContext): number {
  const close = input.indexOf("'", openQuoteIdx + 1);
  if (close === -1) {
    if (ctx) ctx.ambiguous = true;
    return input.length;
  }
  return close + 1;
}

function skipAnsiCSingleQuoted(input: string, openQuoteIdx: number, ctx?: ParseContext): number {
  let i = openQuoteIdx + 1;
  while (i < input.length) {
    if (input[i] === "\\" && i + 1 < input.length) {
      if (ctx && input[i + 1] === "'") ctx.ambiguous = true;
      i += 2;
    } else if (input[i] === "'") return i + 1;
    else i += 1;
  }
  if (ctx) ctx.ambiguous = true;
  return i;
}

function stripLineContinuations(raw: string): string {
  let out = "";
  let i = 0;
  while (i < raw.length) {
    const ch = raw[i];
    const cont = lineContinuationLen(raw, i);
    if (ch === "'") {
      const end = skipSingleQuoted(raw, i);
      out += raw.slice(i, end);
      i = end;
    } else if (cont > 0) {
      i += cont;
    } else if (ch === "\\" && i + 1 < raw.length) {
      out += raw.slice(i, i + 2);
      i += 2;
    } else if (ch === "$" && raw[nextNonContIdx(raw, i + 1)] === "'") {
      const next = nextNonContIdx(raw, i + 1);
      const end = skipAnsiCSingleQuoted(raw, next);
      out += `$${raw.slice(next, end)}`;
      i = end;
    } else {
      out += ch;
      i += 1;
    }
  }
  return out;
}

function decodeAnsiCSegment(raw: string, openQuoteIdx: number): { text: string; end: number } {
  let text = "";
  let truncated = false;
  let i = openQuoteIdx + 1;
  while (i < raw.length && raw[i] !== "'") {
    if (raw[i] === "\\") {
      const dec = decodeAnsiCEscape(raw, i);
      if (dec.ch === "\0") truncated = true;
      else if (!truncated) text += dec.ch;
      i = dec.end;
    } else {
      if (raw[i] === "\0") truncated = true;
      else if (!truncated) text += raw[i];
      i += 1;
    }
  }
  return { text, end: raw[i] === "'" ? i + 1 : i };
}

function unquoteWord(raw: string, heredocCtx?: ParseContext): string {
  let out = "";
  let inDouble = false;
  let i = 0;
  while (i < raw.length) {
    const cont = lineContinuationLen(raw, i);
    if (cont > 0) { i += cont; continue; }
    const ch = raw[i];
    if (inDouble) {
      if (ch === '"') { inDouble = false; i += 1; }
      else if (ch === "\\" && i + 1 < raw.length && '"\\$`'.includes(raw[i + 1])) { out += raw[i + 1]; i += 2; }
      else { out += ch; i += 1; }
      continue;
    }
    if (ch === "'") {
      const end = skipSingleQuoted(raw, i);
      out += raw.slice(i + 1, end > i + 1 && raw[end - 1] === "'" ? end - 1 : end);
      i = end;
    } else if (ch === "$" && (raw[nextNonContIdx(raw, i + 1)] === "'" || raw[nextNonContIdx(raw, i + 1)] === '"')) {
      const next = nextNonContIdx(raw, i + 1);
      if (heredocCtx) heredocCtx.ambiguous = true;
      if (raw[next] === "'") {
        const dec = decodeAnsiCSegment(raw, next);
        out += dec.text;
        i = dec.end;
      } else {
        if (heredocCtx) out += "$";
        inDouble = true;
        i = next + 1;
      }
    } else if (ch === '"') { inDouble = true; i += 1; }
    else if (ch === "\\" && i + 1 < raw.length) { out += raw[i + 1]; i += 2; }
    else { out += ch; i += 1; }
  }
  return out;
}

function readBacktick(openTickIdx: number, inDoubleQuote: boolean, ctx: ParseContext): { content: string; end: number } {
  const { input } = ctx;
  let content = "";
  let i = openTickIdx + 1;
  while (i < input.length) {
    const cont = lineContinuationLen(input, i);
    if (cont > 0) { i += cont; continue; }
    const ch = input[i];
    if (ch === "\\" && i + 1 < input.length) {
      const next = input[i + 1];
      const strip = next === "`" || next === "\\" || next === "$" || (inDoubleQuote && next === '"');
      content += strip ? next : `\\${next}`;
      i += 2;
      continue;
    }
    if (ch === "`") return { content, end: i + 1 };
    content += ch;
    i += 1;
  }
  ctx.ambiguous = true;
  return { content, end: i };
}

function matchRedirOp(input: string, start: number): { op: string; end: number } | null {
  let p = start;
  let hasDigits = false;
  while (p < input.length) {
    p = nextNonContIdx(input, p);
    if (p >= input.length || input[p] < "0" || input[p] > "9") break;
    hasDigits = true;
    p += 1;
  }
  const c0 = input[p];
  if (c0 !== "<" && c0 !== ">" && c0 !== "&") return null;
  const p1 = nextNonContIdx(input, p + 1);
  const c1 = input[p1];
  const p2 = nextNonContIdx(input, p1 + 1);
  const c2 = input[p2];
  if (c0 === "&") {
    if (hasDigits || c1 !== ">") return null;
    return c2 === ">" ? { op: "&>>", end: p2 + 1 } : { op: "&>", end: p1 + 1 };
  }
  if (c0 === "<") {
    if (c1 === "(") return null;
    if (c1 === "<") {
      if (c2 === "<") return { op: "<<<", end: p2 + 1 };
      if (c2 === "-") return { op: "<<-", end: p2 + 1 };
      return { op: "<<", end: p1 + 1 };
    }
    return c1 === ">" || c1 === "&" ? { op: `<${c1}`, end: p1 + 1 } : { op: "<", end: p + 1 };
  }
  if (c1 === "(") return null;
  return c1 === ">" || c1 === "|" || c1 === "&" ? { op: `>${c1}`, end: p1 + 1 } : { op: ">", end: p + 1 };
}

function stepQuotedOrSubst(
  i: number, inDouble: boolean, dollarInDouble: boolean, ctx: ParseContext, nestedDepth: number,
): { end: number; inDouble: boolean; quotedOrSubst: boolean } | null {
  const { input } = ctx;
  const cont = lineContinuationLen(input, i);
  if (cont > 0) return { end: i + cont, inDouble, quotedOrSubst: false };
  const ch = input[i];
  if (ch === "\\" && i + 1 < input.length) return { end: i + 2, inDouble, quotedOrSubst: true };
  if (ch === "$") {
    const step = stepDollar(i, dollarInDouble, ctx, nestedDepth);
    return { end: step.end, inDouble: inDouble || step.enteredDouble, quotedOrSubst: true };
  }
  if (ch === "`") {
    const sub = readBacktick(i, dollarInDouble, ctx);
    ctx.substitutions?.push(sub.content);
    return { end: sub.end, inDouble, quotedOrSubst: true };
  }
  if (inDouble) return { end: i + 1, inDouble: ch !== '"', quotedOrSubst: false };
  return null;
}

function skipArithExpr(secondOpenIdx: number, ctx: ParseContext, nestedDepth: number): { closed: boolean; closeStart: number; end: number } {
  const { input } = ctx;
  let parenDepth = 0;
  let inDouble = false;
  let i = secondOpenIdx + 1;
  while (i < input.length) {
    const step = stepQuotedOrSubst(i, inDouble, inDouble, ctx, nestedDepth);
    if (step) { inDouble = step.inDouble; i = step.end; continue; }
    const ch = input[i];
    if (ch === "'") { ctx.ambiguous = true; i += 1; }
    else if (ch === '"') { inDouble = true; i += 1; }
    else if (ch === "(") { parenDepth += 1; i += 1; }
    else if (ch === ")") {
      if (parenDepth > 0) { parenDepth -= 1; i += 1; continue; }
      const next = nextNonContIdx(input, i + 1);
      return input[next] === ")" ? { closed: true, closeStart: i, end: next + 1 } : { closed: false, closeStart: i, end: i };
    } else i += 1;
  }
  ctx.ambiguous = true;
  return { closed: false, closeStart: i, end: i };
}

function trySkipArithCompound(openParenIdx: number, ctx: ParseContext, nestedDepth: number, captureInner = false): number {
  const next = nextNonContIdx(ctx.input, openParenIdx + 1);
  if (ctx.input[next] !== "(") return -1;
  const scratch: ParseContext = { input: ctx.input, substitutions: ctx.substitutions ? [] : undefined, depthExceeded: false, ambiguous: false };
  const arith = skipArithExpr(next, scratch, nestedDepth);
  if (arith.closed || arith.end >= ctx.input.length) {
    if (scratch.substitutions && ctx.substitutions) ctx.substitutions.push(...scratch.substitutions);
    if (scratch.depthExceeded) ctx.depthExceeded = true;
    if (scratch.ambiguous) ctx.ambiguous = true;
  }
  if (!arith.closed) return -1;
  if (captureInner) ctx.substitutions?.push(ctx.input.slice(next + 1, arith.closeStart));
  return arith.end;
}

function stepDollar(dollarIdx: number, inDouble: boolean, ctx: ParseContext, nestedDepth: number): { end: number; enteredDouble: boolean } {
  const { input } = ctx;
  const next = nextNonContIdx(input, dollarIdx + 1);
  if (input[next] === "(" || input[next] === "{") {
    if (nestedDepth >= MAX_SHELL_PARSE_DEPTH) {
      ctx.depthExceeded = true;
      return { end: input.length, enteredDouble: false };
    }
    if (input[next] === "(") {
      const arithEnd = trySkipArithCompound(next, ctx, nestedDepth + 1);
      if (arithEnd >= 0) return { end: arithEnd, enteredDouble: false };
      const sub = readCommandSubst(next, ctx, nestedDepth + 1);
      ctx.substitutions?.push(sub.content);
      return { end: sub.end, enteredDouble: false };
    }
    return { end: skipParamExpansion(next, inDouble, ctx, nestedDepth + 1), enteredDouble: false };
  }
  if (!inDouble && input[next] === "'") return { end: skipAnsiCSingleQuoted(input, next, ctx), enteredDouble: false };
  if (!inDouble && input[next] === '"') return { end: next + 1, enteredDouble: true };
  return { end: dollarIdx + 1, enteredDouble: false };
}

function skipParamExpansion(openBraceIdx: number, outerDouble: boolean, ctx: ParseContext, nestedDepth: number): number {
  const { input } = ctx;
  let inDouble = false;
  let inSingle = false;
  let i = openBraceIdx + 1;
  while (i < input.length) {
    const step = stepQuotedOrSubst(i, inDouble, outerDouble || inDouble, ctx, nestedDepth);
    if (step) { inDouble = step.inDouble; i = step.end; continue; }
    const ch = input[i];
    if (ch === "'") {
      if (outerDouble) { inSingle = !inSingle; i += 1; }
      else i = skipSingleQuoted(input, i, ctx);
    } else if (ch === '"') { if (outerDouble && inSingle) ctx.ambiguous = true; inDouble = true; i += 1; }
    else if (ch === "}") { if (outerDouble && inSingle) ctx.ambiguous = true; return i + 1; }
    else i += 1;
  }
  ctx.ambiguous = true;
  return i;
}

interface CaseFrame {
  depth: number;
  stage: "word" | "in" | "pattern-start" | "pattern-alt" | "body";
}

interface CaseTracker {
  depth: number;
  inCmdPos: boolean;
  expectFuncName: boolean;
  emptyParen: boolean;
  caseStack: CaseFrame[];
}

interface SubstState extends CaseTracker {
  curWord: string;
  curWordQuoted: boolean;
  pendingHeredocs: PendingHeredoc[];
}

function queueHeredoc(
  afterOpIdx: number, stripTabs: boolean, pendingHeredocs: PendingHeredoc[], targetScripts: string[], ctx: ParseContext,
): number {
  const i = skipHorizontalSpace(ctx.input, afterOpIdx);
  const delimCtx: ParseContext = { input: ctx.input, depthExceeded: false, ambiguous: false };
  const delimWord = readShellWord(i, delimCtx);
  if (delimCtx.ambiguous) ctx.ambiguous = true;
  if (delimWord.raw.length > 0) {
    const cleanRaw = stripLineContinuations(delimWord.raw);
    const delimiter = unquoteWord(cleanRaw, ctx);
    pendingHeredocs.push({ delimiter, quoted: /['"\\]/.test(cleanRaw), stripTabs, targetScripts });
  }
  return delimWord.end;
}

function isInCasePattern(t: CaseTracker): boolean {
  const top = t.caseStack[t.caseStack.length - 1];
  return Boolean(top && top.depth === t.depth && (top.stage === "pattern-start" || top.stage === "pattern-alt"));
}

function advanceCaseWord(t: CaseTracker, word: string, hasWord: boolean): void {
  if (!hasWord) return;
  if (t.expectFuncName) { t.expectFuncName = false; t.inCmdPos = true; return; }
  const top = t.caseStack[t.caseStack.length - 1];
  const inPat = isInCasePattern(t);
  if (top && top.depth === t.depth && top.stage === "word") { top.stage = "in"; t.inCmdPos = false; return; }
  if (top && top.depth === t.depth && top.stage === "in") {
    if (word === "in") top.stage = "pattern-start";
    else t.caseStack.pop();
    t.inCmdPos = false;
    return;
  }
  if (t.inCmdPos && !inPat && word === "{") return;
  if (t.inCmdPos && !inPat && word === "function") { t.expectFuncName = true; t.inCmdPos = false; return; }
  if (t.inCmdPos && !inPat && word === "case") { t.caseStack.push({ depth: t.depth, stage: "word" }); t.inCmdPos = false; return; }
  if (top && top.depth === t.depth && word === "esac" && (top.stage === "pattern-start" || (top.stage === "body" && t.inCmdPos))) {
    t.caseStack.pop();
    t.inCmdPos = false;
    return;
  }
  if (t.inCmdPos && (CMD_POS_KEYWORDS.has(word) || ENV_ASSIGN_RE.test(word))) return;
  t.inCmdPos = false;
}

function stepCaseOperator(input: string, i: number, t: CaseTracker): { end: number; flush: boolean; handled: boolean } {
  const ch = input[i];
  const top = t.caseStack[t.caseStack.length - 1];
  const inPat = isInCasePattern(t);
  if (ch === "|" && inPat && top) { top.stage = "pattern-alt"; t.inCmdPos = false; return { end: i + 1, flush: false, handled: true }; }
  if (ch === ";" && top && top.depth === t.depth) {
    const p1 = nextNonContIdx(input, i + 1);
    if (input[p1] === ";" || input[p1] === "&") {
      const p2 = input[p1] === ";" ? nextNonContIdx(input, p1 + 1) : -1;
      top.stage = "pattern-start";
      t.inCmdPos = true;
      return { end: p2 >= 0 && input[p2] === "&" ? p2 + 1 : p1 + 1, flush: true, handled: true };
    }
  }
  if (ch === "(" && top && top.depth === t.depth && top.stage === "pattern-start") {
    top.stage = "pattern-alt";
    t.inCmdPos = false;
    return { end: i + 1, flush: false, handled: true };
  }
  if (ch === ")" && inPat && top) { top.stage = "body"; t.inCmdPos = true; return { end: i + 1, flush: true, handled: true }; }
  return { end: i, flush: false, handled: false };
}

function stepSubstOperator(i: number, state: SubstState, ctx: ParseContext, nestedDepth: number): number {
  const { input } = ctx;
  const hasWord = state.curWord.length > 0 || state.curWordQuoted;
  const word = state.curWordQuoted ? "" : state.curWord;
  state.curWord = "";
  state.curWordQuoted = false;
  advanceCaseWord(state, word, hasWord);
  const ch = input[i];
  if (ch === " " || ch === "\t" || ch === "\r") return i + 1;
  const wasEmptyParen = state.emptyParen;
  state.emptyParen = false;
  if (ch === "\n") {
    state.inCmdPos = true;
    state.expectFuncName = false;
    if (state.pendingHeredocs.length === 0) return i + 1;
    const end = consumeHeredocs(i + 1, state.pendingHeredocs, ctx);
    state.pendingHeredocs.length = 0;
    return end;
  }
  if (ch === "<" || ch === ">") {
    const redir = matchRedirOp(input, i);
    if (redir) {
      return redir.op === "<<" || redir.op === "<<-"
        ? queueHeredoc(redir.end, redir.op.endsWith("-"), state.pendingHeredocs, [], ctx)
        : redir.end;
    }
  }
  const caseStep = stepCaseOperator(input, i, state);
  if (caseStep.handled) return caseStep.end;
  if (ch === ";" || ch === "|" || ch === "&") { state.inCmdPos = true; state.expectFuncName = false; return i + 1; }
  if (ch === "(") {
    const arithEnd = trySkipArithCompound(i, ctx, nestedDepth);
    if (arithEnd >= 0) { state.inCmdPos = false; return arithEnd; }
    state.depth += 1;
    state.inCmdPos = true;
    state.emptyParen = true;
    return i + 1;
  }
  if (ch === ")") { state.depth -= 1; state.inCmdPos = wasEmptyParen; }
  return i + 1;
}

function readCommandSubst(openParenIdx: number, outerCtx: ParseContext, nestedDepth = 0): { content: string; end: number } {
  const { input } = outerCtx;
  const innerCtx: ParseContext = { input, depthExceeded: false, ambiguous: false };
  const state: SubstState = {
    depth: 1, curWord: "", curWordQuoted: false, inCmdPos: true, expectFuncName: false, emptyParen: false, caseStack: [], pendingHeredocs: [],
  };
  let inDouble = false;
  let atWordStart = true;
  let i = openParenIdx + 1;
  while (i < input.length && state.depth > 0) {
    const step = stepQuotedOrSubst(i, inDouble, inDouble, innerCtx, nestedDepth);
    if (step) {
      inDouble = step.inDouble;
      if (step.quotedOrSubst) { atWordStart = false; state.curWordQuoted = true; state.emptyParen = false; }
      i = step.end;
      continue;
    }
    const ch = input[i];
    if (atWordStart && ch === "#") {
      const nl = input.indexOf("\n", i);
      i = nl === -1 ? input.length : nl;
    } else if (ch === "'" || ch === '"') {
      i = ch === "'" ? skipSingleQuoted(input, i, innerCtx) : i + 1;
      if (ch === '"') inDouble = true;
      atWordStart = false;
      state.curWordQuoted = true;
      state.emptyParen = false;
    } else if (/[ \t\r\n;|&()<>]/.test(ch)) {
      atWordStart = true;
      i = stepSubstOperator(i, state, innerCtx, nestedDepth);
    } else {
      state.curWord += ch;
      atWordStart = false;
      state.emptyParen = false;
      i += 1;
    }
  }
  if (state.depth > 0 || inDouble || state.pendingHeredocs.length > 0) innerCtx.ambiguous = true;
  if (innerCtx.depthExceeded) outerCtx.depthExceeded = true;
  if (innerCtx.ambiguous) outerCtx.ambiguous = true;
  return { content: input.slice(openParenIdx + 1, state.depth === 0 ? i - 1 : i), end: i };
}

function readShellWord(start: number, ctx: ParseContext): { raw: string; end: number } {
  const { input } = ctx;
  let inDouble = false;
  let i = start;
  while (i < input.length) {
    const step = stepQuotedOrSubst(i, inDouble, inDouble, ctx, 0);
    if (step) { inDouble = step.inDouble; i = step.end; continue; }
    const ch = input[i];
    if ((ch === "<" || ch === ">") && input[i + 1] === "(") {
      const sub = readCommandSubst(i + 1, ctx);
      ctx.substitutions?.push(sub.content);
      i = sub.end;
    } else if (ch === "'") i = skipSingleQuoted(input, i, ctx);
    else if (ch === '"') { inDouble = true; i += 1; }
    else if (/[ \t\r\n;|&()<>]/.test(ch)) break;
    else i += 1;
  }
  if (inDouble) ctx.ambiguous = true;
  return { raw: input.slice(start, i), end: i };
}

function processUnquotedHeredoc(body: string, parentCtx: ParseContext): string {
  const bodyCtx: ParseContext = { input: body, substitutions: parentCtx.substitutions, depthExceeded: false, ambiguous: false };
  let out = "";
  let i = 0;
  while (i < body.length) {
    const cont = lineContinuationLen(body, i);
    if (cont > 0) { i += cont; continue; }
    const ch = body[i];
    if (ch === "\\" && i + 1 < body.length && "$`\\".includes(body[i + 1])) { out += body[i + 1]; i += 2; }
    else if (ch === "$") { const end = stepDollar(i, true, bodyCtx, 0).end; out += body.slice(i, end); i = end; }
    else if (ch === "`") {
      const sub = readBacktick(i, false, bodyCtx);
      bodyCtx.substitutions?.push(sub.content);
      out += body.slice(i, sub.end);
      i = sub.end;
    } else { out += ch; i += 1; }
  }
  if (bodyCtx.depthExceeded) parentCtx.depthExceeded = true;
  if (bodyCtx.ambiguous) parentCtx.ambiguous = true;
  return out;
}

function consumeHeredocs(start: number, queue: PendingHeredoc[], ctx: ParseContext): number {
  const { input } = ctx;
  let i = start;
  for (const hd of queue) {
    const bodyStart = i;
    let bodyEnd = i;
    let closed = false;
    while (i < input.length) {
      const nl = input.indexOf("\n", i);
      const lineEnd = nl === -1 ? input.length : nl;
      const rawLine = input.slice(i, lineEnd);
      const candidate = hd.stripTabs ? rawLine.replace(/^\t+/, "") : rawLine;
      i = nl === -1 ? input.length : nl + 1;
      if (candidate === hd.delimiter) { closed = true; break; }
      bodyEnd = i;
    }
    if (!closed) ctx.ambiguous = true;
    if (bodyEnd > bodyStart) {
      const rawBody = input.slice(bodyStart, bodyEnd);
      const body = hd.stripTabs ? rawBody.replace(/^\t+/gm, "") : rawBody;
      hd.targetScripts.push(hd.quoted ? body : processUnquotedHeredoc(body, ctx));
    }
  }
  return i;
}

function consumeRedirection(
  afterOpIdx: number, op: string, currentSeg: CommandSegment, pendingHeredocs: PendingHeredoc[], ctx: ParseContext, compoundStdinScripts: string[],
): number {
  const isCompound = currentSeg.words.length === 0 || COMPOUND_CLOSERS.has(stripLineContinuations(currentSeg.words[0]));
  const targetScripts = isCompound ? compoundStdinScripts : currentSeg.stdinScripts;
  if (op === "<<" || op === "<<-") {
    return queueHeredoc(afterOpIdx, op.endsWith("-"), pendingHeredocs, targetScripts, ctx);
  }
  const i = skipHorizontalSpace(ctx.input, afterOpIdx);
  if (i >= ctx.input.length || /[ \t\r\n;|&()]/.test(ctx.input[i])) return i;
  const target = readShellWord(i, ctx);
  if (op === "<<<" && target.raw) targetScripts.push(unquoteWord(target.raw));
  return target.end;
}

function tokenizeShell(input: string, arithMode: ArithMode): TokenizedShell {
  const segments: CommandSegment[] = [];
  const compoundStdinScripts: string[] = [];
  const ctx: ParseContext = { input, substitutions: [], depthExceeded: false, ambiguous: false };
  const pendingHeredocs: PendingHeredoc[] = [];
  const tracker: CaseTracker = { depth: 0, inCmdPos: true, expectFuncName: false, emptyParen: false, caseStack: [] };
  let current: CommandSegment = { words: [], stdinScripts: [] };
  const flush = (): void => { if (current.words.length > 0) segments.push(current); current = { words: [], stdinScripts: [] }; };
  const flushCmd = (): void => { flush(); tracker.inCmdPos = true; tracker.expectFuncName = false; };
  let i = 0;
  while (i < input.length) {
    i = skipHorizontalSpace(input, i);
    if (i >= input.length) break;
    const ch = input[i];
    if (ch === "\r") { i += 1; continue; }
    if (ch === "#") { const nl = input.indexOf("\n", i); i = nl === -1 ? input.length : nl; continue; }
    const wasEmptyParen = tracker.emptyParen;
    tracker.emptyParen = false;
    if (ch === "\n") {
      flushCmd();
      i += 1;
      if (pendingHeredocs.length > 0) { i = consumeHeredocs(i, pendingHeredocs, ctx); pendingHeredocs.length = 0; }
      continue;
    }
    if (input.slice(i, i + 2) === "&&" || input.slice(i, i + 2) === "||" || input.slice(i, i + 2) === "|&") { flushCmd(); i += 2; continue; }
    const caseStep = stepCaseOperator(input, i, tracker);
    if (caseStep.handled) { if (caseStep.flush) flush(); i = caseStep.end; continue; }
    const arithEnd = ch === "(" && arithMode !== "subshell" ? trySkipArithCompound(i, ctx, 0, arithMode === "both") : -1;
    if (arithEnd >= 0) { flush(); tracker.inCmdPos = false; i = arithEnd; continue; }
    const redir = matchRedirOp(input, i);
    if (redir) { i = consumeRedirection(redir.end, redir.op, current, pendingHeredocs, ctx, compoundStdinScripts); continue; }
    if (ch === ";" || ch === "|" || ch === "&") { flushCmd(); i += 1; continue; }
    if (ch === "(" || ch === ")") {
      flush();
      tracker.depth = ch === "(" ? tracker.depth + 1 : Math.max(0, tracker.depth - 1);
      tracker.inCmdPos = ch === "(" ? true : wasEmptyParen;
      tracker.emptyParen = ch === "(";
      i += 1;
      continue;
    }
    const word = readShellWord(i, ctx);
    if (word.raw) {
      if (!isInCasePattern(tracker)) current.words.push(word.raw);
      const clean = stripLineContinuations(word.raw);
      advanceCaseWord(tracker, /['"\\$`]/.test(clean) ? "" : clean, true);
    }
    i = word.end > i ? word.end : i + 1;
  }
  flush();
  if (pendingHeredocs.length > 0) ctx.ambiguous = true;
  return { segments, substitutions: ctx.substitutions!, compoundStdinScripts, depthExceeded: ctx.depthExceeded, ambiguous: ctx.ambiguous };
}

function decodeWord(raw: string, preUnquoted?: boolean): string {
  return preUnquoted ? raw : unquoteWord(raw);
}

function splitEnvSplitString(str: string): string[] {
  const words: string[] = [];
  let cur = "";
  let hasCur = false;
  let quote: "'" | '"' | null = null;
  const pushCur = (): void => {
    if (hasCur) words.push(cur);
    cur = "";
    hasCur = false;
  };
  let i = 0;
  while (i < str.length) {
    const ch = str[i];
    if (quote === "'") {
      if (ch === "'") { quote = null; i += 1; }
      else if (ch === "\\" && i + 1 < str.length && (str[i + 1] === "'" || str[i + 1] === "\\")) { cur += str[i + 1]; i += 2; }
      else { cur += ch; i += 1; }
      continue;
    }
    if (quote === '"') {
      if (ch === '"') { quote = null; i += 1; }
      else if (ch === "\\" && i + 1 < str.length) {
        const next = str[i + 1];
        cur += next in ENV_S_ESCAPES ? ENV_S_ESCAPES[next] : next === '"' || next === "'" ? next : `\\${next}`;
        i += 2;
      } else { cur += ch; i += 1; }
      continue;
    }
    if (ch === "#" && !hasCur) break;
    if (/[ \t\n\r\f\v]/.test(ch)) { pushCur(); i += 1; }
    else if (ch === "'" || ch === '"') { quote = ch; hasCur = true; i += 1; }
    else if (ch === "\\" && i + 1 < str.length) {
      const next = str[i + 1];
      if (next === "c") break;
      if (next === "_") pushCur();
      else {
        cur += next in ENV_S_ESCAPES ? ENV_S_ESCAPES[next] : next === "'" || next === '"' ? next : `\\${next}`;
        hasCur = true;
      }
      i += 2;
    } else { cur += ch; hasCur = true; i += 1; }
  }
  pushCur();
  return words;
}

interface InspectContext {
  depth: number;
  arithMode?: ArithMode;
  inheritedStdin?: string[];
  hasFdStartupEnv: boolean;
}

function isFdStartupEnvAssign(word: string): boolean {
  const m = /^(?:BASH_ENV|ENV)\+?=(.*)$/.exec(word);
  return Boolean(m && isStdinOrFdPath(m[1]));
}

function hasUnquotedBraceExpansion(raw: string): boolean {
  let inDouble = false;
  let braceDepth = 0;
  const hasExp: boolean[] = [];
  let i = 0;
  while (i < raw.length) {
    const ch = raw[i];
    if (ch === "\\" && i + 1 < raw.length) { i += 2; continue; }
    if (inDouble) { if (ch === '"') inDouble = false; i += 1; continue; }
    if (ch === "'") { i = skipSingleQuoted(raw, i); continue; }
    if (ch === '"') { inDouble = true; i += 1; continue; }
    if (ch === "$" && raw[i + 1] === "'") { i = skipAnsiCSingleQuoted(raw, i + 1); continue; }
    if (ch === "$" && raw[i + 1] === "{") { i = skipParamExpansion(i + 1, false, { input: raw, depthExceeded: false, ambiguous: false }, 0); continue; }
    if (ch === "{") { braceDepth += 1; hasExp.push(false); }
    else if (ch === "}" && braceDepth > 0) { braceDepth -= 1; if (hasExp.pop()) return true; }
    else if (braceDepth > 0 && (ch === "," || (ch === "." && raw[i + 1] === "."))) hasExp[braceDepth - 1] = true;
    i += 1;
  }
  return false;
}

function runScriptFlag(
  script: string, spec: WrapperSpec, segment: CommandSegment, afterIdx: number, state: InspectContext, deferredScripts?: string[],
): { detected: CloudDetection; done: boolean } {
  if (spec.envSplitMode) {
    if (state.depth + 1 > MAX_SHELL_PARSE_DEPTH) return { detected: { kind: "depth-exceeded" }, done: true };
    const combined = [
      ...splitEnvSplitString(script),
      ...segment.words.slice(afterIdx).map((w) => decodeWord(w, segment.preUnquoted)),
    ];
    const spliced: CommandSegment = { words: combined, stdinScripts: segment.stdinScripts, preUnquoted: true };
    const envState: InspectContext = { depth: state.depth + 1, hasFdStartupEnv: state.hasFdStartupEnv };
    const envRes = unwrapWrapper(spliced, 0, WRAPPERS.env, envState);
    const detected =
      envRes.detected ??
      inspectCommandSegment({ words: combined.slice(envRes.nextIdx), stdinScripts: segment.stdinScripts, preUnquoted: true }, envState);
    return { detected, done: true };
  }
  if (deferredScripts) {
    if (script) deferredScripts.push(script);
    return { detected: null, done: false };
  }
  const detected = script
    ? inspectShellScript(script, { depth: state.depth + 1, inheritedStdin: segment.stdinScripts, hasFdStartupEnv: state.hasFdStartupEnv })
    : null;
  return { detected, done: Boolean(detected) };
}

function scanShortCluster(
  segment: CommandSegment, idx: number, w: string, spec: WrapperSpec, state: InspectContext, deferredScripts?: string[],
): { detected?: CloudDetection; advance: number; done?: boolean } {
  for (let k = 1; k < w.length; k += 1) {
    const ch = w[k];
    if (spec.shortScriptFlags?.has(ch)) {
      const rest = w.slice(k + 1);
      const script = rest || (idx + 1 < segment.words.length ? decodeWord(segment.words[idx + 1], segment.preUnquoted) : "");
      const advance = rest ? 1 : 2;
      const run = runScriptFlag(script, spec, segment, idx + advance, state, deferredScripts);
      return run.done ? { detected: run.detected, advance: segment.words.length, done: true } : { advance };
    }
    if (spec.shortArgFlags.has(ch)) return { advance: k + 1 < w.length ? 1 : 2 };
  }
  return { advance: 1 };
}

function unwrapWrapper(
  segment: CommandSegment, start: number, spec: WrapperSpec, state: InspectContext, deferredScripts?: string[],
): { detected?: CloudDetection; nextIdx: number } {
  const { words, preUnquoted } = segment;
  let i = start;
  let stopFlags = false;
  while (i < words.length) {
    const w = decodeWord(words[i], preUnquoted);
    if (!stopFlags && w === "--") { i += 1; stopFlags = true; continue; }
    if (!stopFlags && spec.allowBareDash && w === "-") { i += 1; continue; }
    if (!stopFlags && w.startsWith("--") && w.length > 2) {
      const eq = w.indexOf("=");
      const flag = eq >= 0 ? w.slice(0, eq) : w;
      if (spec.longScriptFlags?.has(flag)) {
        const script = eq >= 0 ? w.slice(eq + 1) : i + 1 < words.length ? decodeWord(words[i + 1], preUnquoted) : "";
        const advance = eq >= 0 ? 1 : 2;
        const run = runScriptFlag(script, spec, segment, i + advance, state, deferredScripts);
        if (run.done) return { detected: run.detected, nextIdx: words.length };
        i += advance;
        continue;
      }
      i += eq === -1 && spec.longArgFlags.has(flag) ? 2 : 1;
      continue;
    }
    if (!stopFlags && w.startsWith("-") && w.length > 1) {
      const res = scanShortCluster(segment, i, w, spec, state, deferredScripts);
      if (res.detected || res.done) return { detected: res.detected, nextIdx: words.length };
      i += res.advance;
      continue;
    }
    if (spec.allowEnvAssign && w.includes("=")) {
      if (isFdStartupEnvAssign(w)) state.hasFdStartupEnv = true;
      i += 1;
      continue;
    }
    break;
  }
  i += spec.skipPositional ?? 0;
  if (spec.checkClaudePkg && i < words.length) {
    const pkg = decodeWord(words[i], preUnquoted);
    if (pkg === "@anthropic-ai/claude-code" || pkg.startsWith("@anthropic-ai/claude-code@")) {
      return { detected: { kind: "cli", cli: "claude" }, nextIdx: words.length };
    }
  }
  return { nextIdx: i };
}

function unwrapCommandBuiltin(segment: CommandSegment, start: number): number | null {
  const { words, preUnquoted } = segment;
  let i = start;
  while (i < words.length) {
    const w = decodeWord(words[i], preUnquoted);
    if (w === "--") return i + 1;
    if (/^-[A-Za-z]*[vV][A-Za-z]*$/.test(w)) return null;
    if (w.startsWith("-") && w.length > 1) { i += 1; continue; }
    break;
  }
  return i;
}

function isStdinOrFdPath(rawPath: string): boolean {
  if (!rawPath) return false;
  if (rawPath === "-") return true;
  return /^(?:\/?(?:(?:dev\/|proc\/(?:self|\d+)\/)?fd\/\d+|(?:dev\/)?stdin)|\d+)$/.test(posix.normalize(rawPath));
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
    const w = decodeWord(words[j], preUnquoted);
    if (w === "--") { j += 1; break; }
    if (!w.startsWith("-") || w.length <= 1) break;
    if (/[lp]/.test(w.slice(1))) return null;
    j += 1;
  }
  if (j + 1 >= words.length) return null;
  const action = decodeWord(words[j], preUnquoted);
  if (!action || action === "-" || /^\d+$/.test(action)) return null;
  return inspectShellScript(action, { depth: state.depth + 1, inheritedStdin: segment.stdinScripts, hasFdStartupEnv: state.hasFdStartupEnv });
}

function inspectShellInvocation(shellName: string, segment: CommandSegment, start: number, state: InspectContext): CloudDetection {
  const { words, stdinScripts, preUnquoted } = segment;
  const childArith: ArithMode =
    shellName === "dash" || shellName === "csh" || shellName === "tcsh" ? "subshell" : shellName === "sh" ? "both" : "arith";
  let i = start;
  let hasDashC = false;
  let hasDashN = false;
  let hasDashS = false;
  let hasFdRcfile = false;
  while (i < words.length) {
    const w = decodeWord(words[i], preUnquoted);
    if (w === "--" || w === "-") { i += 1; break; }
    if (w.startsWith("--") && w.length > 2) {
      const eq = w.indexOf("=");
      const flag = eq >= 0 ? w.slice(0, eq) : w;
      if (SHELL_LONG_ARG_FLAGS.has(flag)) {
        const val = eq >= 0 ? w.slice(eq + 1) : i + 1 < words.length ? decodeWord(words[i + 1], preUnquoted) : "";
        if (isStdinOrFdPath(val)) hasFdRcfile = true;
      } else if (shellName === "zsh") {
        const norm = w.slice(2).toLowerCase().replaceAll("_", "").replaceAll("-", "");
        if (norm === "exec" || norm === "noexec") hasDashN = norm === "noexec";
      }
      i += eq === -1 && SHELL_LONG_ARG_FLAGS.has(flag) ? 2 : 1;
      continue;
    }
    if ((!w.startsWith("-") && !w.startsWith("+")) || w.length <= 1) break;
    const isMinus = w[0] === "-";
    let extraArgs = 0;
    for (let k = 1; k < w.length; k += 1) {
      const ch = w[k];
      if (isMinus && ch === "c") hasDashC = true;
      else if (ch === "n") hasDashN = isMinus;
      else if (isMinus && ch === "s") hasDashS = true;
      else if (ch === "o" || ch === "O") {
        const inlineOpt = k + 1 < w.length && (shellName === "zsh" || shellName === "ksh");
        if (!inlineOpt) extraArgs += 1;
        const rawOpt =
          ch !== "o" ? "" : inlineOpt ? w.slice(k + 1) : i + extraArgs < words.length ? decodeWord(words[i + extraArgs], preUnquoted) : "";
        const opt = rawOpt.toLowerCase().replaceAll("_", "");
        if (opt === "noexec") hasDashN = isMinus;
        else if (opt === "exec") hasDashN = !isMinus;
        if (inlineOpt) break;
      }
    }
    i += 1 + extraArgs;
  }
  if (hasDashN) return null;
  const childState: InspectContext = { depth: state.depth + 1, arithMode: childArith, hasFdStartupEnv: state.hasFdStartupEnv };
  if (hasDashC && i < words.length) {
    const hit = inspectShellScript(decodeWord(words[i], preUnquoted), { ...childState, inheritedStdin: stdinScripts });
    if (hit) return hit;
  }
  const readsStdin =
    hasFdRcfile || state.hasFdStartupEnv || (!hasDashC && (i >= words.length || hasDashS || isStdinOrFdPath(decodeWord(words[i], preUnquoted))));
  return readsStdin ? inspectScripts(stdinScripts, childState) : null;
}

function inspectPkgManagerExec(
  base: string, segment: CommandSegment, start: number, state: InspectContext,
): { detected?: CloudDetection; nextIdx: number | null } {
  const isNpm = base === "npm";
  const preScripts: string[] = [];
  const pre = unwrapWrapper(segment, start, isNpm ? NPM_PRE_SPEC : PKG_MANAGER_PRE_SPEC, state, isNpm ? preScripts : undefined);
  const sub = pre.nextIdx < segment.words.length ? decodeWord(segment.words[pre.nextIdx], segment.preUnquoted) : "";
  const isExec = isNpm ? sub === "exec" || sub === "x" : sub === "exec" || sub === "dlx";
  if (!isExec) return { nextIdx: null };
  const preHit = inspectScripts(preScripts, { depth: state.depth + 1, inheritedStdin: segment.stdinScripts, hasFdStartupEnv: state.hasFdStartupEnv });
  if (preHit) return { detected: preHit, nextIdx: null };
  const res = unwrapWrapper(segment, pre.nextIdx + 1, NPX_SPEC, state);
  return { detected: res.detected, nextIdx: res.nextIdx };
}

function inspectCommandSegment(segment: CommandSegment, state: InspectContext): CloudDetection {
  const { words, preUnquoted } = segment;
  const segState: InspectContext = { ...state };
  let i = 0;
  while (i < words.length) {
    const raw = words[i];
    const unquoted = decodeWord(raw, preUnquoted);
    if (ENV_ASSIGN_RE.test(unquoted)) {
      if (isFdStartupEnvAssign(unquoted)) segState.hasFdStartupEnv = true;
      i += 1;
      continue;
    }
    const cleanRaw = preUnquoted ? "" : stripLineContinuations(raw);
    if (cleanRaw === "function" && i + 1 < words.length) { i += 2; continue; }
    if (cleanRaw === "coproc" && i + 2 < words.length && COPROC_COMPOUND_OPENERS.has(unquoteWord(words[i + 2]))) { i += 2; continue; }
    if (cleanRaw && SHELL_PREFIX_KEYWORDS.has(cleanRaw)) { i += 1; continue; }
    if (!preUnquoted && hasUnquotedBraceExpansion(raw)) return { kind: "ambiguous" };
    if (unquoted === "." || unquoted === "source") {
      const next = i + 1;
      const argIdx = next < words.length && decodeWord(words[next], preUnquoted) === "--" ? next + 1 : next;
      if (argIdx >= words.length || !isStdinOrFdPath(decodeWord(words[argIdx], preUnquoted))) return null;
      return inspectScripts(segment.stdinScripts, { depth: segState.depth + 1, hasFdStartupEnv: segState.hasFdStartupEnv });
    }
    const slash = unquoted.lastIndexOf("/");
    const base = (slash >= 0 ? unquoted.slice(slash + 1) : unquoted).toLowerCase();
    if (base === "claude" || base === "agy") return { kind: "cli", cli: base };
    if (base === "trap") return inspectTrapBuiltin(segment, i + 1, segState);
    if (base === "export" || base === "declare" || base === "typeset") {
      for (let j = i + 1; j < words.length; j += 1) {
        if (isFdStartupEnvAssign(decodeWord(words[j], preUnquoted))) state.hasFdStartupEnv = true;
      }
      return null;
    }
    if (base === "command") {
      const next = unwrapCommandBuiltin(segment, i + 1);
      if (next === null) return null;
      i = next;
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
    const res = unwrapWrapper(segment, i + 1, spec, segState);
    if (res.detected) return res.detected;
    if (base === "exec" && res.nextIdx >= words.length && state.inheritedStdin) {
      for (const s of segment.stdinScripts) if (!state.inheritedStdin.includes(s)) state.inheritedStdin.push(s);
    }
    i = res.nextIdx;
  }
  if (segState.hasFdStartupEnv) state.hasFdStartupEnv = true;
  return null;
}

function inspectShellScript(command: string, opts: InspectContext): CloudDetection {
  if (opts.depth > MAX_SHELL_PARSE_DEPTH) return { kind: "depth-exceeded" };
  if (!command.trim()) return null;
  const arithMode = opts.arithMode ?? "arith";
  const { segments, substitutions, compoundStdinScripts, depthExceeded, ambiguous } = tokenizeShell(command, arithMode);
  if (depthExceeded) return { kind: "depth-exceeded" };
  if (opts.inheritedStdin?.length) compoundStdinScripts.push(...opts.inheritedStdin);
  const state: InspectContext = { depth: opts.depth, inheritedStdin: compoundStdinScripts, hasFdStartupEnv: opts.hasFdStartupEnv };
  for (const segment of segments) {
    const target =
      compoundStdinScripts.length > 0 ? { ...segment, stdinScripts: [...segment.stdinScripts, ...compoundStdinScripts] } : segment;
    const hit = inspectCommandSegment(target, state);
    if (hit) return hit;
  }
  const subState: InspectContext = { depth: opts.depth + 1, arithMode, inheritedStdin: compoundStdinScripts, hasFdStartupEnv: state.hasFdStartupEnv };
  return inspectScripts(substitutions, subState) ?? (ambiguous ? { kind: "ambiguous" } : null);
}

export function detectCloudCliInvocation(command: string): CloudDetection {
  return inspectShellScript(command, { depth: 0, hasFdStartupEnv: false });
}
