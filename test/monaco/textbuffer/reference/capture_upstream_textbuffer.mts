/**
 * Captures real Upstream (VS Code HEAD / Monaco) piece-tree runtime output as a
 * frozen reference for the Dart port.
 *
 * Usage (from the repo root):
 *   /path/to/monaco-editor/node_modules/.bin/tsx \
 *     test/monaco/textbuffer/reference/capture_upstream_textbuffer.mts
 *
 * Optional env:
 *   UPSTREAM_VSCODE=/path/to/vscode       (default: $HOME/Documents/Code/Html/vscode)
 *   UPSTREAM_MONACO=/path/to/monaco-editor (only used for the tsx binary)
 *
 * The script:
 *  1. Parses deterministic edit sequences out of the Upstream test file
 *     src/vs/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts.
 *  2. Replays them against the VS Code HEAD `PieceTreeTextBuffer` source (via tsx),
 *     recording the exact runtime output (raw content, line starts, ranges, ...).
 *  3. Runs the custom Upstream cases (buffer api, snapshots, chunk search) directly
 *     against the same runtime.
 *  4. Writes `upstream_piece_tree_reference.json` next to this script.
 *
 * No expectation in the Dart test comes from the Dart implementation: every
 * expected value in the reference JSON is produced by Upstream code.
 */
import * as fs from 'node:fs';
import * as path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const VSCODE = process.env.UPSTREAM_VSCODE ?? path.join(process.env.HOME ?? '', 'Documents/Code/Html/vscode');
const MODEL_DIR = path.join(VSCODE, 'src/vs/editor/common/model');
const TEST_FILE = path.join(VSCODE, 'src/vs/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts');

const { PieceTreeBase } = await import(path.join(MODEL_DIR, 'pieceTreeTextBuffer/pieceTreeBase.ts'));
const { PieceTreeTextBufferBuilder } = await import(path.join(MODEL_DIR, 'pieceTreeTextBuffer/pieceTreeTextBufferBuilder.ts'));
const { Position } = await import(path.join(VSCODE, 'src/vs/editor/common/core/position.ts'));
const { Range } = await import(path.join(VSCODE, 'src/vs/editor/common/core/range.ts'));
const { DefaultEndOfLine, EndOfLinePreference, SearchData, ValidAnnotatedEditOperation } = await import(path.join(MODEL_DIR, '../model.ts'));
const { WordCharacterClassifier } = await import(path.join(VSCODE, 'src/vs/editor/common/core/wordCharacterClassifier.ts'));

// ---------------------------------------------------------------------------
// Upstream test file parsing
// ---------------------------------------------------------------------------

const testSrc = fs.readFileSync(TEST_FILE, 'utf8');

function decodeLiteral(lit: string): string {
  // eslint-disable-next-line no-new-func
  return new Function(`return ${lit};`)();
}

/** Finds the `}` that closes the first `{` at/after `from`, skipping strings/comments. */
function matchingBrace(src: string, from: number): number {
  let i = src.indexOf('{', from);
  if (i < 0) return -1;
  let depth = 0;
  while (i < src.length) {
    const c = src[i];
    if (c === "'" || c === '"' || c === '`') {
      const quote = c;
      i++;
      while (i < src.length) {
        if (src[i] === '\\') { i += 2; continue; }
        if (src[i] === quote) { i++; break; }
        i++;
      }
      continue;
    }
    if (c === '/' && src[i + 1] === '/') {
      i = src.indexOf('\n', i);
      if (i < 0) break;
      continue;
    }
    if (c === '/' && src[i + 1] === '*') {
      i = src.indexOf('*/', i + 2);
      if (i < 0) break;
      i += 2;
      continue;
    }
    if (c === '{') depth++;
    if (c === '}') {
      depth--;
      if (depth === 0) return i;
    }
    i++;
  }
  return -1;
}

function matchingParen(src: string, from: number): number {
  let i = src.indexOf('(', from);
  if (i < 0) return -1;
  let depth = 0;
  while (i < src.length) {
    const c = src[i];
    if (c === "'" || c === '"' || c === '`') {
      const quote = c;
      i++;
      while (i < src.length) {
        if (src[i] === '\\') { i += 2; continue; }
        if (src[i] === quote) { i++; break; }
        i++;
      }
      continue;
    }
    if (c === '(') depth++;
    if (c === ')') {
      depth--;
      if (depth === 0) return i;
    }
    i++;
  }
  return -1;
}

