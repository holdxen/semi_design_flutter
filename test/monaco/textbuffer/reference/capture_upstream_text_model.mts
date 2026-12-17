/**
 * Captures real Upstream (VS Code HEAD / Monaco) `TextModel` runtime output as a
 * frozen reference for the Dart `TextModel` wrapper.
 *
 * Usage (from the repository root):
 *
 *   TSX_TSCONFIG_PATH=$HOME/Documents/Code/Html/vscode/src/tsconfig.json \
 *   UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
 *     $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
 *     test/monaco/textbuffer/reference/capture_upstream_text_model.mts
 *
 * `TSX_TSCONFIG_PATH` points at the VS Code `src/tsconfig.json` so esbuild
 * enables the decorators `textModel.ts` uses.
 *
 * The script loads the real `src/vs/editor/common/model/textModel.ts` through
 * `src/vs/editor/test/common/testTextModel.ts` (the same `createTextModel`
 * helper the Upstream tests use) and records runtime output. No expectation in
 * the Dart test comes from the Dart implementation.
 *
 * Test dependencies note: `testTextModel.ts` transitively imports the VS Code
 * test helpers, which import `sinon`. This capture never exercises those
 * helpers' sinon paths, so the script registers a tiny resolving shim for bare
 * `sinon` imports rather than requiring the VS Code node_modules to be
 * installed. That keeps the capture self-contained on a source-only checkout.
 */
import * as fs from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { registerHooks } from 'node:module';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const VSCODE =
  process.env.UPSTREAM_VSCODE ??
  path.join(process.env.HOME ?? '', 'Documents/Code/Html/vscode');
const MODEL_TEST_FILE = path.join(VSCODE, 'src/vs/editor/test/common/model/textModel.test.ts');
const SEARCH_TEST_FILE = path.join(VSCODE, 'src/vs/editor/test/common/model/textModelSearch.test.ts');
const DECORATIONS_TEST_FILE = path.join(VSCODE, 'src/vs/editor/test/common/model/modelDecorations.test.ts');

// --- sinon shim (see header) -------------------------------------------------
const shimPath = path.join(os.tmpdir(), `dsh-upstream-sinon-shim-${process.pid}.mjs`);
fs.writeFileSync(
  shimPath,
  `const fail = (name) => () => { throw new Error('sinon.' + name + ' is unavailable in this capture'); };
export const stub = fail('stub');
export const spy = fail('spy');
export const mock = fail('mock');
export const createStubInstance = fail('createStubInstance');
export const restore = () => {};
export const useFakeTimers = fail('useFakeTimers');
export const match = fail('match');
export const assert = {};
export const sandbox = {};
export const fake = fail('fake');
export default { stub, spy, mock, createStubInstance, restore, useFakeTimers, match, assert, sandbox, fake };
`
);
registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === 'sinon') {
      return nextResolve(pathToFileURL(shimPath).href, context);
    }
    return nextResolve(specifier, context);
  },
});

const { createTextModel } = await import(
  path.join(VSCODE, 'src/vs/editor/test/common/testTextModel.ts')
);
const { Position } = await import(
  path.join(VSCODE, 'src/vs/editor/common/core/position.ts')
);
const { Range } = await import(
  path.join(VSCODE, 'src/vs/editor/common/core/range.ts')
);
const { EndOfLinePreference, EndOfLineSequence, TrackedRangeStickiness } = await import(
  path.join(VSCODE, 'src/vs/editor/common/model.ts')
);
const { USUAL_WORD_SEPARATORS } = await import(
  path.join(VSCODE, 'src/vs/editor/common/core/wordHelper.ts')
);

// --- helpers -----------------------------------------------------------------

function eolName(pref: number): string {
  if (pref === EndOfLinePreference.LF) return 'lf';
  if (pref === EndOfLinePreference.CRLF) return 'crlf';
  return 'textDefined';
}

function posArr(p: { lineNumber: number; column: number }): [number, number] {
  return [p.lineNumber, p.column];
}

function rangeArr(r: {
  startLineNumber: number;
  startColumn: number;
  endLineNumber: number;
  endColumn: number;
}): [number, number, number, number] {
  return [r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn];
}

function matchesToJson(matches: any[]): unknown[] {
  return matches.map((m) => ({
    range: rangeArr(m.range),
    matches: m.matches ?? null,
  }));
}

function findMatchToJson(m: any): unknown {
  if (!m) return null;
  return { range: rangeArr(m.range), matches: m.matches ?? null };
}

function readAll(snapshot: { read(): string | null }): (string | null)[] {
  const reads: (string | null)[] = [];
  let chunk = snapshot.read();
  while (chunk !== null) {
    reads.push(chunk);
    chunk = snapshot.read();
  }
  reads.push(null);
  return reads;
}

function model(text: string, options: Record<string, unknown> = {}) {
  return createTextModel(text, undefined, options as any);
}

// ---------------------------------------------------------------------------
// Value / length / character count from real TextModel (validated ranges)
// ---------------------------------------------------------------------------

function valueCases(): unknown[] {
  const cases: unknown[] = [];
  const texts = [
    'My First Line\r\nMy Second Line\r\nMy Third Line',
    'My First Line\nMy Second Line\nMy Third Line',
  ];
  // The exact ranges asserted by Upstream `getValueLengthInRange` /
  // `getValueLengthInRange different EOL` in textModel.test.ts.
  const ranges: [number, number, number, number][] = [
    [1, 1, 1, 1],
    [1, 1, 1, 2],
    [1, 2, 1, 3],
    [1, 1, 1, 14],
    [1, 1, 2, 1],
    [1, 2, 2, 1],
    [1, 2, 2, 2],
    [1, 2, 2, 1000],
    [1, 2, 3, 1],
    [1, 2, 3, 1000],
    [1, 1, 1000, 1000],
  ];
  const eols: [string, number][] = [
    ['textDefined', EndOfLinePreference.TextDefined],
    ['lf', EndOfLinePreference.LF],
    ['crlf', EndOfLinePreference.CRLF],
  ];
  for (const text of texts) {
    const m = model(text);
    const rows: unknown[] = [];
    for (const [sl, sc, el, ec] of ranges) {
      const r = new Range(sl, sc, el, ec);
      for (const [name, pref] of eols) {
        rows.push({
          range: [sl, sc, el, ec],
          eol: name,
          value: m.getValueInRange(r, pref),
          length: m.getValueLengthInRange(r, pref),
          characterCount: m.getCharacterCountInRange(r, pref),
        });
      }
    }
    cases.push({ text, eol: m.getEOL(), results: rows });
    m.dispose();
  }
  return cases;
}

function lineWhitespaceCases(): unknown {
  const firstText = [
    'asd',
    ' asd',
    '\tasd',
    '  asd',
    '\t\tasd',
    ' ',
    '  ',
    '\t',
    '\t\t',
    '  \tasd',
    '',
    '',
  ].join('\n');
  const lastText = [
    'asd',
    'asd ',
    'asd\t',
    'asd  ',
    'asd\t\t',
    ' ',
    '  ',
    '\t',
    '\t\t',
    'asd  \t',
    '',
    '',
  ].join('\n');
  const fm = model(firstText);
  const lm = model(lastText);
  const first = Array.from({ length: fm.getLineCount() }, (_, i) =>
    fm.getLineFirstNonWhitespaceColumn(i + 1)
  );
  const last = Array.from({ length: lm.getLineCount() }, (_, i) =>
    lm.getLineLastNonWhitespaceColumn(i + 1)
  );
  fm.dispose();
  lm.dispose();
  return { firstText, first, lastText, last };
}

function dataCases(): unknown[] {
  const texts = [
    'Hello world!',
    'Hello,\r\ndear friend\nHow\rare\r\nyou?',
    'Hello,\nZürich',
    'Hello,\nזוהי עובדה מבוססת שדעתו',
    'Hello,\nهناك حقيقة مثبتة منذ زمن طويل',
    '\uFEFFHello',
  ];
  const out: unknown[] = [];
  for (const text of texts) {
    const m = model(text);
    out.push({
      text,
      eol: m.getEOL(),
      lines: m.getLinesContent(),
      value: m.getValue(),
      valuePreserveBOM: m.getValue(undefined as any, true),
      containsRTL: m.mightContainRTL(),
      isBasicASCII: !m.mightContainNonBasicASCII(),
    });
    m.dispose();
  }
  return out;
}

// ---------------------------------------------------------------------------
// validatePosition / validateRange / modifyPosition (textModel.test.ts)
// ---------------------------------------------------------------------------

function validatePositionCases(): { cases: unknown[]; unrepresentable: unknown[] } {
  const cases: unknown[] = [];
  const unrepresentable: unknown[] = [];
  const integerPositions: Record<string, [number, number][]> = {
    'line one\nline two': [
      [0, 0],
      [0, 1],
      [1, 1],
      [1, 2],
      [1, 30],
      [2, 0],
      [2, 1],
      [2, 2],
      [2, 30],
      [3, 0],
      [3, 1],
      [3, 30],
      [30, 30],
      [-123, -1],
    ],
    'a📚b': [
      [0, 0],
      [0, 1],
      [0, 7],
      [1, 1],
      [1, 2],
      [1, 3],
      [1, 4],
      [1, 5],
      [1, 30],
      [2, 0],
      [2, 1],
      [2, 2],
      [2, 30],
      [-123, -1],
    ],
    'a📚📚b': [
      [1, 1],
      [1, 2],
      [1, 3],
      [1, 4],
      [1, 5],
      [1, 6],
      [1, 7],
    ],
  };
  for (const [text, positions] of Object.entries(integerPositions)) {
    const m = model(text);
    for (const [line, column] of positions) {
      cases.push({
        text,
        position: [line, column],
        expected: posArr(m.validatePosition(new Position(line, column))),
      });
    }
    m.dispose();
  }

  // Upstream cases that use NaN / fractional numbers. Dart's `Position` is
  // integer-typed, so these are recorded here for transparency and skipped by
  // the Dart test (see reference README).
  const rawPositions: [number, number][] = [
    [Number.MIN_VALUE, Number.MIN_VALUE],
    [Number.MAX_VALUE, Number.MAX_VALUE],
    [123.23, 47.5],
    [0.2, 1],
    [1.2, 1],
    [1.5, 2],
    [1.8, 3],
    [1, 0.3],
    [2, 0.8],
    [1, 1.2],
    [2, 1.5],
  ];
  for (const [line, column] of rawPositions) {
    const m = model('line one\nline two');
    unrepresentable.push({
      kind: 'validatePosition',
      text: 'line one\nline two',
      position: [String(line), String(column)],
      expected: posArr(m.validatePosition(new Position(line, column))),
      reason: 'Dart IPosition stores int; NaN/fractional inputs are unrepresentable',
    });
    m.dispose();
  }
  for (const [line, column] of [
    [NaN, 1],
    [1, NaN],
    [NaN, NaN],
    [2, NaN],
    [NaN, 3],
  ] as [number, number][]) {
    const m = model('line one\nline two');
    unrepresentable.push({
      kind: 'validatePosition',
      text: 'line one\nline two',
      position: [String(line), String(column)],
      expected: posArr(m.validatePosition(new Position(line, column))),
      reason: 'Dart IPosition stores int; NaN/fractional inputs are unrepresentable',
    });
    m.dispose();
  }
  return { cases, unrepresentable };
}

