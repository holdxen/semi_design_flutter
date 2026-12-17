/**
 * Captures the real Upstream VS Code `src/vs/base/common` runtime output for the
 * subset of base utilities the Dart port actually mirrors.
 *
 * Usage, from the repository root (requires the VS Code checkout and `tsx`, e.g.
 * the one shipped with the local Monaco checkout):
 *
 *   UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
 *     $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
 *     test/monaco/base/reference/capture_upstream_base.mts
 *
 * Optional env:
 *   UPSTREAM_VSCODE   VS Code checkout (default: $HOME/Documents/Code/Html/vscode)
 *
 * The script imports the Upstream TypeScript sources directly through `tsx` and
 * evaluates fixed input matrices. No expectation comes from the Dart port:
 * every value in `upstream_base_reference.json` is the Upstream runtime's own
 * output.
 *
 * Scope: `strings.ts`, `arrays.ts`, `arraysFind.ts`, `map.ts` (`SetMap`),
 * `charCode.ts`, `cancellation.ts`. This is the dependency subset of
 * `src/vs/base/common` that `lib/src/monaco` mirrors 1:1; the rest of the base
 * layer is either substituted by Dart/Flutter primitives or not ported at all
 * (see `test/monaco/base/README.md`, which must not be read as a claim that the
 * whole layer is equivalent).
 */
import * as crypto from 'node:crypto';
import * as fs from 'node:fs';
import { execFileSync } from 'node:child_process';
import * as path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const VSCODE =
  process.env.UPSTREAM_VSCODE ?? path.join(process.env.HOME ?? '', 'Documents/Code/Html/vscode');
const BASE = path.join(VSCODE, 'src/vs/base/common');

const strings = await import(path.join(BASE, 'strings.ts'));
const arrays = await import(path.join(BASE, 'arrays.ts'));
const arraysFind = await import(path.join(BASE, 'arraysFind.ts'));
const map = await import(path.join(BASE, 'map.ts'));
const charCode = await import(path.join(BASE, 'charCode.ts'));
const assert = await import(path.join(BASE, 'assert.ts'));
const cancellation = await import(path.join(BASE, 'cancellation.ts'));

// ---------------------------------------------------------------------------
// Fixed input matrices
// ---------------------------------------------------------------------------

const STRINGS = [
  '',
  'a',
  'abc def',
  '  \tabc',
  'a+b*c?',
  '[]{}()^$|\\',
  'a.b/c',
  'é',
  '𝞗',
  'a\u0301b', // combining acute
  'e\uFE0F', // variation selector
  '👍🏽', // emoji + skin tone modifier
  '👨‍👩‍👧‍👦', // ZWJ family
  '🇯🇵', // regional-indicator flag
  'שלום', // Hebrew
  'a\u200Fb', // RLM
  'a\u0591b', // Hebrew accent, outside Upstream's containsRTL set
  '\u2028',
  '\uFEFFabc',
  '\x7F',
  '\x1F',
  'a\r\nb',
];

function asJson(value) {
  return value === undefined ? null : JSON.parse(JSON.stringify(value));
}