interface ParsedTest {
  suite: string;
  name: string;
  chunks: string[] | null;
  normalize: boolean;
  ops: { kind: 'insert' | 'delete'; offset: number; text?: string; length?: number }[];
  block: string;
}

function parseTests(): ParsedTest[] {
  const tests: ParsedTest[] = [];
  const suiteRe = /^[ \t]*suite\('((?:[^'\\]|\\.)*)'/gm;
  const suites: { name: string; index: number }[] = [];
  let m: RegExpExecArray | null;
  while ((m = suiteRe.exec(testSrc))) {
    suites.push({ name: decodeLiteral(`'${m[1]}'`), index: m.index });
  }
  const testRe = /^[ \t]*test\('((?:[^'\\]|\\.)*)'/gm;
  while ((m = testRe.exec(testSrc))) {
    const name = decodeLiteral(`'${m[1]}'`);
    const brace = testSrc.indexOf('{', m.index);
    if (brace < 0) continue;
    const end = matchingBrace(testSrc, brace);
    if (end < 0) continue;
    const block = testSrc.slice(m.index, end + 1);
    let suite = '';
    for (const s of suites) {
      if (s.index <= m.index) suite = s.name;
    }
    tests.push({ suite, name, chunks: null, normalize: true, ops: [], block });
  }
  return tests;
}

const SKIP_SUITES = new Set(['snapshot', 'chunk based search']);
const SKIP_TESTS = new Set([
  'random insert delete', 'random chunks', 'random chunks 2', 'random insert/delete \\r bug 4s_skip',
]);

function extractScenario(t: ParsedTest): ParsedTest | null {
  if (SKIP_SUITES.has(t.suite)) return null;
  if (/Math\.random|randomStr\(/.test(t.block)) return null;
  if (/this\.timeout/.test(t.block)) return null;
  const cbIndex = t.block.indexOf('createTextBuffer(');
  if (cbIndex < 0) return null;
  const argEnd = matchingParen(t.block, cbIndex + 'createTextBuffer'.length);
  if (argEnd < 0) return null;
  const argSrc = t.block.slice(cbIndex + 'createTextBuffer('.length, argEnd);
  const firstBracket = argSrc.indexOf('[');
  if (firstBracket < 0) return null;
  // find the closing ] of the chunk array
  let depth = 0, close = -1;
  for (let i = firstBracket; i < argSrc.length; i++) {
    if (argSrc[i] === '[') depth++;
    else if (argSrc[i] === ']') { depth--; if (depth === 0) { close = i; break; } }
  }
  if (close < 0) return null;
  const arrSrc = argSrc.slice(firstBracket, close + 1);
  let chunks: string[];
  try {
    // `createTextBuffer([str], ...)` occurs with `str = ''`; feed it a default.
    chunks = new Function('str', `return ${arrSrc};`)('');
  } catch {
    return null;
  }
  if (!Array.isArray(chunks) || chunks.some((c) => typeof c !== 'string')) return null;
  const rest = argSrc.slice(close + 1);
  const normalize = !/\bfalse\b/.test(rest);

  const ops: ParsedTest['ops'] = [];
  const opRe = /\b(?:pieceTable|pt)\.(insert|delete)\((\d+),\s*('(?:[^'\\]|\\.)*'|\d+)\)/g;
  let om: RegExpExecArray | null;
  while ((om = opRe.exec(t.block))) {
    if (om[1] === 'insert') {
      let text: string;
      try { text = decodeLiteral(om[3]); } catch { return null; }
      ops.push({ kind: 'insert', offset: Number(om[2]), text });
    } else {
      ops.push({ kind: 'delete', offset: Number(om[2]), length: Number(om[3]) });
    }
  }
  return { ...t, chunks, normalize, ops };
}

// ---------------------------------------------------------------------------
// Upstream runtime driving
// ---------------------------------------------------------------------------

function createTextBuffer(chunks: string[], normalize: boolean): PieceTreeTextBuffer {
  const builder = new PieceTreeTextBufferBuilder();
  for (const chunk of chunks) builder.acceptChunk(chunk);
  const factory = builder.finish(normalize);
  return factory.create(DefaultEndOfLine.LF).textBuffer;
}

function trimLineFeed(text: string): string {
  if (text.length === 0) return text;
  if (text.length === 1) {
    if (text.charCodeAt(0) === 10 || text.charCodeAt(0) === 13) return '';
    return text;
  }
  if (text.charCodeAt(text.length - 1) === 10) {
    if (text.charCodeAt(text.length - 2) === 13) return text.slice(0, -2);
    return text.slice(0, -1);
  }
  if (text.charCodeAt(text.length - 1) === 13) return text.slice(0, -1);
  return text;
}

function posArr(p: { lineNumber: number; column: number }): [number, number] {
  return [p.lineNumber, p.column];
}

function computeLineStarts(raw: string): number[] {
  const lineStarts = [0];
  const re = /\r\n|\r|\n/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(raw))) {
    lineStarts.push(m.index + m[0].length);
    if (m.index + m[0].length === raw.length) break;
  }
  return lineStarts;
}