function validateRangeCases(): { cases: unknown[]; unrepresentable: unknown[] } {
  const cases: unknown[] = [];
  const unrepresentable: unknown[] = [];
  const casesByText: Record<string, [number, number, number, number][]> = {
    'a📚b': [
      [0, 0, 0, 1],
      [0, 0, 0, 7],
      [1, 1, 1, 1],
      [1, 1, 1, 2],
      [1, 1, 1, 3],
      [1, 1, 1, 4],
      [1, 1, 1, 5],
      [1, 2, 1, 2],
      [1, 2, 1, 3],
      [1, 2, 1, 4],
      [1, 2, 1, 5],
      [1, 3, 1, 3],
      [1, 3, 1, 4],
      [1, 3, 1, 5],
      [1, 4, 1, 4],
      [1, 4, 1, 5],
      [1, 5, 1, 5],
    ],
    'a📚📚b': [
      [0, 0, 0, 1],
      [0, 0, 0, 7],
      [1, 1, 1, 1],
      [1, 1, 1, 2],
      [1, 1, 1, 3],
      [1, 1, 1, 4],
      [1, 1, 1, 5],
      [1, 1, 1, 6],
      [1, 1, 1, 7],
      [1, 2, 1, 2],
      [1, 2, 1, 3],
      [1, 2, 1, 4],
      [1, 2, 1, 5],
      [1, 2, 1, 6],
      [1, 2, 1, 7],
      [1, 3, 1, 3],
      [1, 3, 1, 4],
      [1, 3, 1, 5],
      [1, 3, 1, 6],
      [1, 3, 1, 7],
      [1, 4, 1, 4],
      [1, 4, 1, 5],
      [1, 4, 1, 6],
      [1, 4, 1, 7],
      [1, 5, 1, 5],
      [1, 5, 1, 6],
      [1, 5, 1, 7],
      [1, 6, 1, 6],
      [1, 6, 1, 7],
      [1, 7, 1, 7],
    ],
  };
  for (const [text, ranges] of Object.entries(casesByText)) {
    const m = model(text);
    for (const [sl, sc, el, ec] of ranges) {
      cases.push({
        text,
        range: [sl, sc, el, ec],
        expected: rangeArr(m.validateRange(new Range(sl, sc, el, ec))),
      });
    }
    m.dispose();
  }

  // issue #71480: validateRange handle floats
  for (const [sl, sc, el, ec] of [
    [0.2, 1.5, 0.8, 2.5],
    [1.2, 1.7, 1.8, 2.2],
  ] as [number, number, number, number][]) {
    const m = model('line one\nline two');
    unrepresentable.push({
      kind: 'validateRange',
      text: 'line one\nline two',
      range: [String(sl), String(sc), String(el), String(ec)],
      expected: rangeArr(m.validateRange(new Range(sl, sc, el, ec))),
      reason: 'Dart Range stores int; fractional inputs are unrepresentable',
    });
    m.dispose();
  }
  return { cases, unrepresentable };
}