function captureStrings() {
  const offsets = (str) => Array.from({ length: str.length + 1 }, (_, i) => i);

  return {
    escapeRegExpCharacters: STRINGS.map((input) => ({
      input,
      expected: strings.escapeRegExpCharacters(input),
    })),
    isHighSurrogate: [0, 0x41, 0xd7ff, 0xd800, 0xdbff, 0xdc00, 0xdfff, 0xe000, 0xffff].map(
      (code) => ({ code, expected: strings.isHighSurrogate(code) }),
    ),
    isLowSurrogate: [0, 0x41, 0xd7ff, 0xd800, 0xdbff, 0xdc00, 0xdfff, 0xe000, 0xffff].map(
      (code) => ({ code, expected: strings.isLowSurrogate(code) }),
    ),
    computeCodePoint: [
      [0xd800, 0xdc00],
      [0xd83d, 0xde00],
      [0xdbff, 0xdfff],
      [0xd800, 0xdbff],
      [0xdc00, 0xdc00],
    ].map(([high, low]) => ({ high, low, expected: strings.computeCodePoint(high, low) })),
    getNextCodePoint: STRINGS.map((str) => ({
      str,
      len: str.length,
      offsets: offsets(str).map((offset) => ({
        offset,
        expected: strings.getNextCodePoint(str, str.length, offset),
      })),
    })),
    nextCharLength: STRINGS.map((str) => ({
      str,
      offsets: offsets(str).map((offset) => ({
        offset,
        expected: strings.nextCharLength(str, offset),
      })),
    })),
    prevCharLength: STRINGS.map((str) => ({
      str,
      offsets: offsets(str).map((offset) => ({
        offset,
        expected: strings.prevCharLength(str, offset),
      })),
    })),
    charCount: STRINGS.map((str) => ({ str, expected: strings.charCount(str) })),
    firstNonWhitespaceIndex: STRINGS.map((str) => ({
      str,
      expected: strings.firstNonWhitespaceIndex(str),
    })),
    lastNonWhitespaceIndex: STRINGS.map((str) => ({
      str,
      expected: strings.lastNonWhitespaceIndex(str),
    })),
    getLeadingWhitespace: STRINGS.map((str) => ({
      str,
      expected: strings.getLeadingWhitespace(str),
      variants: [0, 1, 2, str.length].map((start) => ({
        start,
        expected: strings.getLeadingWhitespace(str, start),
      })),
    })),
    containsRTL: STRINGS.concat([
      '\u0591',
      '\u061C',
      '\u200E',
      '\u200F',
      '\uFB1D',
      '\uFE70',
      'a\u05D0b',
      'a\u0608b',
    ]).map((str) => ({ str, expected: strings.containsRTL(str) })),
    isBasicASCII: STRINGS.concat(['\x00', '\x1F', '\x7F', 'a\x7E', '\u00A0']).map((str) => ({
      str,
      expected: strings.isBasicASCII(str),
    })),
    containsUnusualLineTerminators: STRINGS.map((str) => ({
      str,
      expected: strings.containsUnusualLineTerminators(str),
    })),
    startsWithUTF8BOM: ['\uFEFFabc', 'abc', '', '\uFEFF', 'a\uFEFFb'].map((str) => ({
      str,
      expected: strings.startsWithUTF8BOM(str),
    })),
    UTF8_BOM_CHARACTER: strings.UTF8_BOM_CHARACTER,
  };
}

function captureArrays() {
  const adjacent = [];
  arrays.forEachAdjacent([1, 2, 3], (a, b) => adjacent.push([asJson(a), asJson(b)]));

  const neighbors = [];
  arrays.forEachWithNeighbors([1, 2, 3], (before, element, after) =>
    neighbors.push([asJson(before), element, asJson(after)]),
  );

  const groups = [];
  for (const group of arrays.groupAdjacentBy([1, 2, 4, 5, 7, 8], (a, b) => b - a === 1)) {
    groups.push(group);
  }

  const pushed = [1, 2];
  arrays.pushMany(pushed, [3, 4]);

  const monotone = [1, 3, 5, 7, 9];
  const predicates = [
    ['item < 0', (item) => item < 0],
    ['item <= 1', (item) => item <= 1],
    ['item < 3', (item) => item < 3],
    ['item < 6', (item) => item < 6],
    ['item < 10', (item) => item < 10],
  ];
  const monotoneResults = [];
  for (const [label, predicate] of predicates) {
    monotoneResults.push({
      label,
      findLastIdxMonotonous: arraysFind.findLastIdxMonotonous(monotone, predicate),
      findFirstIdxMonotonousOrArrLen: arraysFind.findFirstIdxMonotonousOrArrLen(
        monotone,
        predicate,
      ),
      findLastMonotonous: asJson(arraysFind.findLastMonotonous(monotone, predicate)),
      findFirstMonotonous: asJson(arraysFind.findFirstMonotonous(monotone, predicate)),
    });
  }

  const monotoneStartEnd = [
    { startIdx: 1, endIdxEx: 4 },
    { startIdx: 2, endIdxEx: 5 },
    { startIdx: 3, endIdxEx: 3 },
  ].map(({ startIdx, endIdxEx }) => ({
    startIdx,
    endIdxEx,
    findLastIdxMonotonous: arraysFind.findLastIdxMonotonous(
      monotone,
      (item) => item < 6,
      startIdx,
      endIdxEx,
    ),
    findFirstIdxMonotonousOrArrLen: arraysFind.findFirstIdxMonotonousOrArrLen(
      monotone,
      (item) => item < 6,
      startIdx,
      endIdxEx,
    ),
  }));

  const values = [3, 1, 2];
  return {
    forEachAdjacent: adjacent,
    forEachWithNeighbors: neighbors,
    groupAdjacentBy: groups,
    pushMany: pushed,
    equals: [
      { one: [1, 2], other: [1, 2], expected: arrays.equals([1, 2], [1, 2]) },
      { one: [1, 2], other: [1], expected: arrays.equals([1, 2], [1]) },
      { one: null, other: [], expected: arrays.equals(undefined, []) },
      { one: ['a', 'b'], other: ['a', 'b'], expected: arrays.equals(['a', 'b'], ['a', 'b']) },
      { one: [1], other: [2], expected: arrays.equals([1], [2]) },
    ],
    compareByReverseOrder: {
      sortedAscending: values.slice().sort(arrays.compareBy((x) => x, arrays.numberComparator)),
      sortedDescending: values.slice().sort(arrays.reverseOrder(arrays.numberComparator)),
    },
    numberComparator: {
      ascending: [3, 1, 2].slice().sort(arrays.numberComparator),
      negative: arrays.numberComparator(1, 3),
      positive: arrays.numberComparator(3, 1),
      zero: arrays.numberComparator(2, 2),
    },
    findLastIdxMonotonous: monotoneResults,
    findLastIdxMonotonousStartEnd: monotoneStartEnd,
    checkAdjacentItems: [
      { items: [1, 2, 3], ascending: true },
      { items: [1, 3, 2], ascending: false },
      { items: [], ascending: true },
      { items: [1], ascending: true },
    ].map(({ items, ascending }) => ({
      items,
      ascending,
      expected: assert.checkAdjacentItems(items, ascending ? (a, b) => b - a === 1 : (a, b) => b - a === 1),
    })),
  };
}