function captureState(tree: PieceTreeBase, buffer: PieceTreeTextBuffer, rawOverride?: string) {
  const raw = rawOverride ?? tree.getLinesRawContent();
  const lineCount = tree.getLineCount();
  const lines = tree.getLinesContent();
  const lineStarts = computeLineStarts(raw);
  const rawLines: string[] = [];
  for (let line = 1; line <= lineCount; line++) rawLines.push(tree.getLineRawContent(line));

  const lineRanges: unknown[] = [];
  for (let i = 0; i < lineStarts.length; i++) {
    const line = i + 1;
    const len = lines[i].length;
    const range = new Range(line, 1, line, len + (i === lines.length - 1 ? 1 : 2));
    const value = tree.getValueInRange(range);
    const length = buffer.getValueLengthInRange(range);
    const characterCount = buffer.getCharacterCountInRange(range);
    lineRanges.push({
      range: [range.startLineNumber, range.startColumn, range.endLineNumber, range.endColumn],
      value,
      trimmed: trimLineFeed(value),
      length,
      characterCount,
      expectedLine: lines[i],
    });
  }

  const starts = lineStarts.map((offset, i) => {
    const p = tree.getPositionAt(offset);
    return { offset, position: posArr(p), offsetAt: tree.getOffsetAt(i + 1, 1) };
  });
  const preStarts = lineStarts.slice(1).map((offset) => {
    const p = tree.getPositionAt(offset - 1);
    return { offset: offset - 1, position: posArr(p), offsetBack: tree.getOffsetAt(p.lineNumber, p.column) };
  });

  let allOffsets: unknown = null;
  if (raw.length <= 400) {
    allOffsets = [];
    for (let offset = 0; offset <= raw.length; offset++) {
      const p = tree.getPositionAt(offset);
      (allOffsets as unknown[]).push({
        offset,
        position: posArr(p),
        offsetBack: tree.getOffsetAt(p.lineNumber, p.column),
      });
    }
  }

  return {
    raw,
    lineCount,
    lines,
    rawLines,
    eol: tree.getEOL(),
    length: tree.getLength(),
    mightContainRTL: buffer.mightContainRTL(),
    mightContainNonBasicASCII: buffer.mightContainNonBasicASCII(),
    mightContainUnusualLineTerminators: buffer.mightContainUnusualLineTerminators(),
    lineRanges,
    lineStarts: starts,
    preStarts,
    allOffsets,
  };
}

// ---------------------------------------------------------------------------
// Build reference
// ---------------------------------------------------------------------------

