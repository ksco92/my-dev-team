/**
 * Quote-aware POSIX sh / bash lexical tokenizer and substitution extractor.
 */

export type ArithMode = "arith" | "subshell" | "both";

export interface CommandSegment {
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

export const MAX_SHELL_PARSE_DEPTH = 8;

const COMMON_CMD_POS_KEYWORDS = ["!", "{", "if", "then", "else", "elif", "do", "while", "until"] as const;
export const SHELL_PREFIX_KEYWORDS: ReadonlySet<string> = new Set([...COMMON_CMD_POS_KEYWORDS, "coproc"]);
const CASE_CMD_POS_KEYWORDS: ReadonlySet<string> = new Set([...COMMON_CMD_POS_KEYWORDS, "time"]);
export const ENV_DECL_BUILTINS: ReadonlySet<string> = new Set(["export", "declare", "typeset", "readonly", "local"]);
const COMPOUND_CLOSERS: ReadonlySet<string> = new Set(["}", "fi", "done", "esac"]);

const ANSI_C_SIMPLE: Readonly<Record<string, string>> = {
  a: "\x07",
  b: "\b",
  e: "\x1b",
  E: "\x1b",
  f: "\f",
  n: "\n",
  r: "\r",
  t: "\t",
  v: "\v",
  "\\": "\\",
  "'": "'",
  '"': '"',
};

interface ParseContext {
  input: string;
  nestedDepth: number;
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

interface ScanState {
  arithMode: ArithMode;
  stopOnDepthZero: boolean;
  ctx: ParseContext;
  segments: CommandSegment[];
  compoundStdinScripts: string[];
  pendingHeredocs: PendingHeredoc[];
  tracker: CaseTracker;
  current: CommandSegment;
  lastWordEnd: number;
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
    if (cont > 0) {
      i += cont;
    } else if (input[i] === " " || input[i] === "\t") {
      i += 1;
    } else {
      break;
    }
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
    const code = ctrlChar.toUpperCase().charCodeAt(0) ^ 0x40;
    return { ch: String.fromCharCode(code), end: slashIdx + (dblSlash ? 4 : 3) };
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
  if (oct) {
    return { ch: String.fromCharCode(Number.parseInt(oct, 8) & 0xff), end: slashIdx + 1 + oct.length };
  }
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
    } else if (input[i] === "'") {
      return i + 1;
    } else {
      i += 1;
    }
  }
  if (ctx) ctx.ambiguous = true;
  return i;
}