function modifyPositionCases(): unknown[] {
  const text = 'line one\nline two';
  const raw: [number, number, number, number, number][] = [
    // [line, column, offset, expectedLine, expectedColumn]
    [1, 1, 0, 1, 1],
    [0, 0, 0, 1, 1],
    [30, 1, 0, 2, 9],
    [1, 1, 17, 2, 9],
    [1, 1, 1, 1, 2],
    [1, 1, 3, 1, 4],
    [1, 2, 10, 2, 3],
    [1, 5, 13, 2, 9],
    [1, 2, 16, 2, 9],
    [2, 9, -17, 1, 1],
    [1, 2, -1, 1, 1],
    [1, 4, -3, 1, 1],
    [2, 3, -10, 1, 2],
    [2, 9, -13, 1, 5],
    [2, 9, -16, 1, 2],
    [1, 2, 17, 2, 9],
    [1, 2, 100, 2, 9],
    [1, 2, -2, 1, 1],
    [1, 2, -100, 1, 1],
    [2, 2, -100, 1, 1],
    [2, 9, -18, 1, 1],
  ];
  const m = model(text);
  const out: unknown[] = [];
  for (const [line, column, offset, expLine, expColumn] of raw) {
    const actual = posArr(m.modifyPosition(new Position(line, column), offset));
    const expected = [expLine, expColumn];
    if (actual[0] !== expected[0] || actual[1] !== expected[1]) {
      throw new Error(
        `modifyPosition(${line},${column},${offset}) upstream=${actual} source-test=${expected}`
      );
    }
    out.push({ text, position: [line, column], offset, expected: actual });
  }
  m.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// normalizeIndentation (textModel.test.ts)
// ---------------------------------------------------------------------------

function normalizeIndentationCases(): unknown[] {
  const optionSets: { name: string; options: Record<string, unknown>; inputs: string[] }[] = [
    {
      name: 'normalizeIndentation 1 (insertSpaces: false)',
      options: { insertSpaces: false },
      inputs: [
        '\t',
        '    ',
        '   ',
        '  ',
        ' ',
        '',
        ' \t    ',
        ' \t   ',
        ' \t  ',
        ' \t ',
        ' \t',
        '\ta',
        '    a',
        '   a',
        '  a',
        ' a',
        'a',
        ' \t    a',
        ' \t   a',
        ' \t  a',
        ' \t a',
        ' \ta',
      ],
    },
    {
      name: 'normalizeIndentation 2 (defaults: insertSpaces true, indentSize 4)',
      options: {},
      inputs: [
        '\ta',
        '    a',
        '   a',
        '  a',
        ' a',
        'a',
        ' \t    a',
        ' \t   a',
        ' \t  a',
        ' \t a',
        ' \ta',
      ],
    },
  ];
  return optionSets.map(({ name, options, inputs }) => {
    const m = model('', options);
    const cases = inputs.map((input) => ({
      input,
      expected: m.normalizeIndentation(input),
    }));
    m.dispose();
    return { name, options, cases };
  });
}

// ---------------------------------------------------------------------------
// setValue / mightContainRTL / events / decorations / history
// ---------------------------------------------------------------------------

function rtlCases(): unknown[] {
  const scenarios: { name: string; initial: string; value?: string }[] = [
    { name: 'nope', initial: 'hello world!' },
    { name: 'yes', initial: 'Hello,\nזוהי עובדה מבוססת שדעתו' },
    { name: 'setValue resets 1', initial: 'hello world!', value: 'Hello,\nזוהי עובדה מבוססת שדעתו' },
    { name: 'setValue resets 2', initial: 'Hello,\nهناك حقيقة مثبتة منذ زمن طويل', value: 'hello world!' },
  ];
  return scenarios.map(({ name, initial, value }) => {
    const m = model(initial);
    const result: Record<string, unknown> = {
      name,
      initial,
      initialRtl: m.mightContainRTL(),
    };
    if (value !== undefined) {
      m.setValue(value);
      result.value = value;
      result.afterRtl = m.mightContainRTL();
    }
    m.dispose();
    return result;
  });
}

function setValueCases(): unknown[] {
  const out: unknown[] = [];

  // EOL switch + flush event + version + history + decorations.
  {
    const m = model('abc\ndef');
    const events: any[] = [];
    m.onDidChangeContent((e: any) => events.push(e));
    const decorationIds = m.deltaDecorations(
      [],
      [{ range: new Range(1, 1, 1, 2), options: {} }]
    );
    m.pushEditOperations(
      null,
      [{ range: new Range(1, 1, 1, 2), text: 'Z' }],
      null
    );
    const versionBefore = m.getVersionId();
    const canUndoBefore = m.canUndo();
    if (!canUndoBefore) {
      throw new Error('expected an undo element before setValue');
    }
    m.setValue('x\r\ny');
    const event = events[events.length - 1];
    out.push({
      name: 'setValue switches EOL, flushes, clears decorations and undo history',
      initial: 'abc\ndef',
      value: 'x\r\ny',
      versionBefore,
      canUndoBefore,
      expected: {
        versionId: m.getVersionId(),
        eol: m.getEOL(),
        value: m.getValue(),
        lines: m.getLinesContent(),
        canUndo: m.canUndo(),
        canRedo: m.canRedo(),
        decorationCount: m.getAllDecorations().length,
        oldDecorationRange: m.getDecorationRange(decorationIds[0]) ?? null,
        event: {
          isFlush: event.isFlush,
          isUndoing: event.isUndoing,
          isRedoing: event.isRedoing,
          versionId: event.versionId,
          changes: event.changes.map((c: any) => ({
            range: rangeArr(c.range),
            rangeOffset: c.rangeOffset,
            rangeLength: c.rangeLength,
            text: c.text,
          })),
        },
      },
    });
    m.dispose();
  }

  // BOM handling.
  {
    const m = model('abc');
    m.setValue('\uFEFFHello');
    const token = m.getVersionId();
    const reads: (string | null)[] = [];
    const snap = m.createSnapshot(true);
    let chunk = snap.read();
    while (chunk !== null) {
      reads.push(chunk);
      chunk = snap.read();
    }
    reads.push(null);
    out.push({
      name: 'setValue detects BOM of the replacement text',
      initial: 'abc',
      value: '\uFEFFHello',
      expected: {
        value: m.getValue(),
        valuePreserveBOM: m.getValue(undefined as any, true),
        lineContent: m.getLineContent(1),
        snapshotReads: reads,
        versionId: token,
      },
    });
    m.dispose();
  }

  // setValue(ITextSnapshot) — re-reads the content from a snapshot.
  {
    const m = model('abc\ndef');
    const snap = m.createSnapshot();
    m.setValue('replaced');
    m.setValue(snap);
    out.push({
      name: 'setValue accepts an ITextSnapshot',
      initial: 'abc\ndef',
      value: 'snapshot',
      expected: { value: m.getValue(), lines: m.getLinesContent() },
    });
    m.dispose();
  }

  return out;
}

// ---------------------------------------------------------------------------
// createSnapshot (textModel.test.ts)
// ---------------------------------------------------------------------------

function snapshotCases(): unknown[] {
  const out: unknown[] = [];
  const add = (
    name: string,
    text: string,
    preserveBOM = false,
    edits: { range: [number, number, number, number]; text: string }[] = []
  ) => {
    const m = model(text);
    for (const edit of edits) {
      m.applyEdits(
        [{ range: new Range(...edit.range), text: edit.text }],
        true
      );
    }
    const snap = m.createSnapshot(preserveBOM);
    const reads = readAll(snap);
    out.push({ name, text, preserveBOM, edits, reads });
    m.dispose();
  };

  add('empty file', '');
  add('file with BOM', '\uFEFFHello', true);
  add('regular file', 'My First Line\n\t\tMy Second Line\n    Third Line\n\n1');

  const lines: string[] = [];
  for (let i = 0; i < 1000; i++) {
    lines.push('Just some text that is a bit long such that it can consume some memory');
  }
  add('large file', lines.join('\n'));

  // Multi-piece model: edits create change-buffer pieces; the model-level
  // snapshot must coalesce pieces into chunks.
  add('multi-piece after edits', 'abcdef', false, [
    { range: [1, 4, 1, 4], text: 'X' },
    { range: [1, 8, 1, 8], text: 'Y' },
  ]);
  return out;
}

// ---------------------------------------------------------------------------
// getValueInRange / getValueLengthInRange / getCharacterCountInRange edge cases
// ---------------------------------------------------------------------------

function invalidRangeCases(): unknown[] {
  const out: unknown[] = [];
  const scenarios: { text: string; ranges: [number, number, number, number][] }[] = [
    {
      text: 'hello world!',
      ranges: [
        [0, 0, 0, 1],
        [0, 0, 99, 99],
        [1, 2, 2, 1000],
        [99, 99, 99, 99],
      ],
    },
    {
      text: 'a📚b',
      ranges: [
        [1, 1, 1, 3],
        [1, 2, 1, 2],
        [1, 3, 1, 3],
        [1, 2, 1, 4],
        [1, 4, 1, 4],
      ],
    },
  ];
  for (const { text, ranges } of scenarios) {
    const m = model(text);
    const rows = ranges.map(([sl, sc, el, ec]) => {
      const r = new Range(sl, sc, el, ec);
      return {
        range: [sl, sc, el, ec],
        value: m.getValueInRange(r),
        length: m.getValueLengthInRange(r),
        characterCount: m.getCharacterCountInRange(r),
      };
    });
    out.push({ text, rows });
    m.dispose();
  }
  return out;
}

function characterCountCases(): unknown[] {
  const out: unknown[] = [];
  const texts = ['a📚b\r\nc📚d', 'a📚b\nc📚d'];
  const ranges: [number, number, number, number][] = [
    [1, 1, 1, 5],
    [1, 1, 1, 6],
    [1, 2, 1, 4],
    [1, 2, 1, 2],
    [1, 1, 2, 1],
    [1, 1, 2, 5],
    [2, 1, 2, 5],
  ];
  const eols: [string, number][] = [
    ['textDefined', EndOfLinePreference.TextDefined],
    ['lf', EndOfLinePreference.LF],
    ['crlf', EndOfLinePreference.CRLF],
  ];
  for (const text of texts) {
    const m = model(text);
    const rows: unknown[] = [];
    for (const [sl, sc, el, ec] of ranges) {
      const r = new Range(sl, sc, el, ec);
      for (const [name, pref] of eols) {
        rows.push({
          range: [sl, sc, el, ec],
          eol: name,
          characterCount: m.getCharacterCountInRange(r, pref),
          value: m.getValueInRange(r, pref),
        });
      }
    }
    out.push({ text, eol: m.getEOL(), results: rows });
    m.dispose();
  }
  return out;
}

// ---------------------------------------------------------------------------
// findMatches / findNextMatch / findPreviousMatch
// ---------------------------------------------------------------------------

const REGULAR_TEXT = [
  'This is some foo - bar text which contains foo and bar - as in Barcelona.',
  'Now it begins a word fooBar and now it is caps Foo-isn\'t this great?',
  'And here\'s a dull line with nothing interesting in it',
  'It is also interesting if it\'s part of a word like amazingFooBar',
  'Again nothing interesting here',
].join('\n');

interface FindCase {
  name: string;
  text: string;
  searchString: string;
  searchScope?: [number, number, number, number][] | null;
  isRegex: boolean;
  matchCase: boolean;
  wordSeparators: string | null;
  captureMatches: boolean;
  limitResultCount?: number;
}

function findMatchesCases(): unknown[] {
  const cases: FindCase[] = [
    // textModelSearch.test.ts: Simple find / Case sensitive find / Whole words.
    {
      name: 'Simple find',
      text: REGULAR_TEXT,
      searchString: 'foo',
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'Case sensitive find',
      text: REGULAR_TEXT,
      searchString: 'foo',
      isRegex: false,
      matchCase: true,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'Whole words find',
      text: REGULAR_TEXT,
      searchString: 'foo',
      isRegex: false,
      matchCase: false,
      wordSeparators: USUAL_WORD_SEPARATORS,
      captureMatches: false,
    },
    // Boundary regexes.
    {
      name: '/^/ find',
      text: REGULAR_TEXT,
      searchString: '^',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: '/$/ find',
      text: REGULAR_TEXT,
      searchString: '$',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: '/.*/ find',
      text: REGULAR_TEXT,
      searchString: '.*',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: '/^$/ find',
      text: [
        'This is some foo - bar text which contains foo and bar - as in Barcelona.',
        '',
        'And here\'s a dull line with nothing interesting in it',
        '',
        'Again nothing interesting here',
      ].join('\n'),
      searchString: '^$',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    // Multiline regex search.
    {
      name: 'multiline find 1',
      text: [
        'Just some text text',
        'Just some text text',
        'some text again',
        'again some text',
      ].join('\n'),
      searchString: 'text\\n',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'multiline find 2',
      text: [
        'Just some text text',
        'Just some text text',
        'some text again',
        'again some text',
      ].join('\n'),
      searchString: 'text\\nJust',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'multiline find 3',
      text: [
        'Just some text text',
        'Just some text text',
        'some text again',
        'again some text',
      ].join('\n'),
      searchString: '\\nagain',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'multiline find 4',
      text: [
        'Just some text text',
        'Just some text text',
        'some text again',
        'again some text',
      ].join('\n'),
      searchString: '.*\\nJust.*\\n',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'multiline find with line beginning regex',
      text: ['if', 'else', '', 'if', 'else'].join('\n'),
      searchString: '^if\\nelse',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'findMatches with capturing matches',
      text: 'one line line\ntwo line\nthree',
      searchString: '(l(in)e)',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: 'findMatches multiline with capturing matches',
      text: 'one line line\ntwo line\nthree',
      searchString: '(l(in)e)\\n',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: '\\n matches \\r\\n',
      text: 'a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni',
      searchString: 'g\\nh\\n',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: '\\r can never be found',
      text: 'a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni',
      searchString: '\\r\\n',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    // Empty / invalid patterns.
    {
      name: 'empty search string',
      text: 'abc',
      searchString: '',
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'invalid regex',
      text: 'abc',
      searchString: '(',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    // Scoped searches (line-aligned; see README for the buffer fast-path quirk
    // that only shows up when a non-regex scope ends mid-line).
    {
      name: 'scoped search: single line-aligned range',
      text: 'abc abc\nABC abc\nfoo bar foo',
      searchString: 'abc',
      searchScope: [[1, 1, 2, 8]],
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'scoped search: two adjacent line-aligned ranges',
      text: 'abc abc\nABC abc\nfoo bar foo',
      searchString: 'abc',
      searchScope: [
        [1, 1, 1, 4],
        [1, 5, 2, 8],
      ],
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'scoped search: intersecting ranges are merged',
      text: 'abc abc\nABC abc\nfoo bar foo',
      searchString: 'foo',
      searchScope: [
        [2, 1, 3, 8],
        [3, 1, 3, 12],
      ],
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'scoped search: regex path',
      text: 'abc abc\nABC abc\nfoo bar foo',
      searchString: 'a.c',
      searchScope: [[1, 1, 2, 5]],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'limitResultCount',
      text: 'abc abc\nABC abc\nfoo bar foo',
      searchString: 'abc',
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
      limitResultCount: 2,
    },
    // Anchors and word boundaries must use whole-line context (the Dart port
    // scans with `allMatches` over the whole text so `^`/`\b` do not reset at
    // the scan cursor).
    {
      name: 'line-start anchored regex keeps line context',
      text: 'abc\ndef\nabc',
      searchString: '^a',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'word boundary regex keeps preceding context',
      text: 'xabc abc\nabc',
      searchString: '\\babc',
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
  ];

  return cases.map((c) => {
    const m = model(c.text);
    const scope =
      c.searchScope == null
        ? null
        : c.searchScope.map(([a, b, d, e]) => new Range(a, b, d, e));
    const matches = m.findMatches(
      c.searchString,
      scope as any,
      c.isRegex,
      c.matchCase,
      c.wordSeparators,
      c.captureMatches,
      c.limitResultCount ?? 999
    );
    m.dispose();
    return {
      ...c,
      expected: matchesToJson(matches),
    };
  });
}

function findNextPrevCases(): unknown {
  const scenarios: {
    name: string;
    text: string;
    searchString: string;
    start: [number, number];
    isRegex: boolean;
    matchCase: boolean;
    wordSeparators: string | null;
    captureMatches: boolean;
  }[] = [
    {
      name: 'simple non-regex next/prev',
      text: 'foo bar foo\nbaz foo',
      searchString: 'foo',
      start: [1, 2],
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'simple non-regex wrap around',
      text: 'abc abc\nABC abc',
      searchString: 'abc',
      start: [1, 9],
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'non-regex previous wraps',
      text: 'abc abc\nABC abc',
      searchString: 'abc',
      start: [1, 1],
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'findNextMatch with capturing matches',
      text: 'one line line\ntwo line\nthree',
      searchString: '(l(in)e)',
      start: [1, 1],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: 'findPreviousMatch with capturing matches',
      text: 'one line line\ntwo line\nthree',
      searchString: '(l(in)e)',
      start: [1, 1],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: 'findNextMatch multiline with capturing matches',
      text: 'one line line\ntwo line\nthree',
      searchString: '(l(in)e)\\n',
      start: [1, 1],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: 'findPreviousMatch multiline with capturing matches',
      text: 'one line line\ntwo line\nthree',
      searchString: '(l(in)e)\\n',
      start: [1, 1],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: '\\n matches \\r\\n next',
      text: 'a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni',
      searchString: 'h\\n',
      start: [1, 1],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: true,
    },
    {
      name: 'invalid regex next/prev',
      text: 'abc',
      searchString: '(',
      start: [1, 1],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'out-of-range start is validated',
      text: 'foo bar foo\nbaz foo',
      searchString: 'foo',
      start: [99, 99],
      isRegex: false,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
    {
      name: 'line-start anchored regex next/prev',
      text: 'abc\ndef\nabc',
      searchString: '^a',
      start: [1, 2],
      isRegex: true,
      matchCase: false,
      wordSeparators: null,
      captureMatches: false,
    },
  ];
  return scenarios.map((s) => {
    const m = model(s.text);
    const start = new Position(s.start[0], s.start[1]);
    const next = m.findNextMatch(
      s.searchString,
      start,
      s.isRegex,
      s.matchCase,
      s.wordSeparators as any,
      s.captureMatches
    );
    const prev = m.findPreviousMatch(
      s.searchString,
      start,
      s.isRegex,
      s.matchCase,
      s.wordSeparators as any,
      s.captureMatches
    );
    m.dispose();
    return {
      ...s,
      expectedNext: findMatchToJson(next),
      expectedPrevious: findMatchToJson(prev),
    };
  });
}

// ---------------------------------------------------------------------------
// EOL changes, alternative version, and undo/redo interplay
// ---------------------------------------------------------------------------

function compareRangeArr(a: number[], b: number[]): number {
  for (let i = 0; i < 4; i++) {
    if (a[i] !== b[i]) return a[i] - b[i];
  }
  return 0;
}

function strcmp(a: string, b: string): number {
  if (a === b) return 0;
  return a < b ? -1 : 1;
}

const EOL_LF = EndOfLineSequence.LF;
const EOL_CRLF = EndOfLineSequence.CRLF;

function contentEventToJson(e: any): unknown {
  return {
    changes: e.changes.map((c: any) => ({
      range: rangeArr(c.range),
      rangeOffset: c.rangeOffset,
      rangeLength: c.rangeLength,
      text: c.text,
    })),
    eol: e.eol,
    versionId: e.versionId,
    isUndoing: e.isUndoing,
    isRedoing: e.isRedoing,
    isFlush: e.isFlush,
    isEolChange: e.isEolChange,
  };
}

function stateOf(m: any): unknown {
  return {
    eol: m.getEOL(),
    endOfLineSequence: m.getEndOfLineSequence(),
    versionId: m.getVersionId(),
    alternativeVersionId: m.getAlternativeVersionId(),
    value: m.getValue(),
    lines: m.getLinesContent(),
    canUndo: m.canUndo(),
    canRedo: m.canRedo(),
  };
}

function eolSwitchCases(): unknown[] {
  const scenarios: {
    name: string;
    text: string;
    steps: { label: string; eol: number }[];
  }[] = [
    {
      name: 'setEOL switches LF to CRLF and emits an isEolChange event',
      text: 'abc\ndef',
      steps: [
        { label: 'setEOL(CRLF)', eol: EOL_CRLF },
        { label: 'setEOL(CRLF) again', eol: EOL_CRLF },
        { label: 'setEOL(LF)', eol: EOL_LF },
      ],
    },
    {
      name: 'setEOL switches CRLF to LF',
      text: 'a\r\nb\r\nc',
      steps: [
        { label: 'setEOL(LF)', eol: EOL_LF },
        { label: 'setEOL(LF) again', eol: EOL_LF },
      ],
    },
    {
      name: 'setEOL on a single-line document',
      text: 'abc',
      steps: [{ label: 'setEOL(CRLF)', eol: EOL_CRLF }],
    },
    {
      name: 'setEOL normalizes mixed EOLs to LF',
      text: 'a\r\nb\nc',
      steps: [{ label: 'setEOL(LF)', eol: EOL_LF }],
    },
  ];

  return scenarios.map(({ name, text, steps }) => {
    const m = model(text);
    const events: any[] = [];
    m.onDidChangeContent((e: any) => events.push(e));
    const initial = stateOf(m);
    const recorded: unknown[] = [];
    for (const step of steps) {
      events.length = 0;
      m.setEOL(step.eol);
      recorded.push({
        label: step.label,
        eol: step.eol,
        state: stateOf(m),
        events: events.map(contentEventToJson),
      });
    }
    m.dispose();
    return { name, text, initial, steps: recorded };
  });
}

function eolDecorationCases(): unknown {
  const LINE1 = 'My First Line';
  const LINE2 = '\t\tMy Second Line';
  const LINE3 = '    Third Line';
  const LINE4 = '';
  const LINE5 = '1';
  const text =
    LINE1 + '\r\n' + LINE2 + '\n' + LINE3 + '\n' + LINE4 + '\r\n' + LINE5;

  const m = model(text);
  const specs: any[] = [];
  for (let i = 0; i < 9; i++) {
    specs.push({
      range: new Range(1, 2 + i, 4, 1),
      options: { description: 'test', className: 'myType' + (i + 1) },
    });
  }
  const ids = m.deltaDecorations([], specs);
  m.applyEdits([{ range: new Range(1, 1, 1, 1), text: 'x' }]);
  const afterFirstEdit = ids.map((id: string) => ({
    className: m.getDecorationOptions(id)!.className,
    range: rangeArr(m.getDecorationRange(id)!),
  }));
  m.setEOL(EOL_CRLF);
  m.applyEdits([{ range: new Range(1, 1, 1, 1), text: 'x' }]);
  const afterEolAndSecondEdit = ids.map((id: string) => ({
    className: m.getDecorationOptions(id)!.className,
    range: rangeArr(m.getDecorationRange(id)!),
  }));
  const sorted = m
    .getAllDecorations()
    .map((d: any) => ({
      range: rangeArr(d.range),
      className: d.options.className,
    }))
    .sort(
      (a: any, b: any) =>
        compareRangeArr(a.range, b.range) ||
        strcmp(String(a.className), String(b.className))
    );
  m.dispose();
  return {
    name: 'decorations are updated when changing EOL (modelDecorations.test.ts)',
    text,
    afterFirstEdit,
    afterEolAndSecondEdit,
    allSorted: sorted,
  };
}

function eolUndoRedoCases(): unknown[] {
  const cases: unknown[] = [];

  // 1. edit + pushEOL + edit fold into one group; a later edit is its own
  // group; undo/redo walks both, restoring the group EOL.
  {
    const m = model('abc\ndef');
    const events: any[] = [];
    m.onDidChangeContent((e: any) => events.push(e));
    const steps: any[] = [{ label: 'initial', state: stateOf(m), events: [] }];
    const record = (label: string) => {
      steps.push({
        label,
        state: stateOf(m),
        events: events.map(contentEventToJson),
      });
      events.length = 0;
    };
    m.pushEditOperations(
      null,
      [{ range: new Range(1, 1, 1, 2), text: 'X' }],
      null
    );
    record('pushEditOperations insert X at 1:1');
    m.pushEOL(EOL_CRLF);
    record('pushEOL(CRLF)');
    m.pushEditOperations(
      null,
      [{ range: new Range(2, 1, 2, 2), text: 'Y' }],
      null
    );
    record('pushEditOperations replace d with Y at 2:1');
    m.pushStackElement();
    record('pushStackElement closes group A');
    m.pushEditOperations(
      null,
      [{ range: new Range(1, 1, 1, 1), text: 'Z' }],
      null
    );
    record('pushEditOperations insert Z at 1:1');
    m.pushStackElement();
    record('pushStackElement closes group B');
    m.undo();
    record('undo group B');
    m.undo();
    record('undo group A');
    m.redo();
    record('redo group A');
    m.redo();
    record('redo group B');
    m.dispose();
    cases.push({ name: 'pushEOL groups with undo/redo', steps });
  }

  // 2. pushEOL alone is its own undo group.
  {
    const m = model('a\nb');
    const events: any[] = [];
    m.onDidChangeContent((e: any) => events.push(e));
    const steps: any[] = [];
    const record = (label: string) => {
      steps.push({
        label,
        state: stateOf(m),
        events: events.map(contentEventToJson),
      });
      events.length = 0;
    };
    m.pushEditOperations(
      null,
      [{ range: new Range(1, 1, 1, 2), text: 'X' }],
      null
    );
    record('edit insert X at 1:1');
    m.pushStackElement();
    record('pushStackElement');
    m.pushEOL(EOL_CRLF);
    record('pushEOL(CRLF)');
    m.undo();
    record('undo');
    m.redo();
    record('redo');
    m.dispose();
    cases.push({ name: 'pushEOL alone is its own undo group', steps });
  }

  // 3. direct setEOL is not on the undo stack; undoing the previous edit
  // restores that element's beforeEOL.
  {
    const m = model('a\nb');
    const events: any[] = [];
    m.onDidChangeContent((e: any) => events.push(e));
    const steps: any[] = [];
    const record = (label: string) => {
      steps.push({
        label,
        state: stateOf(m),
        events: events.map(contentEventToJson),
      });
      events.length = 0;
    };
    m.pushEditOperations(
      null,
      [{ range: new Range(1, 1, 1, 2), text: 'X' }],
      null
    );
    record('edit insert X at 1:1');
    m.pushStackElement();
    record('pushStackElement');
    m.setEOL(EOL_CRLF);
    record('setEOL(CRLF) direct');
    m.undo();
    record('undo edit (restores stack EOL)');
    m.redo();
    record('redo edit');
    m.dispose();
    cases.push({ name: 'direct setEOL is not on the undo stack', steps });
  }

  // 4. direct setEOL before an edit: the edit captures the new EOL, so undo
  // leaves the EOL alone.
  {
    const m = model('a\nb');
    const events: any[] = [];
    m.onDidChangeContent((e: any) => events.push(e));
    const steps: any[] = [];
    const record = (label: string) => {
      steps.push({
        label,
        state: stateOf(m),
        events: events.map(contentEventToJson),
      });
      events.length = 0;
    };
    m.setEOL(EOL_CRLF);
    record('setEOL(CRLF) direct');
    m.pushEditOperations(
      null,
      [{ range: new Range(1, 1, 1, 2), text: 'X' }],
      null
    );
    record('edit insert X at 1:1');
    m.pushStackElement();
    record('pushStackElement');
    m.undo();
    record('undo edit');
    m.redo();
    record('redo edit');
    m.dispose();
    cases.push({
      name: 'direct setEOL before an edit is captured as the element EOL',
      steps,
    });
  }

  return cases;
}

function alternativeVersionCases(): unknown {
  const m = model('abc');
  const steps: unknown[] = [];
  const record = (label: string) =>
    steps.push({
      label,
      versionId: m.getVersionId(),
      alternativeVersionId: m.getAlternativeVersionId(),
      value: m.getValue(),
      eol: m.getEOL(),
      canUndo: m.canUndo(),
      canRedo: m.canRedo(),
    });

  record('initial');
  m.pushEditOperations(
    null,
    [{ range: new Range(1, 1, 1, 1), text: 'A' }],
    null
  );
  record('edit A');
  m.pushStackElement();
  m.pushEditOperations(
    null,
    [{ range: new Range(1, 1, 1, 1), text: 'B' }],
    null
  );
  record('edit B');
  m.pushStackElement();
  m.undo();
  record('undo B');
  m.undo();
  record('undo A');
  m.redo();
  record('redo A');
  m.redo();
  record('redo B');
  m.pushEditOperations(
    null,
    [{ range: new Range(1, 1, 1, 1), text: 'C' }],
    null
  );
  record('edit C after redo');
  m.pushStackElement();
  m.undo();
  record('undo C');
  m.pushEditOperations(
    null,
    [{ range: new Range(1, 1, 1, 1), text: 'D' }],
    null
  );
  record('edit D after undo (clears redo)');
  m.pushStackElement();
  m.setEOL(EOL_CRLF);
  record('setEOL(CRLF)');
  m.setValue('zzz\nyyy');
  record('setValue');
  m.dispose();
  return { steps };
}

// ---------------------------------------------------------------------------
// Model options, detectIndentation, getFormattingOptions
// ---------------------------------------------------------------------------

function optionToJson(o: any): unknown {
  return {
    tabSize: o.tabSize,
    indentSize: o.indentSize,
    originalIndentSize: o.originalIndentSize,
    insertSpaces: o.insertSpaces,
    defaultEOL: o.defaultEOL,
    trimAutoWhitespace: o.trimAutoWhitespace,
  };
}

function optionChangeToJson(e: any): unknown {
  if (!e) return null;
  return {
    tabSize: e.tabSize,
    indentSize: e.indentSize,
    insertSpaces: e.insertSpaces,
    trimAutoWhitespace: e.trimAutoWhitespace,
  };
}

const NORMALIZE_INPUTS = ['\t', '    ', '  ', ' a', '\ta', '    a', ' \t    a'];

function normalizeOutputs(m: any): unknown[] {
  return NORMALIZE_INPUTS.map((input) => ({
    input,
    expected: m.normalizeIndentation(input),
  }));
}

function optionCreationCases(): unknown[] {
  const scenarios: {
    name: string;
    text: string;
    options: Record<string, unknown>;
  }[] = [
    { name: 'defaults', text: 'some text', options: {} },
    {
      name: 'tabSize 2 with indentSize tabSize',
      text: 'some text',
      options: { tabSize: 2, indentSize: 'tabSize' },
    },
    {
      name: 'tabSize 2 keeps numeric indentSize 4',
      text: 'some text',
      options: { tabSize: 2 },
    },
    { name: 'indentSize 3', text: 'some text', options: { indentSize: 3 } },
    {
      name: 'insertSpaces false',
      text: 'some text',
      options: { insertSpaces: false },
    },
    {
      name: 'trimAutoWhitespace false',
      text: 'some text',
      options: { trimAutoWhitespace: false },
    },
    {
      name: 'tabSize 1 and indentSize tabSize',
      text: 'some text',
      options: { tabSize: 1, indentSize: 'tabSize' },
    },
    {
      name: 'tabSize 0 clamps to 1 (indentSize tabSize follows)',
      text: 'some text',
      options: { tabSize: 0, indentSize: 'tabSize' },
    },
    {
      name: 'indentSize 0 clamps to 1',
      text: 'some text',
      options: { indentSize: 0 },
    },
    {
      name: 'detectIndentation on 2-space text',
      text: 'a\n  b\n  c',
      options: { detectIndentation: true },
    },
    {
      name: 'detectIndentation on tab-indented text',
      text: 'a\n\tb\n\tc',
      options: { detectIndentation: true },
    },
    {
      name: 'defaultEOL CRLF',
      text: 'some text',
      options: { defaultEOL: 2 },
    },
  ];
  return scenarios.map(({ name, text, options }) => {
    const m = model(text, options);
    const out = {
      name,
      text,
      options,
      resolved: optionToJson(m.getOptions()),
      formatting: m.getFormattingOptions(),
      normalize: normalizeOutputs(m),
    };
    m.dispose();
    return out;
  });
}

function optionUpdateCases(): unknown[] {
  const scenarios: {
    name: string;
    options: Record<string, unknown>;
    updates: Record<string, unknown>[];
  }[] = [
    {
      name: 'tabSize update follows indentSize tabSize',
      options: { tabSize: 2, indentSize: 'tabSize' },
      updates: [{ tabSize: 4 }, { tabSize: 4 }],
    },
    {
      name: 'indentSize update',
      options: {},
      updates: [{ indentSize: 2 }, { indentSize: 2 }],
    },
    {
      name: 'insertSpaces and tabSize update in one call',
      options: {},
      updates: [{ insertSpaces: false, tabSize: 2 }],
    },
    { name: 'empty update is a no-op', options: {}, updates: [{}] },
    {
      name: 'same values are a no-op',
      options: { insertSpaces: false },
      updates: [{ insertSpaces: false }],
    },
    {
      name: 'trimAutoWhitespace update',
      options: {},
      updates: [{ trimAutoWhitespace: false }],
    },
    {
      name: 'indentSize update leaves tabSize tracking',
      options: { tabSize: 2, indentSize: 'tabSize' },
      updates: [{ indentSize: 3 }, { tabSize: 5 }],
    },
    {
      name: 'tabSize update when indentSize is numeric',
      options: { tabSize: 2, indentSize: 3 },
      updates: [{ tabSize: 5 }],
    },
    {
      name: 'indentSize: tabSize re-enables tracking',
      options: { tabSize: 2, indentSize: 3 },
      updates: [{ indentSize: 'tabSize' }, { tabSize: 6 }],
    },
    {
      name: 'update then normalizeIndentation uses new options',
      options: {},
      updates: [
        { indentSize: 2, insertSpaces: true },
        { insertSpaces: false, tabSize: 4, indentSize: 4 },
      ],
    },
  ];

  return scenarios.map(({ name, options, updates }) => {
    const m = model('', options);
    const events: any[] = [];
    m.onDidChangeOptions((e: any) => events.push(e));
    const initial = {
      resolved: optionToJson(m.getOptions()),
      formatting: m.getFormattingOptions(),
    };
    const steps: unknown[] = [];
    for (const update of updates) {
      events.length = 0;
      m.updateOptions(update as any);
      steps.push({
        update,
        resolved: optionToJson(m.getOptions()),
        formatting: m.getFormattingOptions(),
        events: events.map(optionChangeToJson),
        normalize: normalizeOutputs(m),
      });
    }
    m.dispose();
    return { name, options, initial, steps };
  });
}

function detectIndentationMethodCases(): unknown[] {
  const scenarios: {
    name: string;
    text: string;
    options: Record<string, unknown>;
    calls: { insertSpaces: boolean; tabSize: number }[];
  }[] = [
    {
      name: 'detects 2-space indentation',
      text: 'a\n  b\n  c',
      options: {},
      calls: [{ insertSpaces: true, tabSize: 4 }],
    },
    {
      name: 'detects tabs',
      text: 'a\n\tb\n\tc',
      options: {},
      calls: [
        { insertSpaces: true, tabSize: 4 },
        { insertSpaces: false, tabSize: 4 },
      ],
    },
    {
      name: 'no clues uses the passed defaults',
      text: 'a\nb\nc',
      options: {},
      calls: [{ insertSpaces: false, tabSize: 3 }],
    },
    {
      name: 'calling again with the same resolved options is a no-op',
      text: 'a\n  b\n  c',
      options: {},
      calls: [
        { insertSpaces: true, tabSize: 4 },
        { insertSpaces: true, tabSize: 4 },
      ],
    },
    {
      name: 'overrides a numeric indentSize',
      text: 'a\n    b\n    c',
      options: { indentSize: 2 },
      calls: [{ insertSpaces: true, tabSize: 4 }],
    },
  ];
  return scenarios.map(({ name, text, options, calls }) => {
    const m = model(text, options);
    const events: any[] = [];
    m.onDidChangeOptions((e: any) => events.push(e));
    const initial = {
      resolved: optionToJson(m.getOptions()),
      formatting: m.getFormattingOptions(),
    };
    const steps: unknown[] = [];
    for (const call of calls) {
      events.length = 0;
      m.detectIndentation(call.insertSpaces, call.tabSize);
      steps.push({
        call,
        resolved: optionToJson(m.getOptions()),
        formatting: m.getFormattingOptions(),
        events: events.map(optionChangeToJson),
      });
    }
    m.dispose();
    return { name, text, options, initial, steps };
  });
}

function guessIndentationCases(): unknown[] {
  const scenarios: { name: string; lines: string[] }[] = [
    { name: 'no clues', lines: ['x', 'x', 'x', 'x', 'x', 'x', 'x'] },
    {
      name: 'no spaces, 1xTAB',
      lines: ['\tx', 'x', 'x', 'x', 'x', 'x', 'x'],
    },
    {
      name: '1x2',
      lines: ['  x', 'x', 'x', 'x', 'x', 'x', 'x'],
    },
    {
      name: '7xTAB',
      lines: ['\tx', '\tx', '\tx', '\tx', '\tx', '\tx', '\tx'],
    },
    {
      name: '4x2, 4xTAB',
      lines: ['\tx', '  x', '\tx', '  x', '\tx', '  x', '\tx', '  x'],
    },
    {
      name: '4x1, 4xTAB',
      lines: ['\tx', ' x', '\tx', ' x', '\tx', ' x', '\tx', ' x'],
    },
    {
      name: '4x2, 5xTAB',
      lines: ['\tx', '\tx', '  x', '\tx', '  x', '\tx', '  x', '\tx', '  x'],
    },
    {
      name: '1x2, 5xTAB',
      lines: ['\tx', '\tx', 'x', '\tx', 'x', '\tx', 'x', '\tx', '  x'],
    },
    {
      name: '1x4, 5xTAB',
      lines: ['\tx', '\tx', 'x', '\tx', 'x', '\tx', 'x', '\tx', '    x'],
    },
    {
      name: '1x2, 1x4, 5xTAB',
      lines: ['\tx', '\tx', 'x', '\tx', 'x', '\tx', '  x', '\tx', '    x'],
    },
    {
      name: '7x1 - 1 space is never guessed as an indentation',
      lines: ['x', ' x', ' x', ' x', ' x', ' x', ' x', ' x'],
    },
    {
      name: '1x10, 6x1',
      lines: ['x', '          x', ' x', ' x', ' x', ' x', ' x', ' x'],
    },
    {
      name: "whitespace lines don't count",
      lines: [
        '',
        '  ',
        '    ',
        '      ',
        '        ',
        '          ',
        '            ',
        '              ',
      ],
    },
    {
      name: '6x3, 3x4',
      lines: [
        'x',
        '   x',
        '   x',
        '    x',
        'x',
        '   x',
        '   x',
        '    x',
        'x',
        '   x',
        '   x',
        '    x',
      ],
    },
    {
      name: '6x5, 3x4',
      lines: [
        'x',
        '     x',
        '     x',
        '    x',
        'x',
        '     x',
        '     x',
        '    x',
        'x',
        '     x',
        '     x',
        '    x',
      ],
    },
    {
      name: '6x7, 1x5, 2x4',
      lines: [
        'x',
        '       x',
        '       x',
        '     x',
        'x',
        '       x',
        '       x',
        '    x',
        'x',
        '       x',
        '       x',
        '    x',
      ],
    },
    {
      name: '8x2',
      lines: ['x', '  x', '  x', '  x', '  x', 'x', '  x', '  x', '  x', '  x'],
    },
    {
      name: '8x2 (second)',
      lines: [
        'x',
        '  x',
        '  x',
        'x',
        '  x',
        '  x',
        'x',
        '  x',
        '  x',
        'x',
        '  x',
        '  x',
      ],
    },
    {
      name: '4x2, 4x4',
      lines: [
        'x',
        '  x',
        '    x',
        'x',
        '  x',
        '    x',
        'x',
        '  x',
        '    x',
        'x',
        '  x',
        '    x',
      ],
    },
    {
      name: '6x2, 3x4',
      lines: [
        'x',
        '  x',
        '  x',
        '    x',
        'x',
        '  x',
        '  x',
        '    x',
        'x',
        '  x',
        '  x',
        '    x',
      ],
    },
    {
      name: '4x2, 4x4 (second)',
      lines: [
        'x',
        '  x',
        '  x',
        '    x',
        '    x',
        'x',
        '  x',
        '  x',
        '    x',
        '    x',
      ],
    },
    {
      name: '2x2, 4x4',
      lines: ['x', '  x', '    x', '    x', 'x', '  x', '    x', '    x'],
    },
    {
      name: '8x4',
      lines: [
        'x',
        '    x',
        '    x',
        'x',
        '    x',
        '    x',
        'x',
        '    x',
        '    x',
        'x',
        '    x',
        '    x',
      ],
    },
    {
      name: '2x2, 4x4, 2x6',
      lines: [
        'x',
        '  x',
        '    x',
        '    x',
        '      x',
        'x',
        '  x',
        '    x',
        '    x',
        '      x',
      ],
    },
    {
      name: '1x2, 2x4, 2x6, 1x8',
      lines: [
        'x',
        '  x',
        '    x',
        '    x',
        '      x',
        '      x',
        '        x',
      ],
    },
    {
      name: '6x4, 2x5, 2x8',
      lines: [
        'x',
        '    x',
        '    x',
        '    x',
        '     x',
        '        x',
        'x',
        '    x',
        '    x',
        '    x',
        '     x',
        '        x',
      ],
    },
    {
      name: '3x4, 1x5, 2x8',
      lines: [
        'x',
        '    x',
        '    x',
        '    x',
        '     x',
        '        x',
        '        x',
      ],
    },
    {
      name: '6x4, 2x5, 4x8',
      lines: [
        'x',
        'x',
        '    x',
        '    x',
        '     x',
        '        x',
        '        x',
        'x',
        'x',
        '    x',
        '    x',
        '     x',
        '        x',
        '        x',
      ],
    },
    {
      name: '5x1, 2x0, 1x3, 2x4',
      lines: [
        'x',
        ' x',
        ' x',
        ' x',
        ' x',
        ' x',
        'x',
        '   x',
        '    x',
        '    x',
      ],
    },
    {
      name: 'mixed whitespace 1',
      lines: ['\t x', ' \t x', '\tx'],
    },
    {
      name: 'mixed whitespace 2',
      lines: ['\tx', '\t    x'],
    },
    {
      name: 'issue #44991: wrong indentation size auto-detection',
      lines: [
        'a = 10             # 0 space indent',
        'b = 5              # 0 space indent',
        'if a > 10:         # 0 space indent',
        '    a += 1         # 4 space indent      delta 4 spaces',
        '    if b > 5:      # 4 space indent',
        '        b += 1     # 8 space indent      delta 4 spaces',
        '        b += 1     # 8 space indent',
        '        b += 1     # 8 space indent',
        '# comment line 1   # 0 space indent      delta 8 spaces',
        '# comment line 2   # 0 space indent',
        '# comment line 3   # 0 space indent',
        '        b += 1     # 8 space indent      delta 8 spaces',
        '        b += 1     # 8 space indent',
        '        b += 1     # 8 space indent',
      ],
    },
    {
      name: 'issue #55818: broken indentation detection',
      lines: [
        '',
        '/* REQUIRE */',
        '',
        "const foo = require ( 'foo' ),",
        "      bar = require ( 'bar' );",
        '',
        '/* MY FN */',
        '',
        'function myFn () {',
        '',
        '  const asd = 1,',
        '        dsa = 2;',
        '',
        '  return bar ( foo ( asd ) );',
        '',
        '}',
        '',
        '/* EXPORT */',
        '',
        'module.exports = myFn;',
        '',
      ],
    },
    {
      name: 'issue #70832: broken indentation detection',
      lines: [
        'x',
        'x',
        'x',
        'x',
        '\tx',
        '\t\tx',
        '    x',
        '\t\tx',
        '\tx',
        '\t\tx',
        '\tx',
        '\tx',
        '\tx',
        '\tx',
        'x',
      ],
    },
    {
      name: 'issue #62143: broken indentation detection (1)',
      lines: ['x', 'x', '  x', '  x'],
    },
    {
      name: 'issue #62143: broken indentation detection (2)',
      lines: ['x', '  - item2', '  - item3'],
    },
    {
      name: 'issue #62143: broken indentation detection (3)',
      lines: ['x x', '  x', '  x'],
    },
    {
      name: 'issue #62143: broken indentation detection (4)',
      lines: ['x x', '  x', '  x', '    x'],
    },
    {
      name: 'issue #62143: broken indentation detection (5)',
      lines: ['<!--test1.md -->', '- item1', '  - item2', '    - item3'],
    },
    {
      name: 'issue #84217: broken indentation detection (1)',
      lines: ['def main():', "    print('hello')"],
    },
    {
      name: 'issue #84217: broken indentation detection (2)',
      lines: [
        'def main():',
        "    with open('foo') as fp:",
        '        print(fp.read())',
      ],
    },
    {
      name: 'issue #65668: YAML file indented with 2 spaces',
      lines: [
        'version: 2',
        '',
        'jobs:',
        '  build:',
        '    docker:',
        '      - circleci/golang:1.11',
        '',
        '  environment:',
        '    TEST_RESULTS: /tmp/test-results',
        '',
        '  steps:',
        '    - checkout',
        '    - run: mkdir -p $TEST_RESULTS',
        '',
        '    - restore_cache:',
        '        keys:',
        '          - v1-pkg-cache',
        '',
        '    - run:',
        '        name: dep ensure',
        '        command: dep ensure -v',
        '',
        '    - run:',
        '        name: Run unit tests',
        '        command: |',
        '          trap "go-junit-report <${TEST_RESULTS}/go-test.out > ${TEST_RESULTS}/go-test-report.xml" EXIT',
        '          go test -v ./... | tee ${TEST_RESULTS}/go-test.out',
        '',
        '    - run:',
        '        name: Build',
        '        command: go build -v',
        '',
        '    - save_cache:',
        '        key: v1-pkg-cache',
        '        paths:',
        '          - "/go/pkg"',
        '',
        '    - store_artifacts:',
        '        path: /tmp/test-results',
        '        destination: raw-test-output',
        '',
        '    - store_test_results:',
        '        path: /tmp/test-results',
      ],
    },
    {
      name: 'issue #249040: 4-space indent should win over 2-space when predominant',
      lines: [
        'function foo() {',
        '    let a = 1;',
        '    let b = 2;',
        '    if (true) {',
        '        console.log(a);',
        '        console.log(b);',
        '    }',
        '    const obj = {',
        '      x: 1,',
        '      y: 2',
        '    };',
        '    return obj;',
        '}',
      ],
    },
  ];

  const defaults = [
    { insertSpaces: true, tabSize: 13370 },
    { insertSpaces: false, tabSize: 13371 },
  ];

  return scenarios.map(({ name, lines }) => {
    const results = defaults.map((d) => {
      const m = model(lines.join('\n'), {
        detectIndentation: true,
        tabSize: d.tabSize,
        insertSpaces: d.insertSpaces,
      });
      const o = m.getOptions();
      const result = {
        defaults: d,
        insertSpaces: o.insertSpaces,
        tabSize: o.tabSize,
        indentSize: o.indentSize,
        originalIndentSize: o.originalIndentSize,
      };
      m.dispose();
      return result;
    });
    return { name, text: lines.join('\n'), results };
  });
}

// ---------------------------------------------------------------------------
// Model-level decoration API (modelDecorations.test.ts and TextModel)
// ---------------------------------------------------------------------------

function decorationOptionsToJson(o: any): unknown {
  if (!o) return null;
  return {
    description: o.description ?? null,
    className: o.className ?? null,
    glyphMarginClassName: o.glyphMarginClassName ?? null,
    lineNumberClassName: o.lineNumberClassName ?? null,
    stickiness: o.stickiness,
    collapseOnReplaceEdit: !!o.collapseOnReplaceEdit,
    isWholeLine: !!o.isWholeLine,
    showIfCollapsed: !!o.showIfCollapsed,
    zIndex: o.zIndex ?? 0,
    hoverMessage: o.hoverMessage ?? null,
    hoverMessageCopyContent: o.hoverMessageCopyContent ?? null,
    overviewRuler: o.overviewRuler
      ? {
          color: o.overviewRuler.color ?? '',
          darkColor: o.overviewRuler.darkColor ?? '',
          position: o.overviewRuler.position,
        }
      : null,
    minimap: o.minimap ? { position: o.minimap.position } : null,
    after: o.after
      ? {
          content: o.after.content ?? '',
          inlineClassName: o.after.inlineClassName ?? null,
          widthInEm: o.after.widthInEm ?? null,
        }
      : null,
    before: o.before
      ? {
          content: o.before.content ?? '',
          inlineClassName: o.before.inlineClassName ?? null,
          widthInEm: o.before.widthInEm ?? null,
        }
      : null,
    lineHeight: typeof o.lineHeight === 'number' ? o.lineHeight : null,
  };
}

function decorationToJson(d: any): any {
  return {
    ownerId: d.ownerId,
    range: rangeArr(d.range),
    options: decorationOptionsToJson(d.options),
  };
}

function sortedDecorations(decs: any[]): any[] {
  return decs.map(decorationToJson).sort((a: any, b: any) => {
    const rangeCmp = compareRangeArr(a.range, b.range);
    if (rangeCmp !== 0) return rangeCmp;
    const classCmp = strcmp(
      String(a.options.className ?? ''),
      String(b.options.className ?? '')
    );
    if (classCmp !== 0) return classCmp;
    const ownerCmp = a.ownerId - b.ownerId;
    if (ownerCmp !== 0) return ownerCmp;
    return strcmp(
      String(a.options.description ?? ''),
      String(b.options.description ?? '')
    );
  });
}

function decorationFlags(e: any): unknown {
  return {
    affectsMinimap: e.affectsMinimap,
    affectsOverviewRuler: e.affectsOverviewRuler,
    affectsGlyphMargin: e.affectsGlyphMargin,
    affectsLineNumber: e.affectsLineNumber,
  };
}

const DECORATION_SETUP_TEXT =
  'My First Line\r\n\t\tMy Second Line\n    Third Line\n\r\n1';

function decorationBasicCases(): unknown {
  const m = model(DECORATION_SETUP_TEXT);
  const specs: any[] = [
    {
      range: new Range(1, 1, 1, 2),
      options: { description: 'test', className: 'myType' },
    },
    {
      range: new Range(1, 2, 3, 2),
      options: { description: 'test', className: 'multi' },
    },
    {
      range: new Range(2, 1, 2, 3),
      options: {
        description: 'test',
        className: 'ruler',
        overviewRuler: { color: '#ff0000', position: 2 },
      },
    },
    {
      range: new Range(2, 1, 2, 2),
      options: { description: 'test', glyphMarginClassName: 'gm' },
    },
    {
      range: new Range(1, 1, 1, 2),
      options: { description: 'test', minimap: { position: 1 } },
    },
    {
      range: new Range(3, 1, 3, 2),
      options: { description: 'test', lineNumberClassName: 'ln' },
    },
    {
      range: new Range(1, 1, 1, 2),
      options: {
        description: 'test',
        className: 'whole-line',
        isWholeLine: true,
        zIndex: 5,
        showIfCollapsed: true,
        stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
        collapseOnReplaceEdit: true,
      },
    },
  ];
  const ids: string[] = m.deltaDecorations([], specs);
  const out = {
    name: 'create and query decorations',
    text: DECORATION_SETUP_TEXT,
    createdCount: ids.length,
    idsUnique: new Set(ids).size === ids.length,
    all: sortedDecorations(m.getAllDecorations()),
    line1: sortedDecorations(m.getLineDecorations(1)),
    line2: sortedDecorations(m.getLineDecorations(2)),
    line3: sortedDecorations(m.getLineDecorations(3)),
    line4: sortedDecorations(m.getLineDecorations(4)),
    line5: sortedDecorations(m.getLineDecorations(5)),
    line99: sortedDecorations(m.getLineDecorations(99)),
    lines1to2: sortedDecorations(m.getLinesDecorations(1, 2)),
    lines2to99: sortedDecorations(m.getLinesDecorations(2, 99)),
    lines0to0: sortedDecorations(m.getLinesDecorations(0, 0)),
    overviewRuler: sortedDecorations(m.getOverviewRulerDecorations()),
    margin: sortedDecorations(m.getAllMarginDecorations()),
    injectedText: sortedDecorations(m.getInjectedTextDecorations()),
    firstRange: rangeArr(m.getDecorationRange(ids[0])!),
    firstOptions: decorationOptionsToJson(m.getDecorationOptions(ids[0])),
    missingRange: m.getDecorationRange('does-not-exist') ?? null,
    missingOptions: decorationOptionsToJson(m.getDecorationOptions('does-not-exist')),
  };
  m.dispose();

  // Reuse ids positionally, then shrink.
  const m2 = model(
    [
      'This is a text',
      'That has multiple lines',
      'And is very friendly',
      'Towards testing',
    ].join('\n')
  );
  const initialSpecs: any[] = [
    {
      range: new Range(1, 1, 1, 2),
      options: { description: 'test', className: 'a' },
    },
    {
      range: new Range(1, 2, 1, 3),
      options: { description: 'test', className: 'b' },
    },
    {
      range: new Range(1, 3, 1, 4),
      options: { description: 'test', className: 'c' },
    },
  ];
  const initialIds = m2.deltaDecorations([], initialSpecs);
  const updatedSpecs: any[] = [
    {
      range: new Range(1, 2, 1, 3),
      options: { description: 'test', className: 'a' },
    },
    {
      range: new Range(1, 3, 1, 4),
      options: { description: 'test', className: 'b' },
    },
    {
      range: new Range(1, 4, 1, 5),
      options: { description: 'test', className: 'c' },
    },
  ];
  const updatedIds = m2.deltaDecorations(initialIds, updatedSpecs);
  const afterReuse = {
    name: 'reusing ids keeps them positionally',
    reused: updatedIds.map((id: string, i: number) => id === initialIds[i]),
    all: sortedDecorations(m2.getAllDecorations()),
  };
  const shrunkIds = m2.deltaDecorations(updatedIds, updatedSpecs.slice(0, 2));
  const afterShrink = {
    name: 'fewer new decorations than old ids deletes the extras',
    count: shrunkIds.length,
    all: sortedDecorations(m2.getAllDecorations()),
    deletedRange: m2.getDecorationRange(updatedIds[2]) ?? null,
  };
  const afterDeleteAll = m2.deltaDecorations(shrunkIds, []);
  const afterDelete = {
    name: 'deleting all decorations',
    ids: afterDeleteAll,
    count: m2.getAllDecorations().length,
    all: sortedDecorations(m2.getAllDecorations()),
  };
  m2.dispose();
  return { basic: out, afterReuse, afterShrink, afterDelete };
}

function decorationDeltaMatrixCases(): unknown[] {
  const text = [
    'This is a text',
    'That has multiple lines',
    'And is very friendly',
    'Towards testing',
  ];
  const run = (
    name: string,
    decorations: [string, number, number, number, number][],
    newDecorations: [string, number, number, number, number][]
  ) => {
    const m = model(text.join('\n'));
    const toSpec = (d: [string, number, number, number, number]) => ({
      range: new Range(d[1], d[2], d[3], d[4]),
      options: { description: 'test', className: d[0] },
    });
    const initialIds = m.deltaDecorations([], decorations.map(toSpec));
    const read = (ids: string[]) =>
      ids
        .map((id) => ({
          className: m.getDecorationOptions(id)?.className,
          range: rangeArr(m.getDecorationRange(id)!),
        }))
        .sort(
          (a, b) =>
            strcmp(String(a.className), String(b.className)) ||
            compareRangeArr(a.range, b.range)
        );
    const result = {
      name,
      decorations,
      newDecorations,
      initialIdsCount: initialIds.length,
      initialCountAfter: m.getAllDecorations().length,
      initial: read(initialIds),
    };
    const newIds = m.deltaDecorations(initialIds, newDecorations.map(toSpec));
    const out = {
      ...result,
      newIdsCount: newIds.length,
      newCountAfter: m.getAllDecorations().length,
      new: read(newIds),
    };
    m.dispose();
    return out;
  };

  return [
    run(
      'deltaDecorations 1',
      [
        ['a', 1, 1, 1, 2],
        ['b', 1, 1, 1, 15],
        ['c', 1, 1, 2, 1],
        ['d', 1, 1, 2, 24],
        ['e', 2, 1, 2, 24],
        ['f', 2, 1, 4, 16],
      ],
      [
        ['x', 1, 1, 1, 2],
        ['b', 1, 1, 1, 15],
        ['c', 1, 1, 2, 1],
        ['d', 1, 1, 2, 24],
        ['e', 2, 1, 2, 21],
        ['f', 2, 17, 4, 16],
      ]
    ),
    run(
      'deltaDecorations 2',
      [
        ['a', 1, 1, 1, 2],
        ['b', 1, 2, 1, 3],
        ['c', 1, 3, 1, 4],
        ['d', 1, 4, 1, 5],
        ['e', 1, 5, 1, 6],
      ],
      [
        ['a', 1, 2, 1, 3],
        ['b', 1, 3, 1, 4],
        ['c', 1, 4, 1, 5],
        ['d', 1, 5, 1, 6],
      ]
    ),
    run(
      'deltaDecorations 3',
      [
        ['a', 1, 1, 1, 2],
        ['b', 1, 2, 1, 3],
        ['c', 1, 3, 1, 4],
        ['d', 1, 4, 1, 5],
        ['e', 1, 5, 1, 6],
      ],
      []
    ),
  ];
}

function decorationAccessorCase(): unknown {
  const m = model('Hello world,\nHow are you?');
  // Force lazy decoration providers (e.g. bracket-pair colorization) to
  // initialise before the listener is attached; their one-time init fires a
  // decoration event that is not part of the accessor semantics under test.
  m.getAllDecorations();
  const events: any[] = [];
  m.onDidChangeDecorations((e: any) => events.push(decorationFlags(e)));
  const steps: any[] = [];
  const take = () => {
    const result = events.slice();
    events.length = 0;
    return result;
  };

  let addedId = '';
  const returnValue = m.changeDecorations((a: any) => {
    addedId = a.addDecoration(new Range(1, 1, 1, 3), {
      description: 'test',
      className: 'added',
    });
    return 42;
  });
  steps.push({
    label: 'addDecoration via changeDecorations',
    returnValue,
    addedIdIsString: typeof addedId === 'string',
    all: sortedDecorations(m.getAllDecorations()),
    events: take(),
  });

  const batchIds: string[] = m.changeDecorations((a: any) => [
    a.addDecoration(new Range(1, 2, 1, 5), {
      description: 'test',
      className: 'batch-ruler',
      overviewRuler: { color: '#ff0000' },
    }),
    a.addDecoration(new Range(2, 1, 2, 4), {
      description: 'test',
      className: 'batch-minimap',
      minimap: { position: 1 },
    }),
  ]);
  steps.push({
    label: 'two addDecoration calls in one callback',
    count: batchIds.length,
    all: sortedDecorations(m.getAllDecorations()),
    events: take(),
  });

  m.deltaDecorations([], []);
  m.changeDecorations((a: any) => a.deltaDecorations([], []));
  steps.push({
    label: 'no-op deltaDecorations and empty callback',
    events: take(),
  });

  steps.push({
    label: 'getDecorationOptions',
    options: decorationOptionsToJson(m.getDecorationOptions(addedId)),
  });

  m.changeDecorations((a: any) => {
    a.changeDecoration(addedId, new Range(0, 0, 99, 99));
  });
  steps.push({
    label: 'changeDecoration to an out-of-range range clamps it',
    range: rangeArr(m.getDecorationRange(addedId)!),
    events: take(),
  });

  m.changeDecorations((a: any) => {
    a.changeDecorationOptions(addedId, {
      description: 'test',
      className: 'changed',
      overviewRuler: { color: '#00ff00' },
    });
  });
  steps.push({
    label: 'changeDecorationOptions adds an overviewRuler',
    options: decorationOptionsToJson(m.getDecorationOptions(addedId)),
    overviewRuler: sortedDecorations(m.getOverviewRulerDecorations()),
    events: take(),
  });

  m.changeDecorations((a: any) => {
    a.changeDecorationOptions(addedId, {
      description: 'test',
      className: 'changed',
    });
  });
  steps.push({
    label: 'changeDecorationOptions removes the overviewRuler',
    options: decorationOptionsToJson(m.getDecorationOptions(addedId)),
    overviewRulerCount: m.getOverviewRulerDecorations().length,
    events: take(),
  });

  m.changeDecorations((a: any) => a.removeDecoration(addedId));
  steps.push({
    label: 'removeDecoration',
    count: m.getAllDecorations().length,
    all: sortedDecorations(m.getAllDecorations()),
    events: take(),
  });

  let accessorRef: any;
  m.changeDecorations((a: any) => {
    accessorRef = a;
    return 1;
  });
  let invalidAccessorThrew = false;
  try {
    accessorRef.addDecoration(new Range(1, 1, 1, 1), {
      description: 'late',
    });
  } catch {
    invalidAccessorThrew = true;
  }
  steps.push({
    label: 'accessor is invalid after the callback returns',
    invalidAccessorThrew,
    events: take(),
  });

  // Note: a callback that throws is deliberately not captured. Upstream's
  // `changeDecorations` catches it and routes it to `onUnexpectedError`, which
  // the VS Code test error handler rethrows asynchronously (crashing this
  // capture). The Dart port logs through `SemiLogger` and yields `null`; that
  // error path is covered by a Dart-only test instead.

  m.changeDecorations(
    (a: any) =>
      a.addDecoration(new Range(1, 1, 1, 2), {
        description: 'test',
        className: 'owned',
      }),
    7
  );
  steps.push({
    label: 'ownerId 7',
    owner7: sortedDecorations(m.getAllDecorations(7)),
    all: sortedDecorations(m.getAllDecorations()),
    events: take(),
  });

  m.dispose();
  return { name: 'changeDecorations accessor', steps };
}

function decorationEventCases(): unknown[] {
  const out: unknown[] = [];

  // Edits, EOL and setValue.
  {
    const m = model('abc\ndef');
    const events: any[] = [];
    m.onDidChangeDecorations((e: any) => events.push(decorationFlags(e)));
    const steps: any[] = [];
    const take = () => {
      const result = events.slice();
      events.length = 0;
      return result;
    };
    m.applyEdits([{ range: new Range(1, 1, 1, 1), text: 'X' }]);
    steps.push({ label: 'edit with no decorations', events: take() });
    m.deltaDecorations([], [
      {
        range: new Range(1, 1, 1, 2),
        options: { description: 'test', className: 'plain' },
      },
    ]);
    steps.push({ label: 'add plain decoration', events: take() });
    m.applyEdits([{ range: new Range(1, 1, 1, 1), text: 'Y' }]);
    steps.push({ label: 'edit with a plain decoration', events: take() });
    m.setEOL(EOL_CRLF);
    steps.push({ label: 'setEOL', events: take() });
    m.setValue('zzz');
    steps.push({ label: 'setValue', events: take() });
    m.dispose();
    out.push({ name: 'edits, EOL and setValue', steps });
  }

  // Per-option affected flags on add and remove.
  {
    const optionSets: { name: string; options: Record<string, unknown> }[] = [
      { name: 'plain', options: { description: 'test', className: 'plain' } },
      {
        name: 'overviewRuler',
        options: {
          description: 'test',
          overviewRuler: { color: '#ff0000' },
        },
      },
      {
        name: 'minimap',
        options: { description: 'test', minimap: { position: 1 } },
      },
      {
        name: 'glyphMargin',
        options: { description: 'test', glyphMarginClassName: 'gm' },
      },
      {
        name: 'lineNumber',
        options: { description: 'test', lineNumberClassName: 'ln' },
      },
      {
        name: 'all four',
        options: {
          description: 'test',
          overviewRuler: { color: '#ff0000' },
          minimap: { position: 1 },
          glyphMarginClassName: 'gm',
          lineNumberClassName: 'ln',
        },
      },
    ];
    const steps: any[] = [];
    for (const set of optionSets) {
      const m = model('abc\ndef');
      const events: any[] = [];
      m.onDidChangeDecorations((e: any) => events.push(decorationFlags(e)));
      const ids = m.deltaDecorations([], [
        { range: new Range(1, 1, 1, 2), options: set.options },
      ]);
      const added = events.slice();
      events.length = 0;
      m.deltaDecorations(ids, []);
      steps.push({
        name: set.name,
        added,
        removed: events.slice(),
      });
      m.dispose();
    }
    out.push({ name: 'affected flags per option', steps });
  }

  // Batch deferred emission.
  {
    const m = model('abc\ndef');
    m.getAllDecorations();
    const events: any[] = [];
    m.onDidChangeDecorations((e: any) => events.push(decorationFlags(e)));
    m.changeDecorations((a: any) => {
      a.addDecoration(new Range(1, 1, 1, 2), {
        description: 'test',
        className: 'plain',
      });
      a.addDecoration(new Range(1, 2, 1, 3), {
        description: 'test',
        overviewRuler: { color: '#ff0000' },
      });
      a.addDecoration(new Range(2, 1, 2, 2), {
        description: 'test',
        minimap: { position: 1 },
      });
    });
    const batchEvents = events.slice();
    events.length = 0;
    const ids = m.getAllDecorations().length;

    // Edit with a rich decoration: all four flags are set.
    m.changeDecorations((a: any) => {
      a.addDecoration(new Range(1, 1, 1, 2), {
        description: 'test',
        overviewRuler: { color: '#ff0000' },
        minimap: { position: 1 },
        glyphMarginClassName: 'gm',
        lineNumberClassName: 'ln',
      });
    });
    events.length = 0;
    m.applyEdits([{ range: new Range(1, 1, 1, 1), text: 'Z' }]);
    const editEvents = events.slice();
    events.length = 0;

    m.removeAllDecorationsWithOwnerId(0);
    const afterRemoveAll = {
      count: m.getAllDecorations().length,
      events: events.slice(),
    };
    m.dispose();
    out.push({
      name: 'batch and edit events',
      batch: { countAfterBatch: ids, events: batchEvents },
      editWithRichDecoration: editEvents,
      removeAllDecorationsWithOwnerId: afterRemoveAll,
    });
  }

  // changeDecorationOptions flag transitions.
  {
    const m = model('abc\ndef');
    const events: any[] = [];
    m.onDidChangeDecorations((e: any) => events.push(decorationFlags(e)));
    const ids = m.deltaDecorations([], [
      {
        range: new Range(1, 1, 1, 2),
        options: { description: 'test', className: 'plain' },
      },
    ]);
    events.length = 0;
    m.changeDecorations((a: any) => {
      a.changeDecorationOptions(ids[0], {
        description: 'test',
        className: 'plain',
        overviewRuler: { color: '#ff0000' },
      });
    });
    const addRuler = events.slice();
    events.length = 0;
    m.changeDecorations((a: any) => {
      a.changeDecorationOptions(ids[0], {
        description: 'test',
        className: 'plain',
      });
    });
    const removeRuler = events.slice();
    events.length = 0;
    m.dispose();
    out.push({
      name: 'changeDecorationOptions flag transitions',
      addOverviewRuler: addRuler,
      removeOverviewRuler: removeRuler,
    });
  }

  return out;
}

function decorationEditingCases(): unknown[] {
  type Edit = [number, number, number, number, string];
  const scenarios: {
    name: string;
    decoration: [number, number, number, number];
    edits: Edit[];
    expected: [number, number, number, number];
  }[] = [
    {
      name: 'decorations are updated when inserting one line text before it',
      decoration: [1, 2, 3, 2],
      edits: [[1, 1, 1, 1, 'Hallo ']],
      expected: [1, 8, 3, 2],
    },
    {
      name: '... inserting one line text before it 2',
      decoration: [1, 1, 3, 2],
      edits: [[1, 1, 1, 1, 'Hallo ']],
      expected: [1, 1, 3, 2],
    },
    {
      name: '... inserting multiple lines text before it',
      decoration: [1, 2, 3, 2],
      edits: [[1, 1, 1, 1, "Hallo\nI'm inserting multiple\nlines"]],
      expected: [3, 7, 5, 2],
    },
    {
      name: 'decorations change when inserting text after them',
      decoration: [1, 2, 3, 2],
      edits: [[3, 2, 3, 2, 'Hallo']],
      expected: [1, 2, 3, 7],
    },
    {
      name: 'decorations are updated when inserting text inside',
      decoration: [1, 2, 3, 2],
      edits: [[1, 3, 1, 3, 'Hallo ']],
      expected: [1, 2, 3, 2],
    },
    {
      name: '... inserting text inside 2',
      decoration: [1, 2, 3, 2],
      edits: [[3, 1, 3, 1, 'Hallo ']],
      expected: [1, 2, 3, 8],
    },
    {
      name: '... inserting text inside 3',
      decoration: [1, 1, 2, 16],
      edits: [[2, 2, 2, 2, '\n']],
      expected: [1, 1, 3, 15],
    },
    {
      name: '... inserting multiple lines text inside',
      decoration: [1, 2, 3, 2],
      edits: [[1, 3, 1, 3, "Hallo\nI'm inserting multiple\nlines"]],
      expected: [1, 2, 5, 2],
    },
    {
      name: 'decorations are updated when deleting one line text before it',
      decoration: [1, 2, 3, 2],
      edits: [[1, 1, 1, 2, '']],
      expected: [1, 1, 3, 2],
    },
    {
      name: '... deleting multiple lines text before it',
      decoration: [2, 2, 3, 2],
      edits: [[1, 1, 2, 1, '']],
      expected: [1, 2, 2, 2],
    },
    {
      name: '... deleting multiple lines text before it 2',
      decoration: [2, 3, 3, 2],
      edits: [[1, 1, 2, 2, '']],
      expected: [1, 2, 2, 2],
    },
    {
      name: 'decorations are updated when deleting text inside',
      decoration: [1, 2, 4, 1],
      edits: [[1, 3, 2, 1, '']],
      expected: [1, 2, 3, 1],
    },
    {
      name: '... deleting text inside 2',
      decoration: [1, 2, 4, 1],
      edits: [
        [1, 1, 1, 2, ''],
        [4, 1, 4, 1, ''],
      ],
      expected: [1, 1, 4, 1],
    },
    {
      name: 'decorations are updated when deleting multiple lines text',
      decoration: [1, 2, 4, 1],
      edits: [[1, 1, 3, 1, '']],
      expected: [1, 1, 2, 1],
    },
  ];
  return scenarios.map(({ name, decoration, edits, expected }) => {
    const m = model(DECORATION_SETUP_TEXT);
    const ids = m.deltaDecorations([], [
      {
        range: new Range(...decoration),
        options: { description: 'test', className: 'myType' },
      },
    ]);
    m.applyEdits(
      edits.map(([sl, sc, el, ec, text]) => ({
        range: new Range(sl, sc, el, ec),
        text,
      }))
    );
    const actual = rangeArr(m.getDecorationRange(ids[0])!);
    if (compareRangeArr(actual, expected as unknown as number[]) !== 0) {
      throw new Error(
        `${name}: upstream=${JSON.stringify(actual)} source-test=${JSON.stringify(expected)}`
      );
    }
    const out = {
      name,
      decoration,
      edits,
      expected: actual,
      all: sortedDecorations(m.getAllDecorations()),
    };
    m.dispose();
    return out;
  });
}

function decorationRangeQueryCases(): unknown[] {
  const m = model(['Hello world,', 'How are you?', 'Fine.', 'Good.'].join('\n'));
  const specs: any[] = [
    { range: new Range(1, 1, 1, 1), options: { description: 'test', className: '1' } },
    { range: new Range(1, 13, 1, 13), options: { description: 'test', className: '2' } },
    { range: new Range(2, 1, 2, 1), options: { description: 'test', className: '3' } },
    { range: new Range(2, 1, 2, 4), options: { description: 'test', className: '4' } },
    { range: new Range(2, 8, 2, 13), options: { description: 'test', className: '5' } },
    { range: new Range(3, 1, 4, 6), options: { description: 'test', className: '6' } },
    { range: new Range(1, 1, 3, 6), options: { description: 'test', className: 'x1' } },
    { range: new Range(2, 5, 2, 8), options: { description: 'test', className: 'x2' } },
    { range: new Range(1, 1, 2, 8), options: { description: 'test', className: 'x3' } },
    { range: new Range(2, 5, 3, 1), options: { description: 'test', className: 'x4' } },
  ];
  m.deltaDecorations([], specs);
  const inRange = (range: any) =>
    m
      .getDecorationsInRange(range)
      .map((d: any) => d.options.className)
      .sort();
  const out = {
    name: 'getDecorationsInRange (issue #16922)',
    pointAt2_6: inRange(new Range(2, 6, 2, 6)),
    pointAt1_1: inRange(new Range(1, 1, 1, 1)),
    outOfRange: inRange(new Range(0, 0, 99, 99)),
    invalidRange: inRange(new Range(99, 99, 99, 99)),
  };
  m.dispose();
  return out;
}

function decorationHoverCases(): unknown {
  const m = model('Hello world!');
  let ids = m.deltaDecorations([], [
    {
      range: new Range(1, 1, 1, 5),
      options: {
        description: 'test',
        hoverMessage: { value: 'hello1' },
        hoverMessageCopyContent: 'https://example.com',
      },
    },
  ]);
  const first = decorationOptionsToJson(m.getDecorationOptions(ids[0]));
  ids = m.deltaDecorations(ids, [
    {
      range: new Range(1, 1, 1, 5),
      options: { description: 'test', hoverMessage: { value: 'hello2' } },
    },
  ]);
  const second = decorationOptionsToJson(m.getDecorationOptions(ids[0]));
  m.changeDecorations((a: any) => {
    a.changeDecorationOptions(ids[0], {
      description: 'test',
      hoverMessage: { value: 'hello2' },
      hoverMessageCopyContent: '',
    });
  });
  const third = decorationOptionsToJson(m.getDecorationOptions(ids[0]));
  m.changeDecorations((a: any) => {
    a.changeDecorationOptions(ids[0], {
      description: 'test',
      hoverMessage: { value: 'hello2' },
    });
  });
  const fourth = decorationOptionsToJson(m.getDecorationOptions(ids[0]));
  m.dispose();
  return {
    name: 'hover message and copy content updates (issue #4317)',
    first,
    second,
    third,
    fourth,
  };
}

function decorationInjectedCases(): unknown {
  const m = model('abc\ndef');
  const ids = m.deltaDecorations([], [
    {
      range: new Range(1, 1, 1, 1),
      options: {
        description: 'collapsed after',
        after: { content: 'x' },
      },
    },
    {
      range: new Range(1, 1, 1, 2),
      options: {
        description: 'after range',
        after: { content: 'y' },
      },
    },
    {
      range: new Range(1, 2, 1, 2),
      options: {
        description: 'collapsed before, shown',
        showIfCollapsed: true,
        before: { content: 'z' },
      },
    },
    {
      range: new Range(2, 1, 2, 2),
      options: {
        description: 'after line 2',
        after: { content: 'q' },
      },
    },
  ]);
  const out = {
    name: 'injected text decorations',
    all: sortedDecorations(m.getAllDecorations()),
    injectedText: sortedDecorations(m.getInjectedTextDecorations()),
    overviewRulerCount: m.getOverviewRulerDecorations().length,
    optionsById: ids.map((id: string) =>
      decorationOptionsToJson(m.getDecorationOptions(id))
    ),
  };
  m.dispose();
  return out;
}

function decorationRangeClampCases(): unknown {
  const m = model('Hello world!');
  const ids = m.deltaDecorations([], [
    {
      range: new Range(1, 1, 100, 1),
      options: { description: 'test', className: 'clamped-end' },
    },
    {
      range: new Range(0, 0, 0, 0),
      options: { description: 'test', className: 'clamped-start' },
    },
    {
      range: new Range(1, 50, 1, 60),
      options: { description: 'test', className: 'clamped-column' },
    },
  ]);
  const out = {
    name: 'decoration ranges are clamped like _validateRangeRelaxedNoAllocations',
    ranges: ids.map((id: string) => rangeArr(m.getDecorationRange(id)!)),
    all: sortedDecorations(m.getAllDecorations()),
  };
  m.dispose();
  return out;
}

function decorationCollapseOnReplaceCase(): unknown {
  const m = model('My First Line');
  const ids = m.deltaDecorations([], [
    {
      range: new Range(1, 2, 1, 14),
      options: {
        description: 'test',
        stickiness: TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges,
        collapseOnReplaceEdit: true,
      },
    },
  ]);
  m.applyEdits([
    {
      range: new Range(1, 1, 1, 14),
      text: 'Some new text that is longer than the previous one',
    },
  ]);
  const out = {
    name: 'collapseOnReplaceEdit collapses when the edit covers the range (issue #41492)',
    range: rangeArr(m.getDecorationRange(ids[0])!),
  };
  m.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// Metadata and output
// ---------------------------------------------------------------------------

const vscodeHead = execFileSync('git', ['-C', VSCODE, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim();
const vscodeVersion = (() => {
  try {
    return JSON.parse(
      fs.readFileSync(path.join(VSCODE, 'package.json'), 'utf8')
    ).version;
  } catch {
    return 'unknown';
  }
})();
const testFileHashes = {
  'src/vs/editor/test/common/model/textModel.test.ts': execFileSync(
    'git',
    ['-C', VSCODE, 'hash-object', MODEL_TEST_FILE],
    { encoding: 'utf8' }
  ).trim(),
  'src/vs/editor/test/common/model/textModelSearch.test.ts': execFileSync(
    'git',
    ['-C', VSCODE, 'hash-object', SEARCH_TEST_FILE],
    { encoding: 'utf8' }
  ).trim(),
  'src/vs/editor/test/common/model/modelDecorations.test.ts': execFileSync(
    'git',
    ['-C', VSCODE, 'hash-object', DECORATIONS_TEST_FILE],
    { encoding: 'utf8' }
  ).trim(),
};

const out = {
  meta: {
    description:
      'Frozen output of the real VS Code HEAD TextModel runtime; expectations for the Dart TextModel wrapper.',
    generator: 'test/monaco/textbuffer/reference/capture_upstream_text_model.mts',
    upstreamRepo: 'microsoft/vscode',
    upstreamCommit: vscodeHead,
    upstreamVersion: vscodeVersion,
    upstreamTestFiles: testFileHashes,
    capturedAt: new Date().toISOString(),
    sourceHarness: 'src/vs/editor/test/common/testTextModel.ts (createTextModel)',
  },
  valueCases: valueCases(),
  lineWhitespaceCases: lineWhitespaceCases(),
  dataCases: dataCases(),
  validatePositionCases: validatePositionCases(),
  validateRangeCases: validateRangeCases(),
  modifyPositionCases: modifyPositionCases(),
  normalizeIndentationCases: normalizeIndentationCases(),
  rtlCases: rtlCases(),
  setValueCases: setValueCases(),
  snapshotCases: snapshotCases(),
  invalidRangeCases: invalidRangeCases(),
  characterCountCases: characterCountCases(),
  findMatchesCases: findMatchesCases(),
  findNextPrevCases: findNextPrevCases(),
  eolSwitchCases: eolSwitchCases(),
  eolDecorationCases: eolDecorationCases(),
  eolUndoRedoCases: eolUndoRedoCases(),
  alternativeVersionCases: alternativeVersionCases(),
  optionCreationCases: optionCreationCases(),
  optionUpdateCases: optionUpdateCases(),
  detectIndentationMethodCases: detectIndentationMethodCases(),
  guessIndentationCases: guessIndentationCases(),
  decorationBasicCases: decorationBasicCases(),
  decorationDeltaMatrixCases: decorationDeltaMatrixCases(),
  decorationAccessorCase: decorationAccessorCase(),
  decorationEventCases: decorationEventCases(),
  decorationEditingCases: decorationEditingCases(),
  decorationRangeQueryCases: decorationRangeQueryCases(),
  decorationHoverCases: decorationHoverCases(),
  decorationInjectedCases: decorationInjectedCases(),
  decorationRangeClampCases: decorationRangeClampCases(),
  decorationCollapseOnReplaceCase: decorationCollapseOnReplaceCase(),
};

const outPath = path.join(HERE, 'upstream_text_model_reference.json');
fs.writeFileSync(outPath, JSON.stringify(out, null, 1));
console.log(`Wrote ${outPath}`);
console.log(
  `valueCases=${out.valueCases.length} validatePosition=${out.validatePositionCases.cases.length} validateRange=${out.validateRangeCases.cases.length} modifyPosition=${out.modifyPositionCases.length} normalizeIndentation=${out.normalizeIndentationCases.length} rtl=${out.rtlCases.length} setValue=${out.setValueCases.length} snapshot=${out.snapshotCases.length} findMatches=${out.findMatchesCases.length} findNextPrev=${out.findNextPrevCases.length} eolSwitch=${out.eolSwitchCases.length} eolUndoRedo=${out.eolUndoRedoCases.length} optionCreation=${out.optionCreationCases.length} optionUpdate=${out.optionUpdateCases.length} detectIndentationMethod=${out.detectIndentationMethodCases.length} guessIndentation=${out.guessIndentationCases.length} decorationEditing=${out.decorationEditingCases.length}`
);
fs.rmSync(shimPath, { force: true });