const parsed = parseTests();
const scenarios: unknown[] = [];
for (const t of parsed) {
  const s = extractScenario(t);
  if (!s) continue;
  const extra: Record<string, unknown> = {};
  // Extra ranges explicitly queried by the Upstream test (get text in range suite).
  if (t.name === 'getContentInRange') {
    extra.extraRanges = [[1, 1, 1, 3], [2, 1, 2, 3], [3, 1, 3, 3], [4, 1, 4, 4], [5, 1, 5, 3], [6, 1, 6, 3]];
  }
  if (t.name === 'random test value in range exception') {
    extra.extraRanges = [[1, 1, 1, 1]];
  }
  const chunks = s.chunks!;
  const buffer = createTextBuffer(chunks, s.normalize);
  const tree = buffer.getPieceTree();
  const initial = captureState(tree, buffer);
  const stepStates: unknown[] = [];
  for (const op of s.ops) {
    if (op.kind === 'insert') tree.insert(op.offset, op.text!);
    else tree.delete(op.offset, op.length!);
    stepStates.push({
      op,
      raw: tree.getLinesRawContent(),
      lineCount: tree.getLineCount(),
      rawLines: Array.from({ length: tree.getLineCount() }, (_, i) => tree.getLineRawContent(i + 1)),
    });
  }
  const final = captureState(tree, buffer);
  if (extra.extraRanges) {
    extra.rangeValues = (extra.extraRanges as number[][]).map(([sl, sc, el, ec]) => {
      const r = new Range(sl, sc, el, ec);
      return {
        range: [sl, sc, el, ec],
        value: tree.getValueInRange(r),
        length: buffer.getValueLengthInRange(r),
        characterCount: buffer.getCharacterCountInRange(r),
      };
    });
  }
  scenarios.push({
    suite: s.suite,
    name: s.name,
    chunks,
    normalize: s.normalize,
    ops: s.ops,
    initial,
    steps: stepStates,
    final,
    ...extra,
  });
}

// --- buffer api: equal -----------------------------------------------------
const equalCases: unknown[] = [];
{
  const mk = (chunks: string[], normalize = true) => createTextBuffer(chunks, normalize).getPieceTree();
  const a = mk(['abc']), b = mk(['ab', 'c']), c = mk(['abd']), d = mk(['abcd']);
  const e = mk(['ab', 'cd', 'e']), f = mk(['ab', 'c', 'de']);
  const g = mk(['']), h = mk(['']), i = mk(['a']);
  equalCases.push(
    { name: 'equal', pairs: [
      { left: ['abc'], right: ['ab', 'c'], expected: a.equal(b) },
      { left: ['abc'], right: ['abd'], expected: a.equal(c) },
      { left: ['abc'], right: ['abcd'], expected: a.equal(d) },
      { left: ['ab', 'cd', 'e'], right: ['ab', 'c', 'de'], expected: e.equal(f) },
      { left: [''], right: [''], expected: g.equal(h) },
      { left: ['a'], right: [''], expected: i.equal(mk([''])) },
    ] },
  );
}

// --- buffer api: getLineCharCode / getNearestChunk -------------------------
const charCodeCases: unknown[] = [];
{
  const probe = (chunks: string[], queries: [number, number][]) => {
    const tree = createTextBuffer(chunks, true).getPieceTree();
    return queries.map(([line, index]) => knowValue(tree.getLineCharCode(line, index)));
  };
  function knowValue(v: number) { return v; }
  charCodeCases.push({
    name: 'issue #45735',
    chunks: ['LINE1\nline2'],
    queries: [[1, 0], [1, 1], [1, 2], [1, 3], [1, 4], [1, 5], [2, 0], [2, 1], [2, 2], [2, 3], [2, 4]],
    expected: probe(['LINE1\nline2'], [[1, 0], [1, 1], [1, 2], [1, 3], [1, 4], [1, 5], [2, 0], [2, 1], [2, 2], [2, 3], [2, 4]]),
  });
  charCodeCases.push({
    name: 'issue #47733',
    chunks: ['', 'LINE1\n', 'line2'],
    queries: [[1, 0], [1, 1], [1, 2], [1, 3], [1, 4], [1, 5], [2, 0], [2, 1], [2, 2], [2, 3], [2, 4]],
    expected: probe(['', 'LINE1\n', 'line2'], [[1, 0], [1, 1], [1, 2], [1, 3], [1, 4], [1, 5], [2, 0], [2, 1], [2, 2], [2, 3], [2, 4]]),
  });
}