export function stripLineContinuations(raw: string): string {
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

function scanBracketEnd(str: string, openIdx: number): number {
  let depth = 0;
  for (let i = openIdx; i < str.length; i += 1) {
    if (str[i] === "[") {
      depth += 1;
    } else if (str[i] === "]") {
      depth -= 1;
      if (depth === 0) return i + 1;
    }
  }
  return -1;
}

export function matchAssignPrefix(word: string): { name: string; eqEnd: number } | null {
  const m = /^[A-Za-z_][A-Za-z0-9_]*/.exec(word);
  if (!m) return null;
  let i = m[0].length;
  if (word[i] === "[") {
    const end = scanBracketEnd(word, i);
    if (end === -1) return null;
    i = end;
  }
  if (word[i] === "+") i += 1;
  if (word[i] !== "=") return null;
  return { name: m[0], eqEnd: i + 1 };
}

function trySkipVerbatimExpansion(i: number, inDouble: boolean, scratch: ParseContext): number {
  const { input } = scratch;
  const ch = input[i];
  if (ch === "$") {
    const next = nextNonContIdx(input, i + 1);
    if (input[next] === "(" || input[next] === "{") return stepDollar(i, inDouble, scratch).end;
  }
  if (ch === "`") return readBacktick(i, inDouble, scratch).end;
  return -1;
}

function unquoteDollarQuote(
  raw: string,
  next: number,
  heredocCtx?: ParseContext,
): { text: string; end: number; enteredDouble: boolean } {
  if (heredocCtx) heredocCtx.ambiguous = true;
  if (raw[next] === "'") {
    const dec = decodeAnsiCSegment(raw, next);
    return { text: dec.text, end: dec.end, enteredDouble: false };
  }
  return { text: heredocCtx ? "$" : "", end: next + 1, enteredDouble: true };
}

export function unquoteWord(raw: string, heredocCtx?: ParseContext): string {
  const scratch: ParseContext | undefined = heredocCtx
    ? undefined
    : { input: raw, nestedDepth: 0, depthExceeded: false, ambiguous: false };
  let out = "";
  let inDouble = false;
  let i = 0;
  while (i < raw.length) {
    const cont = lineContinuationLen(raw, i);
    if (cont > 0) {
      i += cont;
      continue;
    }
    if (scratch) {
      const expEnd = trySkipVerbatimExpansion(i, inDouble, scratch);
      if (expEnd >= 0) {
        out += raw.slice(i, expEnd);
        i = expEnd;
        continue;
      }
    }
    const ch = raw[i];
    if (inDouble) {
      if (ch === '"') {
        inDouble = false;
        i += 1;
      } else if (ch === "\\" && i + 1 < raw.length && '"\\$`'.includes(raw[i + 1])) {
        out += raw[i + 1];
        i += 2;
      } else {
        out += ch;
        i += 1;
      }
      continue;
    }
    if (ch === "'") {
      const end = skipSingleQuoted(raw, i);
      out += raw.slice(i + 1, end > i + 1 && raw[end - 1] === "'" ? end - 1 : end);
      i = end;
    } else if (ch === "$" && (raw[nextNonContIdx(raw, i + 1)] === "'" || raw[nextNonContIdx(raw, i + 1)] === '"')) {
      const dq = unquoteDollarQuote(raw, nextNonContIdx(raw, i + 1), heredocCtx);
      out += dq.text;
      if (dq.enteredDouble) inDouble = true;
      i = dq.end;
    } else if (ch === '"') {
      inDouble = true;
      i += 1;
    } else if (ch === "\\" && i + 1 < raw.length) {
      out += raw[i + 1];
      i += 2;
    } else {
      out += ch;
      i += 1;
    }
  }
  return out;
}

export function hasUnquotedBraceExpansion(raw: string): boolean {
  const scratch: ParseContext = { input: raw, nestedDepth: 0, depthExceeded: false, ambiguous: false };
  let inDouble = false;
  let braceDepth = 0;
  const hasExp: boolean[] = [];
  let i = 0;
  while (i < raw.length) {
    const step = stepQuotedOrSubst(i, inDouble, inDouble, scratch);
    if (step) {
      inDouble = step.inDouble;
      i = step.end;
      continue;
    }
    const ch = raw[i];
    if (ch === "'") {
      i = skipSingleQuoted(raw, i);
      continue;
    }
    if (ch === '"') {
      inDouble = true;
    } else if (ch === "{") {
      braceDepth += 1;
      hasExp.push(false);
    } else if (ch === "}" && braceDepth > 0) {
      braceDepth -= 1;
      if (hasExp.pop()) return true;
    } else if (braceDepth > 0 && (ch === "," || (ch === "." && raw[nextNonContIdx(raw, i + 1)] === "."))) {
      hasExp[braceDepth - 1] = true;
    }
    i += 1;
  }
  return false;
}

function readBacktick(openTickIdx: number, inDoubleQuote: boolean, ctx: ParseContext): { content: string; end: number } {
  const { input } = ctx;
  let content = "";
  let i = openTickIdx + 1;
  while (i < input.length) {
    const cont = lineContinuationLen(input, i);
    if (cont > 0) {
      i += cont;
      continue;
    }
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
  i: number,
  inDouble: boolean,
  dollarInDouble: boolean,
  ctx: ParseContext,
): { end: number; inDouble: boolean } | null {
  const { input } = ctx;
  const cont = lineContinuationLen(input, i);
  if (cont > 0) return { end: i + cont, inDouble };
  const ch = input[i];
  if (ch === "\\" && i + 1 < input.length) return { end: i + 2, inDouble };
  if (ch === "$") {
    const step = stepDollar(i, dollarInDouble, ctx);
    return { end: step.end, inDouble: inDouble || step.enteredDouble };
  }
  if (ch === "`") {
    const sub = readBacktick(i, dollarInDouble, ctx);
    ctx.substitutions?.push(sub.content);
    return { end: sub.end, inDouble };
  }
  if (inDouble) return { end: i + 1, inDouble: ch !== '"' };
  return null;
}

function skipArithExpr(secondOpenIdx: number, ctx: ParseContext): { closed: boolean; closeStart: number; end: number } {
  const { input } = ctx;
  let parenDepth = 0;
  let inDouble = false;
  let prevNonCont = "";
  let i = secondOpenIdx + 1;
  while (i < input.length) {
    const cont = lineContinuationLen(input, i);
    if (cont > 0) {
      i += cont;
      continue;
    }
    const step = stepQuotedOrSubst(i, inDouble, inDouble, ctx);
    if (step) {
      inDouble = step.inDouble;
      prevNonCont = "";
      i = step.end;
      continue;
    }
    const ch = input[i];
    if (ch === "#" && !/[0-9A-Za-z_]/.test(prevNonCont)) {
      return { closed: false, closeStart: i, end: i };
    }
    prevNonCont = ch;
    if (ch === "'") {
      ctx.ambiguous = true;
      i += 1;
    } else if (ch === '"') {
      inDouble = true;
      i += 1;
    } else if (ch === "(") {
      parenDepth += 1;
      i += 1;
    } else if (ch === ")") {
      if (parenDepth > 0) {
        parenDepth -= 1;
        i += 1;
        continue;
      }
      const next = nextNonContIdx(input, i + 1);
      if (input[next] === ")") return { closed: true, closeStart: i, end: next + 1 };
      return { closed: false, closeStart: i, end: i };
    } else {
      i += 1;
    }
  }
  ctx.ambiguous = true;
  return { closed: false, closeStart: i, end: i };
}

function trySkipArithCompound(openParenIdx: number, ctx: ParseContext, captureInner = false): number {
  const next = nextNonContIdx(ctx.input, openParenIdx + 1);
  if (ctx.input[next] !== "(") return -1;
  const scratch: ParseContext = {
    input: ctx.input,
    nestedDepth: ctx.nestedDepth,
    substitutions: ctx.substitutions ? [] : undefined,
    depthExceeded: false,
    ambiguous: false,
  };
  const arith = skipArithExpr(next, scratch);
  if (arith.closed || arith.end >= ctx.input.length) {
    if (scratch.substitutions && ctx.substitutions) ctx.substitutions.push(...scratch.substitutions);
    if (scratch.depthExceeded) ctx.depthExceeded = true;
    if (scratch.ambiguous) ctx.ambiguous = true;
  }
  if (!arith.closed) return -1;
  if (captureInner) ctx.substitutions?.push(ctx.input.slice(next + 1, arith.closeStart));
  return arith.end;
}

function stepDollar(dollarIdx: number, inDouble: boolean, ctx: ParseContext): { end: number; enteredDouble: boolean } {
  const { input } = ctx;
  const next = nextNonContIdx(input, dollarIdx + 1);
  if (input[next] === "#") return { end: next + 1, enteredDouble: false };
  if (input[next] === "(" || input[next] === "{") {
    if (ctx.nestedDepth >= MAX_SHELL_PARSE_DEPTH) {
      ctx.depthExceeded = true;
      return { end: input.length, enteredDouble: false };
    }
    ctx.nestedDepth += 1;
    let end: number;
    if (input[next] === "(") {
      const arithEnd = trySkipArithCompound(next, ctx);
      if (arithEnd >= 0) {
        end = arithEnd;
      } else {
        const sub = readCommandSubst(next, ctx);
        ctx.substitutions?.push(sub.content);
        end = sub.end;
      }
    } else {
      end = skipParamExpansion(next, inDouble, ctx);
    }
    ctx.nestedDepth -= 1;
    return { end, enteredDouble: false };
  }
  if (!inDouble && input[next] === "'") return { end: skipAnsiCSingleQuoted(input, next, ctx), enteredDouble: false };
  if (!inDouble && input[next] === '"') return { end: next + 1, enteredDouble: true };
  return { end: dollarIdx + 1, enteredDouble: false };
}

function skipParamExpansion(openBraceIdx: number, outerDouble: boolean, ctx: ParseContext): number {
  const { input } = ctx;
  let inDouble = false;
  let inSingle = false;
  let i = openBraceIdx + 1;
  while (i < input.length) {
    const step = stepQuotedOrSubst(i, inDouble, outerDouble || inDouble, ctx);
    if (step) {
      inDouble = step.inDouble;
      i = step.end;
      continue;
    }
    const ch = input[i];
    if (ch === "'") {
      if (outerDouble) {
        inSingle = !inSingle;
        i += 1;
      } else {
        i = skipSingleQuoted(input, i, ctx);
      }
    } else if (ch === '"') {
      if (outerDouble && inSingle) ctx.ambiguous = true;
      inDouble = true;
      i += 1;
    } else if (ch === "}") {
      if (outerDouble && inSingle) ctx.ambiguous = true;
      return i + 1;
    } else {
      i += 1;
    }
  }
  ctx.ambiguous = true;
  return i;
}

function queueHeredoc(afterOpIdx: number, stripTabs: boolean, targetScripts: string[], st: ScanState): number {
  const { ctx } = st;
  const i = skipHorizontalSpace(ctx.input, afterOpIdx);
  const delimCtx: ParseContext = { input: ctx.input, nestedDepth: ctx.nestedDepth, depthExceeded: false, ambiguous: false };
  const delimWord = readShellWord(i, delimCtx);
  if (delimCtx.ambiguous) ctx.ambiguous = true;
  if (delimWord.raw.length > 0) {
    const cleanRaw = stripLineContinuations(delimWord.raw);
    const delimiter = unquoteWord(cleanRaw, ctx);
    st.pendingHeredocs.push({ delimiter, quoted: /['"\\]/.test(cleanRaw), stripTabs, targetScripts });
  }
  return delimWord.end;
}

function isInCasePattern(t: CaseTracker): boolean {
  const top = t.caseStack[t.caseStack.length - 1];
  return Boolean(top && top.depth === t.depth && (top.stage === "pattern-start" || top.stage === "pattern-alt"));
}

function isMidCaseHeader(t: CaseTracker): boolean {
  const top = t.caseStack[t.caseStack.length - 1];
  return Boolean(top && top.depth === t.depth && top.stage !== "body");
}

function advanceCaseWord(t: CaseTracker, word: string): void {
  if (t.expectFuncName) {
    t.expectFuncName = false;
    t.inCmdPos = true;
    return;
  }
  const top = t.caseStack[t.caseStack.length - 1];
  const inPat = isInCasePattern(t);
  if (top && top.depth === t.depth && top.stage === "word") {
    top.stage = "in";
    t.inCmdPos = false;
    return;
  }
  if (top && top.depth === t.depth && top.stage === "in") {
    if (word === "in") top.stage = "pattern-start";
    else t.caseStack.pop();
    t.inCmdPos = false;
    return;
  }
  if (t.inCmdPos && !inPat && word === "{") return;
  if (t.inCmdPos && !inPat && word === "function") {
    t.expectFuncName = true;
    t.inCmdPos = false;
    return;
  }
  if (t.inCmdPos && !inPat && word === "case") {
    t.caseStack.push({ depth: t.depth, stage: "word" });
    t.inCmdPos = false;
    return;
  }
  if (top && top.depth === t.depth && word === "esac" && (top.stage === "pattern-start" || (top.stage === "body" && t.inCmdPos))) {
    t.caseStack.pop();
    t.inCmdPos = false;
    return;
  }
  if (t.inCmdPos && CASE_CMD_POS_KEYWORDS.has(word)) return;
  t.inCmdPos = false;
}

function stepCaseOperator(
  input: string,
  i: number,
  t: CaseTracker,
): { end: number; flush: boolean; handled: boolean } {
  const ch = input[i];
  const top = t.caseStack[t.caseStack.length - 1];
  const inPat = isInCasePattern(t);
  if (ch === "|" && inPat && top) {
    top.stage = "pattern-alt";
    t.inCmdPos = false;
    return { end: i + 1, flush: false, handled: true };
  }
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
  if (ch === ")" && inPat && top) {
    top.stage = "body";
    t.inCmdPos = true;
    return { end: i + 1, flush: true, handled: true };
  }
  return { end: i, flush: false, handled: false };
}

function readCommandSubst(openParenIdx: number, outerCtx: ParseContext): { content: string; end: number } {
  const innerCtx: ParseContext = {
    input: outerCtx.input,
    nestedDepth: outerCtx.nestedDepth,
    depthExceeded: false,
    ambiguous: false,
  };
  const res = scanShell(innerCtx, "arith", openParenIdx + 1, true);
  if (innerCtx.depthExceeded) outerCtx.depthExceeded = true;
  if (innerCtx.ambiguous) outerCtx.ambiguous = true;
  return { content: outerCtx.input.slice(openParenIdx + 1, res.closed ? res.end - 1 : res.end), end: res.end };
}

function scanShellSubscript(openBracketIdx: number, ctx: ParseContext): number {
  const { input } = ctx;
  let depth = 0;
  let inDouble = false;
  let i = openBracketIdx;
  while (i < input.length) {
    const step = stepQuotedOrSubst(i, inDouble, inDouble, ctx);
    if (step) {
      inDouble = step.inDouble;
      i = step.end;
      continue;
    }
    const ch = input[i];
    if (ch === "'") {
      i = skipSingleQuoted(input, i, ctx);
      continue;
    }
    if (ch === '"') {
      inDouble = true;
    } else if (ch === "[") {
      depth += 1;
    } else if (ch === "]") {
      depth -= 1;
      if (depth === 0) return i + 1;
    }
    i += 1;
  }
  ctx.ambiguous = true;
  return i;
}

function readShellWord(start: number, ctx: ParseContext): { raw: string; end: number } {
  const { input } = ctx;
  let inDouble = false;
  let i = start;
  while (i < input.length) {
    const step = stepQuotedOrSubst(i, inDouble, inDouble, ctx);
    if (step) {
      inDouble = step.inDouble;
      i = step.end;
      continue;
    }
    const ch = input[i];
    if ((ch === "<" || ch === ">") && input[i + 1] === "(") {
      if (ctx.nestedDepth >= MAX_SHELL_PARSE_DEPTH) {
        ctx.depthExceeded = true;
        return { raw: input.slice(start, input.length), end: input.length };
      }
      ctx.nestedDepth += 1;
      const sub = readCommandSubst(i + 1, ctx);
      ctx.nestedDepth -= 1;
      ctx.substitutions?.push(sub.content);
      i = sub.end;
    } else if (ch === "'") {
      i = skipSingleQuoted(input, i, ctx);
    } else if (ch === '"') {
      inDouble = true;
      i += 1;
    } else if (ch === "[" && /^[A-Za-z_][A-Za-z0-9_]*$/.test(stripLineContinuations(input.slice(start, i)))) {
      i = scanShellSubscript(i, ctx);
    } else if (/[ \t\n;|&()<>]/.test(ch)) {
      break;
    } else {
      i += 1;
    }
  }
  if (inDouble) ctx.ambiguous = true;
  return { raw: input.slice(start, i), end: i };
}

function scanArrayLiteral(openParenIdx: number, ctx: ParseContext): { elements: string[]; end: number } {
  const { input } = ctx;
  const elements: string[] = [];
  let i = openParenIdx + 1;
  while (i < input.length) {
    i = skipHorizontalSpace(input, i);
    if (i >= input.length) break;
    const ch = input[i];
    if (ch === "\n") {
      i += 1;
      continue;
    }
    if (ch === "#") {
      const nl = input.indexOf("\n", i);
      i = nl === -1 ? input.length : nl;
      continue;
    }
    if (ch === ")") return { elements, end: i + 1 };
    const word = readShellWord(i, ctx);
    if (word.raw) elements.push(word.raw);
    if (word.end <= i) {
      ctx.ambiguous = true;
      i += 1;
    } else {
      i = word.end;
    }
  }
  ctx.ambiguous = true;
  return { elements, end: i };
}

function stripArrayElementSubscript(el: string): string {
  if (el[0] !== "[") return el;
  const end = scanBracketEnd(el, 0);
  if (end === -1) return el;
  const eq = el[end] === "+" && el[end + 1] === "=" ? end + 2 : el[end] === "=" ? end + 1 : -1;
  return eq === -1 ? el : el.slice(eq);
}

export function parseArrayLiteralElements(rawParens: string): string[] {
  const ctx: ParseContext = { input: rawParens, nestedDepth: 0, depthExceeded: false, ambiguous: false };
  return scanArrayLiteral(0, ctx).elements.map((el) => unquoteWord(stripArrayElementSubscript(el)));
}

function isArrayAssignTarget(i: number, st: ScanState): boolean {
  const { words } = st.current;
  if (words.length === 0 || st.lastWordEnd !== i) return false;
  const last = stripLineContinuations(words[words.length - 1]);
  if (!/^[A-Za-z_][A-Za-z0-9_]*\+?=/.test(last) || !last.endsWith("=")) return false;
  let seenDecl = false;
  for (let k = 0; k < words.length - 1; k += 1) {
    if (seenDecl) continue;
    const clean = stripLineContinuations(words[k]);
    const w = unquoteWord(words[k]);
    if (matchAssignPrefix(w) || SHELL_PREFIX_KEYWORDS.has(clean)) continue;
    if (ENV_DECL_BUILTINS.has(w)) {
      seenDecl = true;
      continue;
    }
    return false;
  }
  return true;
}

function processUnquotedHeredoc(body: string, parentCtx: ParseContext): string {
  const bodyCtx: ParseContext = {
    input: body,
    nestedDepth: 0,
    substitutions: parentCtx.substitutions,
    depthExceeded: false,
    ambiguous: false,
  };
  let out = "";
  let i = 0;
  while (i < body.length) {
    const cont = lineContinuationLen(body, i);
    if (cont > 0) {
      i += cont;
      continue;
    }
    const ch = body[i];
    if (ch === "\\" && i + 1 < body.length && "$`\\".includes(body[i + 1])) {
      out += body[i + 1];
      i += 2;
    } else if (ch === "$") {
      const end = stepDollar(i, true, bodyCtx).end;
      out += body.slice(i, end);
      i = end;
    } else if (ch === "`") {
      const sub = readBacktick(i, false, bodyCtx);
      bodyCtx.substitutions?.push(sub.content);
      out += body.slice(i, sub.end);
      i = sub.end;
    } else {
      out += ch;
      i += 1;
    }
  }
  if (bodyCtx.depthExceeded) parentCtx.depthExceeded = true;
  if (bodyCtx.ambiguous) parentCtx.ambiguous = true;
  return out;
}

export function extractSubstitutions(text: string): { substitutions: string[]; depthExceeded: boolean; ambiguous: boolean } {
  const ctx: ParseContext = { input: text, nestedDepth: 0, substitutions: [], depthExceeded: false, ambiguous: false };
  processUnquotedHeredoc(text, ctx);
  return { substitutions: ctx.substitutions!, depthExceeded: ctx.depthExceeded, ambiguous: ctx.ambiguous };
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
      if (candidate === hd.delimiter) {
        closed = true;
        break;
      }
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

function consumeRedirection(afterOpIdx: number, op: string, st: ScanState): number {
  const { input } = st.ctx;
  const isCompound =
    st.current.words.length === 0 || COMPOUND_CLOSERS.has(stripLineContinuations(st.current.words[0]));
  const targetScripts = isCompound ? st.compoundStdinScripts : st.current.stdinScripts;
  if (op === "<<" || op === "<<-") {
    return queueHeredoc(afterOpIdx, op.endsWith("-"), targetScripts, st);
  }
  const i = skipHorizontalSpace(input, afterOpIdx);
  if (i >= input.length || /[ \t\n;|&()]/.test(input[i])) return i;
  const target = readShellWord(i, st.ctx);
  if (op === "<<<" && target.raw) targetScripts.push(unquoteWord(target.raw));
  return target.end;
}

function flushSegment(st: ScanState): void {
  if (st.current.words.length > 0) st.segments.push(st.current);
  st.current = { words: [], stdinScripts: [] };
  st.lastWordEnd = -1;
}

function flushCommand(st: ScanState): void {
  flushSegment(st);
  st.tracker.inCmdPos = true;
  st.tracker.expectFuncName = false;
}

function stepShellOperator(i: number, st: ScanState, wasEmptyParen: boolean): number | null {
  const { tracker, ctx } = st;
  const { input } = ctx;
  const ch = input[i];
  if (ch === "\n") {
    flushCommand(st);
    let next = i + 1;
    if (st.pendingHeredocs.length > 0) {
      next = consumeHeredocs(next, st.pendingHeredocs, ctx);
      st.pendingHeredocs.length = 0;
    }
    return next;
  }
  const two = input.slice(i, i + 2);
  if (two === "&&" || two === "||" || two === "|&") {
    if (isMidCaseHeader(tracker)) ctx.ambiguous = true;
    flushCommand(st);
    return i + 2;
  }
  const caseStep = stepCaseOperator(input, i, tracker);
  if (caseStep.handled) {
    if (caseStep.flush) flushSegment(st);
    return caseStep.end;
  }
  if (ch === "(" && isArrayAssignTarget(i, st)) {
    const arr = scanArrayLiteral(i, ctx);
    st.current.words[st.current.words.length - 1] += input.slice(i, arr.end);
    st.lastWordEnd = arr.end;
    return arr.end;
  }
  const arithEnd =
    ch === "(" && st.arithMode !== "subshell" ? trySkipArithCompound(i, ctx, st.arithMode === "both") : -1;
  if (arithEnd >= 0) {
    flushSegment(st);
    tracker.inCmdPos = false;
    return arithEnd;
  }
  const redir = matchRedirOp(input, i);
  if (redir) return consumeRedirection(redir.end, redir.op, st);
  if (ch === ";" || ch === "|" || ch === "&") {
    if (isMidCaseHeader(tracker)) ctx.ambiguous = true;
    flushCommand(st);
    return i + 1;
  }
  if (ch === "(" || ch === ")") {
    flushSegment(st);
    tracker.depth =
      ch === "(" ? tracker.depth + 1 : st.stopOnDepthZero ? tracker.depth - 1 : Math.max(0, tracker.depth - 1);
    tracker.inCmdPos = ch === "(" ? true : wasEmptyParen;
    tracker.emptyParen = ch === "(";
    return i + 1;
  }
  return null;
}

function skipDoubleBracketExpr(startIdx: number, ctx: ParseContext): number {
  const { input } = ctx;
  let inDouble = false;
  let word = "";
  let wordQuoted = false;
  let i = startIdx;
  while (i < input.length) {
    const step = stepQuotedOrSubst(i, inDouble, inDouble, ctx);
    if (step) {
      inDouble = step.inDouble;
      if (lineContinuationLen(input, i) === 0) wordQuoted = true;
      i = step.end;
      continue;
    }
    const ch = input[i];
    if (ch === "'") {
      wordQuoted = true;
      i = skipSingleQuoted(input, i, ctx);
      continue;
    }
    if (ch === '"') {
      inDouble = true;
      wordQuoted = true;
      i += 1;
      continue;
    }
    if (/[ \t\n;|&()<>]/.test(ch)) {
      if (!wordQuoted && word === "]]") return i;
      word = "";
      wordQuoted = false;
      i += 1;
      continue;
    }
    if (ch === "#" && !word && !wordQuoted) {
      const nl = input.indexOf("\n", i);
      i = nl === -1 ? input.length : nl;
      continue;
    }
    word += ch;
    i += 1;
  }
  if (!inDouble && !wordQuoted && word === "]]") return i;
  ctx.ambiguous = true;
  return i;
}

function createScanState(ctx: ParseContext, arithMode: ArithMode, stopOnDepthZero: boolean): ScanState {
  return {
    arithMode,
    stopOnDepthZero,
    ctx,
    segments: [],
    compoundStdinScripts: [],
    pendingHeredocs: [],
    tracker: {
      depth: stopOnDepthZero ? 1 : 0,
      inCmdPos: true,
      expectFuncName: false,
      emptyParen: false,
      caseStack: [],
    },
    current: { words: [], stdinScripts: [] },
    lastWordEnd: -1,
  };
}

function scanShell(
  ctx: ParseContext,
  arithMode: ArithMode,
  startIdx: number,
  stopOnDepthZero: boolean,
): TokenizedShell & { end: number; closed: boolean } {
  const { input } = ctx;
  const st = createScanState(ctx, arithMode, stopOnDepthZero);
  let i = startIdx;
  while (i < input.length && (!stopOnDepthZero || st.tracker.depth > 0)) {
    i = skipHorizontalSpace(input, i);
    if (i >= input.length) break;
    if (input[i] === "#") {
      const nl = input.indexOf("\n", i);
      i = nl === -1 ? input.length : nl;
      continue;
    }
    const wasEmptyParen = st.tracker.emptyParen;
    st.tracker.emptyParen = false;
    const opEnd = stepShellOperator(i, st, wasEmptyParen);
    if (opEnd !== null) {
      i = opEnd;
      continue;
    }
    const word = readShellWord(i, ctx);
    if (word.raw) {
      const clean = stripLineContinuations(word.raw);
      const unquotedKw = /['"\\$`]/.test(clean) ? "" : clean;
      const inPat = isInCasePattern(st.tracker);
      if (st.tracker.inCmdPos && !inPat && unquotedKw === "[[") {
        st.tracker.inCmdPos = false;
        i = skipDoubleBracketExpr(word.end, ctx);
        continue;
      }
      if (!inPat) {
        st.current.words.push(word.raw);
        st.lastWordEnd = word.end;
      }
      advanceCaseWord(st.tracker, unquotedKw);
    }
    i = word.end > i ? word.end : i + 1;
  }
  flushSegment(st);
  if (st.tracker.depth > 0 || st.tracker.caseStack.length > 0 || st.pendingHeredocs.length > 0) {
    ctx.ambiguous = true;
  }
  return {
    segments: st.segments,
    substitutions: ctx.substitutions ?? [],
    compoundStdinScripts: st.compoundStdinScripts,
    depthExceeded: ctx.depthExceeded,
    ambiguous: ctx.ambiguous,
    end: i,
    closed: st.tracker.depth === 0,
  };
}

export function tokenizeShell(input: string, arithMode: ArithMode): TokenizedShell {
  const ctx: ParseContext = { input, nestedDepth: 0, substitutions: [], depthExceeded: false, ambiguous: false };
  return scanShell(ctx, arithMode, 0, false);
}