function captureMap() {
  const setMap = new map.SetMap();
  setMap.add(1, 'a');
  setMap.add(1, 'b');
  setMap.add(2, 'c');
  setMap.delete(1, 'a');
  setMap.delete(2, 'c');
  setMap.delete(3, 'x');

  const forEachValues = [];
  setMap.forEach(1, (value) => forEachValues.push(value));
  const getKey1 = setMap.get(1);
  const getKey3 = setMap.get(3);

  return {
    afterMutations: {
      forEachValues,
      getKey1: asJson(getKey1 === undefined ? null : Array.from(getKey1)),
      getKey3: asJson(getKey3 === undefined ? null : Array.from(getKey3)),
    },
  };
}

function captureCharCode() {
  const keys = [
    'Tab',
    'LineFeed',
    'CarriageReturn',
    'Space',
    'Comma',
    'Digit0',
    'Digit9',
    'Semicolon',
    'A',
    'Z',
    'a',
    'z',
    'UTF8_BOM',
  ];
  const out = {};
  for (const key of keys) {
    out[key] = charCode.CharCode[key];
  }
  return out;
}

function captureCancellation() {
  const source = new cancellation.CancellationTokenSource();
  const before = source.token.isCancellationRequested;
  source.cancel();
  const after = source.token.isCancellationRequested;

  return {
    beforeCancel: before,
    afterCancel: after,
    noneIsCancellationRequested: cancellation.CancellationToken.None.isCancellationRequested,
    cancelledIsCancellationRequested: cancellation.CancellationToken.Cancelled.isCancellationRequested,
  };
}

// ---------------------------------------------------------------------------
// Write the reference
// ---------------------------------------------------------------------------

const files = {
  strings: 'strings.ts',
  arrays: 'arrays.ts',
  arraysFind: 'arraysFind.ts',
  map: 'map.ts',
  charCode: 'charCode.ts',
  cancellation: 'cancellation.ts',
  assert: 'assert.ts',
};

const sourceHashes = {};
for (const [key, file] of Object.entries(files)) {
  sourceHashes[key] = crypto
    .createHash('sha256')
    .update(fs.readFileSync(path.join(BASE, file)))
    .digest('hex');
}

const reference = {
  meta: {
    repo: 'microsoft/vscode',
    commit: execFileSync('git', ['-C', VSCODE, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
    version: JSON.parse(
      fs.readFileSync(path.join(VSCODE, 'package.json'), 'utf8'),
    ).version,
    capturedAt: new Date().toISOString(),
    runner: 'tsx (imports src/vs/base/common TypeScript sources directly)',
    node: process.version,
    sourceHashes,
  },
  strings: captureStrings(),
  arrays: captureArrays(),
  map: captureMap(),
  charCode: captureCharCode(),
  cancellation: captureCancellation(),
};

fs.writeFileSync(
  path.join(HERE, 'upstream_base_reference.json'),
  JSON.stringify(reference, null, 2) + '\n',
);