const nearestChunkCases: unknown[] = [];
{
  const buffer = createTextBuffer(['012345678'], true);
  const tree = buffer.getPieceTree();
  tree.insert(3, 'ABC');
  const first = {
    lineContent: tree.getLineContent(1),
    probes: [3, 6].map((o) => ({ offset: o, chunk: tree.getNearestChunk(o) })),
  };
  tree.delete(9, 1);
  const second = {
    lineContent: tree.getLineContent(1),
    probes: [6, 9].map((o) => ({ offset: o, chunk: tree.getNearestChunk(o) })),
  };
  nearestChunkCases.push({ name: 'getNearestChunk', chunks: ['012345678'], steps: ['insert 3 ABC', 'delete 9 1'], first, second });
}

// --- buffer api: getFirstLineText ------------------------------------------
const firstLineCases: unknown[] = [];
{
  const mk = (chunks: string[]) => {
    const b = new PieceTreeTextBufferBuilder();
    for (const c of chunks) b.acceptChunk(c);
    return b.finish(true);
  };
  for (const chunks of [['hello\nworld'], ['abc'], ['', 'def\nghi']]) {
    for (const limit of [0, 3, 1000]) {
      firstLineCases.push({ chunks, limit, expected: mk(chunks).getFirstLineText(limit) });
    }
  }
}

