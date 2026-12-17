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
const { EndOfLinePreference } = await import(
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
};

const outPath = path.join(HERE, 'upstream_text_model_reference.json');
fs.writeFileSync(outPath, JSON.stringify(out, null, 1));
console.log(`Wrote ${outPath}`);
console.log(
  `valueCases=${out.valueCases.length} validatePosition=${out.validatePositionCases.cases.length} validateRange=${out.validateRangeCases.cases.length} modifyPosition=${out.modifyPositionCases.length} normalizeIndentation=${out.normalizeIndentationCases.length} rtl=${out.rtlCases.length} setValue=${out.setValueCases.length} snapshot=${out.snapshotCases.length} findMatches=${out.findMatchesCases.length} findNextPrev=${out.findNextPrevCases.length}`
);
fs.rmSync(shimPath, { force: true });