// --- snapshots (upstream `TextModel.createSnapshot` suite, at buffer level) --
function applyEdits(buffer: PieceTreeTextBuffer, edits: { range: [number, number, number, number]; text: string }[]) {
  // Upstream snapshot tests call `model.applyEdits([singleEdit])` once per edge;
  // keep each edit as its own applyEdits batch so touching ranges are not
  // combined into a single multi-operation batch.
  for (const e of edits) {
    const op = new ValidAnnotatedEditOperation(
      null, new Range(e.range[0], e.range[1], e.range[2], e.range[3]), e.text, false, false, false);
    buffer.applyEdits([op], false, false);
  }
}
function snapshotText(snapshot: { read(): string | null }): string {
  let ret = '';
  let tmp = snapshot.read();
  while (tmp !== null) { ret += tmp; tmp = snapshot.read(); }
  return ret;
}
const snapshotCases: unknown[] = [];
{
  // bug #45564
  {
    const b = createTextBuffer(['\n'], true);
    applyEdits(b, [{ range: [2, 1, 2, 1], text: '!' }]);
    const snap = b.createSnapshot(false);
    const snap1 = b.createSnapshot(false);
    const contentAfterFirst = b.getValueInRange(new Range(1, 1, b.getLineCount(), b.getLineMaxColumn(b.getLineCount())));
    applyEdits(b, [{ range: [2, 1, 2, 2], text: '' }]);
    applyEdits(b, [{ range: [2, 1, 2, 1], text: '!' }]);
    const contentAfter = b.getValueInRange(new Range(1, 1, b.getLineCount(), b.getLineMaxColumn(b.getLineCount())));
    snapshotCases.push({
      name: 'bug #45564, piece tree pieces should be immutable',
      initial: '\n',
      editsBeforeSnapshot: [{ range: [2, 1, 2, 1], text: '!' }],
      editsAfterSnapshot: [{ range: [2, 1, 2, 2], text: '' }, { range: [2, 1, 2, 1], text: '!' }],
      contentAfterFirst,
      snapshotBeforeEdits: snapshotText(snap),
      snapshotAfterEdits: snapshotText(snap1),
      contentAfter,
      upstreamExpected: {
        afterFirst: '\n!',
        afterEdits: '\n!',
        snapshot1After: '\n!',
      },
    });
  }
  // immutable snapshot 1
  {
    const b = createTextBuffer(['abc\ndef'], true);
    const snap = b.createSnapshot(false);
    applyEdits(b, [{ range: [2, 1, 2, 4], text: '' }]);
    applyEdits(b, [{ range: [1, 1, 2, 1], text: 'abc\ndef' }]);
    const contentAfter = b.getValueInRange(new Range(1, 1, b.getLineCount(), b.getLineMaxColumn(b.getLineCount())));
    snapshotCases.push({
      name: 'immutable snapshot 1',
      initial: 'abc\ndef',
      editsBeforeSnapshot: [],
      editsAfterSnapshot: [{ range: [2, 1, 2, 4], text: '' }, { range: [1, 1, 2, 1], text: 'abc\ndef' }],
      snapshotBeforeEdits: snapshotText(snap),
      snapshotAfterEdits: snapshotText(b.createSnapshot(false)),
      contentAfter,
    });
  }
  // immutable snapshot 2
  {
    const b = createTextBuffer(['abc\ndef'], true);
    const snap = b.createSnapshot(false);
    applyEdits(b, [{ range: [2, 1, 2, 1], text: '!' }]);
    applyEdits(b, [{ range: [2, 1, 2, 2], text: '' }]);
    const contentAfter = b.getValueInRange(new Range(1, 1, b.getLineCount(), b.getLineMaxColumn(b.getLineCount())));
    snapshotCases.push({
      name: 'immutable snapshot 2',
      initial: 'abc\ndef',
      editsBeforeSnapshot: [],
      editsAfterSnapshot: [{ range: [2, 1, 2, 1], text: '!' }, { range: [2, 1, 2, 2], text: '' }],
      snapshotBeforeEdits: snapshotText(snap),
      snapshotAfterEdits: snapshotText(b.createSnapshot(false)),
      contentAfter,
    });
  }
  // immutable snapshot 3
  {
    const b = createTextBuffer(['abc\ndef'], true);
    applyEdits(b, [{ range: [2, 4, 2, 4], text: '!' }]);
    const snap = b.createSnapshot(false);
    applyEdits(b, [{ range: [2, 5, 2, 5], text: '!' }]);
    const contentAfter = b.getValueInRange(new Range(1, 1, b.getLineCount(), b.getLineMaxColumn(b.getLineCount())));
    snapshotCases.push({
      name: 'immutable snapshot 3',
      initial: 'abc\ndef',
      editsBeforeSnapshot: [{ range: [2, 4, 2, 4], text: '!' }],
      editsAfterSnapshot: [{ range: [2, 5, 2, 5], text: '!' }],
      snapshotBeforeEdits: snapshotText(snap),
      snapshotAfterEdits: snapshotText(b.createSnapshot(false)),
      contentAfter,
    });
  }
  // TextModel.createSnapshot: empty / BOM / regular / large
  const readAll = (snap: { read(): string | null }): (string | null)[] => {
    const reads: (string | null)[] = [];
    let tmp = snap.read();
    while (tmp !== null) { reads.push(tmp); tmp = snap.read(); }
    reads.push(null);
    return reads;
  };
  {
    const b = createTextBuffer([''], true);
    snapshotCases.push({ name: 'TextModel.createSnapshot empty file', initial: '', chunks: [''], snapshotReads: readAll(b.createSnapshot(false)) });
  }
  {
    const b = createTextBuffer(['\uFEFFHello'], true);
    snapshotCases.push({ name: 'TextModel.createSnapshot file with BOM', initial: '\uFEFFHello', chunks: ['\uFEFFHello'], lineContent: b.getLineContent(1), snapshotReads: readAll(b.createSnapshot(true)) });
  }
  {
    const b = createTextBuffer(['My First Line\n\t\tMy Second Line\n    Third Line\n\n1'], true);
    snapshotCases.push({ name: 'TextModel.createSnapshot regular file', chunks: ['My First Line\n\t\tMy Second Line\n    Third Line\n\n1'], snapshotReads: readAll(b.createSnapshot(false)) });
  }
  {
    const lines: string[] = [];
    for (let i = 0; i < 1000; i++) lines.push('Just some text that is a bit long such that it can consume some memory');
    const text = lines.join('\n');
    const b = createTextBuffer([text], true);
    snapshotCases.push({ name: 'TextModel.createSnapshot large file', chunks: [text], snapshotReads: readAll(b.createSnapshot(false)) });
  }
}

// --- chunk based search (upstream calls PieceTreeBase.findMatchesLineByLine) -
const searchCases: unknown[] = [];
{
  const range = (a: number, b: number, c: number, d: number) => new Range(a, b, c, d);
  // #45892
  {
    const b = createTextBuffer([''], true);
    const tree = b.getPieceTree();
    tree.delete(0, 1);
    const sd = new SearchData(/abc/, new WordCharacterClassifier(',./', []), 'abc');
    const ret = tree.findMatchesLineByLine(range(1, 1, 1, 1), sd, true, 1000);
    searchCases.push({ name: '#45892 empty buffer search', chunks: [''], ops: [{ kind: 'delete', offset: 0, length: 1 }], query: { pattern: 'abc', isRegex: false, flags: '', capture: true }, range: [1, 1, 1, 1], expectedRanges: ret.map((m) => [m.range.startLineNumber, m.range.startColumn, m.range.endLineNumber, m.range.endColumn]) });
  }
  // #45770
  {
    const text = ['balabalababalabalababalabalaba', 'balabalababalabalababalabalaba', '', '* [ ] task1', '* [x] task2 balabalaba', '* [ ] task 3'].join('\n');
    const b = createTextBuffer([text], true);
    const tree = b.getPieceTree();
    tree.delete(0, 62);
    tree.delete(16, 1);
    tree.insert(16, ' ');
    const sd = new SearchData(/\[/gi, new WordCharacterClassifier(',./', []), '[');
    const ret = tree.findMatchesLineByLine(range(1, 1, 4, 13), sd, true, 1000);
    searchCases.push({ name: '#45770 findInNode does not cross node boundary', chunks: [text], ops: [{ kind: 'delete', offset: 0, length: 62 }, { kind: 'delete', offset: 16, length: 1 }, { kind: 'insert', offset: 16, text: ' ' }], query: { pattern: '\\[', isRegex: true, flags: 'gi', capture: true, wordSeparators: ',./' }, range: [1, 1, 4, 13], expectedRanges: ret.map((m) => [m.range.startLineNumber, m.range.startColumn, m.range.endLineNumber, m.range.endColumn]) });
  }
  // search from the middle
  {
    const b = createTextBuffer(['def\ndbcabc'], true);
    const tree = b.getPieceTree();
    tree.delete(4, 1);
    const sd = new SearchData(/a/gi, null, 'a');
    const ret1 = tree.findMatchesLineByLine(range(2, 3, 2, 6), sd, true, 1000);
    tree.delete(4, 1);
    const ret2 = tree.findMatchesLineByLine(range(2, 2, 2, 5), sd, true, 1000);
    searchCases.push({ name: 'search from the middle', chunks: ['def\ndbcabc'], ops: [{ kind: 'delete', offset: 4, length: 1 }, { kind: 'delete', offset: 4, length: 1 }], query: { pattern: 'a', isRegex: false, flags: '', capture: true, wordSeparators: null }, steps: [{ range: [2, 3, 2, 6], expectedRanges: ret1.map((m) => [m.range.startLineNumber, m.range.startColumn, m.range.endLineNumber, m.range.endColumn]) }, { range: [2, 2, 2, 5], expectedRanges: ret2.map((m) => [m.range.startLineNumber, m.range.startColumn, m.range.endLineNumber, m.range.endColumn]) }] });
  }
}

// --- full-document value/length/characterCount cases from textModel.test.ts --
function valueLengthCases(): unknown[] {
  const cases: unknown[] = [];
  const texts = [
    'My First Line\r\nMy Second Line\r\nMy Third Line',
    'My First Line\nMy Second Line\nMy Third Line',
  ];
  const ranges: [number, number, number, number][] = [
    [1, 1, 1, 1], [1, 1, 1, 2], [1, 2, 1, 3], [1, 1, 1, 14], [1, 1, 2, 1], [1, 2, 2, 1], [1, 2, 2, 2],
    [1, 2, 2, 1000], [1, 2, 3, 1], [1, 2, 3, 1000], [1, 1, 1000, 1000],
  ];
  const eols = [
    ['textDefined', EndOfLinePreference.TextDefined],
    ['lf', EndOfLinePreference.LF],
    ['crlf', EndOfLinePreference.CRLF],
  ];
  for (const text of texts) {
    const buffer = createTextBuffer([text], true);
    const row: unknown[] = [];
    for (const [sl, sc, el, ec] of ranges) {
      const r = new Range(sl, sc, el, ec);
      for (const [prefName, pref] of eols) {
        // Upstream only asserts getValueLengthInRange for out-of-document ranges;
        // getValueInRange/getCharacterCountInRange would index past the end.
        const inRange = el <= buffer.getLineCount() && ec <= buffer.getLineMaxColumn(el);
        row.push({
          range: [sl, sc, el, ec],
          eol: prefName,
          value: inRange ? buffer.getValueInRange(r, pref) : null,
          length: buffer.getValueLengthInRange(r, pref),
          characterCount: inRange ? buffer.getCharacterCountInRange(r, pref) : null,
        });
      }
    }
    cases.push({ text, results: row });
  }
  // getLineFirstNonWhitespaceColumn / getLineLastNonWhitespaceColumn
  cases.push({
    firstNonWhitespace: (() => {
      const text = ['asd', ' asd', '\tasd', '  asd', '\t\tasd', ' ', '  ', '\t', '\t\t', '  \tasd', '', ''].join('\n');
      const buffer = createTextBuffer([text], true);
      return Array.from({ length: buffer.getLineCount() }, (_, i) => buffer.getLineFirstNonWhitespaceColumn(i + 1));
    })(),
    lastNonWhitespace: (() => {
      const text = ['asd', 'asd ', 'asd\t', 'asd  ', 'asd\t\t', ' ', '  ', '\t', '\t\t', 'asd  \t', '', ''].join('\n');
      const buffer = createTextBuffer([text], true);
      return Array.from({ length: buffer.getLineCount() }, (_, i) => buffer.getLineLastNonWhitespaceColumn(i + 1));
    })(),
    firstText: ['asd', ' asd', '\tasd', '  asd', '\t\tasd', ' ', '  ', '\t', '\t\t', '  \tasd', '', ''].join('\n'),
    lastText: ['asd', 'asd ', 'asd\t', 'asd  ', 'asd\t\t', ' ', '  ', '\t', '\t\t', 'asd  \t', '', ''].join('\n'),
  });
  // TextModelData.fromString cases
  const dataCases: unknown[] = [];
  for (const text of ['Hello world!', 'Hello,\r\ndear friend\nHow\rare\r\nyou?', 'Hello,\nZürich', 'Hello,\nזוהי עובדה מבוססת שדעתו', 'Hello,\nهناك حقيقة مثبتة منذ زمن طويل']) {
    const b = createTextBuffer([text], true);
    dataCases.push({ text, eol: b.getEOL(), lines: b.getLinesContent(), containsRTL: b.mightContainRTL(), isBasicASCII: !b.mightContainNonBasicASCII() });
  }
  cases.push({ dataCases });
  return cases;
}

// --- metadata ---------------------------------------------------------------
const vscodeHead = execFileSync('git', ['-C', VSCODE, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
const vscodeVersion = (() => {
  try { return JSON.parse(fs.readFileSync(path.join(VSCODE, 'package.json'), 'utf8')).version; } catch { return 'unknown'; }
})();
const testFileSha = execFileSync('git', ['-C', VSCODE, 'hash-object', TEST_FILE], { encoding: 'utf8' }).trim();

const out = {
  meta: {
    description: 'Frozen output of VS Code HEAD piece-tree runtime, replayed from the Upstream pieceTreeTextBuffer.test.ts scenarios.',
    generator: 'test/monaco/textbuffer/reference/capture_upstream_textbuffer.mts',
    upstreamRepo: 'microsoft/vscode',
    upstreamCommit: vscodeHead,
    upstreamVersion: vscodeVersion,
    upstreamTestFile: 'src/vs/editor/test/common/model/pieceTreeTextBuffer/pieceTreeTextBuffer.test.ts',
    upstreamTestFileGitHash: testFileSha,
    capturedAt: new Date().toISOString(),
  },
  scenarios,
  equalCases,
  charCodeCases,
  nearestChunkCases,
  firstLineCases,
  snapshotCases,
  searchCases,
  valueLengthCases: valueLengthCases(),
};

const outPath = path.join(HERE, 'upstream_piece_tree_reference.json');
fs.writeFileSync(outPath, JSON.stringify(out, null, 1));
console.log(`Wrote ${outPath}`);
console.log(`scenarios=${scenarios.length} equal=${equalCases.length} charCode=${charCodeCases.length} nearest=${nearestChunkCases.length} firstLine=${firstLineCases.length} snapshots=${snapshotCases.length} searches=${searchCases.length}`);
