/**
 * Captures real Upstream (VS Code HEAD / Monaco) `TextModel` runtime output for
 * the remaining `ITextModel` surface that the Dart port still lacked:
 *
 *   * `getCustomLineHeightsDecorations` / `getCustomLineHeightsDecorationsInRange`
 *   * `getFontDecorationsInRange`
 *   * `LineInjectedText` / `getLineInjectedText`
 *   * the `trimAutoWhitespace` execution path of `pushEditOperations`
 *
 * Usage (from the repository root):
 *
 *   TSX_TSCONFIG_PATH=$HOME/Documents/Code/Html/vscode/src/tsconfig.json \
 *   UPSTREAM_VSCODE=$HOME/Documents/Code/Html/vscode \
 *     $HOME/Documents/Code/Html/monaco-editor/node_modules/.bin/tsx \
 *     test/monaco/textbuffer/reference/capture_upstream_text_model_remaining.mts
 *
 * The script loads the real `src/vs/editor/common/model/textModel.ts` through
 * `src/vs/editor/test/common/testTextModel.ts` (the same `createTextModel`
 * helper the Upstream tests use) and records runtime output. No expectation in
 * the Dart test comes from the Dart implementation.
 *
 * `sinon` is shimmed exactly like `capture_upstream_text_model.mts`; the
 * capture never exercises sinon-only paths.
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
const INJECTED_TEST_FILE = path.join(VSCODE, 'src/vs/editor/test/common/model/modelInjectedText.test.ts');
const CURSOR_TEST_FILE = path.join(VSCODE, 'src/vs/editor/test/browser/controller/cursor.test.ts');

// --- sinon shim (see header) -------------------------------------------------
const shimPath = path.join(os.tmpdir(), `dsh-upstream-sinon-shim-remaining-${process.pid}.mjs`);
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
const { Selection } = await import(
  path.join(VSCODE, 'src/vs/editor/common/core/selection.ts')
);
const { LineInjectedText } = await import(
  path.join(VSCODE, 'src/vs/editor/common/textModelEvents.ts')
);

// --- helpers -----------------------------------------------------------------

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

function model(text: string, options: Record<string, unknown> = {}) {
  return createTextModel(text, undefined, options as any);
}

function injectedOptionsToJson(o: any): unknown {
  if (!o) return null;
  return {
    content: o.content ?? '',
    inlineClassName: o.inlineClassName ?? null,
    inlineClassNameAffectsLetterSpacing: !!o.inlineClassNameAffectsLetterSpacing,
    widthInEm: typeof o.widthInEm === 'number' ? o.widthInEm : null,
  };
}

function optionsToJson(o: any): unknown {
  return {
    description: o.description ?? '',
    className: o.className ?? null,
    showIfCollapsed: !!o.showIfCollapsed,
    lineHeight: typeof o.lineHeight === 'number' ? o.lineHeight : null,
    affectsFont: !!o.affectsFont,
    fontSize: o.fontSize ?? null,
    fontFamily: o.fontFamily ?? null,
    fontWeight: o.fontWeight ?? null,
    fontStyle: o.fontStyle ?? null,
    before: injectedOptionsToJson(o.before),
    after: injectedOptionsToJson(o.after),
  };
}

function decorationToJson(d: any): unknown {
  return {
    ownerId: d.ownerId,
    range: rangeArr(d.range),
    options: optionsToJson(d.options),
  };
}

function compareRows(a: any, b: any): number {
  for (let i = 0; i < 4; i++) {
    if (a.range[i] !== b.range[i]) return a.range[i] - b.range[i];
  }
  const ad = String(a.options?.description ?? a.description ?? '');
  const bd = String(b.options?.description ?? b.description ?? '');
  return ad.localeCompare(bd);
}

/** Tree traversal order is not part of the contract; sort like the Dart test. */
function sortedDecorations(decorations: any[]): unknown[] {
  return decorations.map(decorationToJson).sort(compareRows);
}

function sortedInjected(decorations: any[]): unknown[] {
  return decorations
    .map((d: any) => ({
      ownerId: d.ownerId,
      range: rangeArr(d.range),
      before: injectedOptionsToJson(d.options.before),
      after: injectedOptionsToJson(d.options.after),
      showIfCollapsed: !!d.options.showIfCollapsed,
      description: d.options.description ?? '',
    }))
    .sort(compareRows);
}

function lineInjectedToJson(t: any): unknown {
  return {
    ownerId: t.ownerId,
    lineNumber: t.lineNumber,
    column: t.column,
    order: t.order,
    content: t.options.content,
    inlineClassName: t.options.inlineClassName ?? null,
    widthInEm: typeof t.options.widthInEm === 'number' ? t.options.widthInEm : null,
  };
}

function fixedWidthToJson(ranges: any[]): unknown[] {
  return ranges.map((r) => ({
    startOffset: r.startOffset,
    endOffset: r.endOffset,
    widthInEm: r.widthInEm,
  }));
}

function contentEventToJson(e: any): unknown {
  return {
    changes: e.changes.map((c: any) => ({
      range: rangeArr(c.range),
      rangeOffset: c.rangeOffset,
      rangeLength: c.rangeLength,
      text: c.text,
    })),
    versionId: e.versionId,
    isUndoing: !!e.isUndoing,
    isRedoing: !!e.isRedoing,
    isFlush: !!e.isFlush,
    isEolChange: !!e.isEolChange,
  };
}

// ---------------------------------------------------------------------------
// Custom line height decorations
// ---------------------------------------------------------------------------

function lineHeightDecorationCase(): unknown {
  const m = model('line1\nline2\nline3\nline4');
  const ids = m.deltaDecorations([], [
    {
      range: new Range(1, 1, 1, 1),
      options: { description: 'lh-line1', lineHeight: 2 },
    },
    {
      range: new Range(2, 1, 3, 5),
      options: { description: 'lh-2to3', lineHeight: 1.5 },
    },
    {
      range: new Range(1, 2, 1, 3),
      options: { description: 'lh-zero', lineHeight: 0 },
    },
    {
      range: new Range(2, 1, 2, 2),
      options: { description: 'no-lineheight', className: 'x' },
    },
    {
      range: new Range(1, 1, 1, 1),
      options: { description: 'font-only', fontSize: '14px' },
    },
    {
      range: new Range(4, 1, 4, 1),
      options: { description: 'lh-ceiling', lineHeight: 400 },
    },
  ]);
  const owner1 = m.deltaDecorations(
    [],
    [
      {
        range: new Range(3, 2, 3, 3),
        options: { description: 'lh-owner1', lineHeight: 2.5 },
      },
    ],
    1
  );

  const snapshot = (label: string) => ({
    label,
    allOwner0: sortedDecorations(m.getCustomLineHeightsDecorations(0)),
    allOwner1: sortedDecorations(m.getCustomLineHeightsDecorations(1)),
    inRangeOwner0: {
      '1:1-1:1': sortedDecorations(m.getCustomLineHeightsDecorationsInRange(new Range(1, 1, 1, 1), 0)),
      '1:1-2:1': sortedDecorations(m.getCustomLineHeightsDecorationsInRange(new Range(1, 1, 2, 1), 0)),
      '2:2-3:3': sortedDecorations(m.getCustomLineHeightsDecorationsInRange(new Range(2, 2, 3, 3), 0)),
      '4:1-4:1': sortedDecorations(m.getCustomLineHeightsDecorationsInRange(new Range(4, 1, 4, 1), 0)),
      '3:1-4:1': sortedDecorations(m.getCustomLineHeightsDecorationsInRange(new Range(3, 1, 4, 1), 1)),
    },
  });

  const stages: unknown[] = [snapshot('after add')];

  // edit: insert a new line at the top, decorations move down
  m.applyEdits([{ range: new Range(1, 1, 1, 1), text: '\n' }]);
  stages.push(snapshot('after insert line at top'));

  // change options: lineHeight 2 -> 3.5, and no-lineheight gets lineHeight 2
  m.changeDecorations((accessor) => {
    accessor.changeDecorationOptions(ids[0], {
      description: 'lh-line1-updated',
      lineHeight: 3.5,
    });
    accessor.changeDecorationOptions(ids[3], {
      description: 'now-lineheight',
      lineHeight: 2,
    });
  });
  stages.push(snapshot('after changeDecorationOptions'));

  // remove one decoration
  m.deltaDecorations([owner1[0]], []);
  stages.push(snapshot('after remove owner1 decoration'));

  // setValue resets decorations
  m.setValue('fresh\nlines');
  stages.push(snapshot('after setValue'));

  m.dispose();
  return {
    name: 'custom line height decorations',
    stages,
  };
}

// ---------------------------------------------------------------------------
// Font decorations
// ---------------------------------------------------------------------------

function fontDecorationCase(): unknown {
  const m = model('line1\nline2\nline3\nline4');
  const ids = m.deltaDecorations([], [
    {
      range: new Range(1, 1, 1, 3),
      options: { description: 'font-size', fontSize: '14px' },
    },
    {
      range: new Range(1, 5, 2, 2),
      options: { description: 'font-family', fontFamily: 'monospace' },
    },
    {
      range: new Range(2, 1, 2, 2),
      options: { description: 'font-weight', fontWeight: 'bold' },
    },
    {
      range: new Range(3, 1, 3, 1),
      options: { description: 'font-style', fontStyle: 'italic' },
    },
    {
      range: new Range(4, 1, 4, 1),
      options: { description: 'explicit-affectsFont', affectsFont: true },
    },
    {
      range: new Range(2, 3, 2, 4),
      options: {
        description: 'font-in-overview-ruler',
        fontSize: '12px',
        overviewRuler: { color: 'red', position: 4 },
      },
    },
  ]);
  const owner1 = m.deltaDecorations(
    [],
    [
      {
        range: new Range(3, 2, 3, 3),
        options: { description: 'font-owner1', fontWeight: 'bold' },
      },
    ],
    1
  );
  void owner1;
  void ids;

  const ranges: [number, number, number, number][] = [
    [1, 1, 1, 1],
    [1, 1, 1, 3],
    [1, 1, 2, 2],
    [1, 5, 1, 6],
    [2, 1, 2, 2],
    [2, 3, 2, 4],
    [3, 1, 3, 1],
    [4, 1, 4, 1],
    [1, 1, 3, 200],
  ];

  const out: unknown = {
    name: 'font decorations in range',
    allOwner0: sortedDecorations(m.getAllDecorations(0)),
    allOwner1: sortedDecorations(m.getAllDecorations(1)),
    rangeOwner0: ranges.map(([sl, sc, el, ec]) => ({
      range: [sl, sc, el, ec],
      decorations: sortedDecorations(
        m.getFontDecorationsInRange(new Range(sl, sc, el, ec), 0)
      ),
    })),
    rangeOwner1: sortedDecorations(m.getFontDecorationsInRange(new Range(1, 1, 4, 1), 1)),
    optionsById: ids.map((id: string) => ({
      description: m.getDecorationOptions(id)!.description,
      options: optionsToJson(m.getDecorationOptions(id)),
    })),
  };
  m.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// Injected text (LineInjectedText / getLineInjectedText)
// ---------------------------------------------------------------------------

function injectedTextCase(): unknown {
  const m = model('line1\nline2 longer\nline3');
  const ids = m.deltaDecorations([], [
    {
      range: new Range(1, 1, 1, 1),
      options: {
        description: 'after-at-1-1',
        after: { content: 'after1' },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(1, 1, 1, 1),
      options: {
        description: 'before-at-1-1',
        before: { content: 'before1' },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(1, 3, 1, 5),
      options: {
        description: 'before-1-3-to-1-5',
        before: { content: 'b3' },
      },
    },
    {
      range: new Range(1, 6, 1, 6),
      options: {
        description: 'hidden-empty',
        after: { content: 'hidden' },
      },
    },
    {
      range: new Range(1, 6, 1, 6),
      options: {
        description: 'width-only',
        after: { content: '', widthInEm: 1 },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(1, 6, 1, 6),
      options: {
        description: 'end-after',
        after: { content: 'end' },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(1, 3, 1, 3),
      options: {
        description: 'same-column-a1',
        after: { content: 'a1' },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(1, 3, 1, 3),
      options: {
        description: 'same-column-a2',
        after: { content: 'a2' },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(2, 1, 2, 1),
      options: {
        description: 'width-only-2-1',
        after: { content: 'x', widthInEm: 0.5 },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(2, 4, 2, 6),
      options: {
        description: 'after-2-4-to-2-6',
        after: { content: 'y' },
      },
    },
    {
      range: new Range(2, 6, 2, 6),
      options: {
        description: 'before-2-6',
        before: { content: 'z' },
        showIfCollapsed: true,
      },
    },
    {
      range: new Range(3, 1, 3, 4),
      options: {
        description: 'both-sides',
        before: { content: '<' },
        after: { content: '>' },
      },
    },
    {
      range: new Range(2, 2, 2, 2),
      options: {
        description: 'styled',
        before: {
          content: 'styled',
          inlineClassName: 'my-inline',
          inlineClassNameAffectsLetterSpacing: true,
          widthInEm: 2,
        },
        showIfCollapsed: true,
      },
    },
  ]);
  m.deltaDecorations(
    [],
    [
      {
        range: new Range(1, 2, 1, 2),
        options: {
          description: 'owner1-injection',
          after: { content: 'o1' },
          showIfCollapsed: true,
        },
      },
    ],
    1
  );

  const line1 = m.getLineInjectedText(1);
  const line2 = m.getLineInjectedText(2);
  const line3 = m.getLineInjectedText(3);
  const fromDecorations = LineInjectedText.fromDecorations(
    m.getInjectedTextDecorations()
  );

  const custom = (items: [number, number, string, number][]): any[] =>
    items.map(
      ([column, order, content, widthInEm]) =>
        new LineInjectedText(0, 1, column, { content, widthInEm }, order)
    );

  const applyCases = [
    { label: 'null', line: 'abcdef', injections: null },
    { label: 'empty', line: 'abcdef', injections: [] },
    { label: 'line1', line: 'line1', injections: line1 },
    {
      label: 'before-and-after-same-column',
      line: 'abcdef',
      injections: custom([
        [1, 0, 'X', 0],
        [1, 1, 'Y', 0],
      ]),
    },
    {
      label: 'middle-columns-sorted',
      line: 'abcdef',
      injections: custom([
        [1, 0, 'A', 0],
        [3, 0, 'B', 0],
        [7, 1, 'E', 0],
      ]),
    },
    {
      label: 'width-only-empty-content',
      line: 'abcdef',
      injections: custom([
        [3, 0, '', 1],
        [3, 0, 'Q', 0],
      ]),
    },
  ];

  const out: unknown = {
    name: 'line injected text',
    injectedTextDecorations: sortedInjected(m.getInjectedTextDecorations()),
    getLineInjectedText: {
      line1: line1.map(lineInjectedToJson),
      line2: line2.map(lineInjectedToJson),
      line3: line3.map(lineInjectedToJson),
      line1Owner1: m.getLineInjectedText(1, 1).map(lineInjectedToJson),
    },
    fromDecorations: fromDecorations.map(lineInjectedToJson),
    applyInjectedText: applyCases.map((c) => ({
      label: c.label,
      result: LineInjectedText.applyInjectedText(c.line, c.injections),
    })),
    fixedWidthRanges: {
      line1: fixedWidthToJson(
        LineInjectedText.getFixedWidthInjectedTextRanges(line1)
      ),
      line2: fixedWidthToJson(
        LineInjectedText.getFixedWidthInjectedTextRanges(line2)
      ),
      custom: fixedWidthToJson(
        LineInjectedText.getFixedWidthInjectedTextRanges(
          custom([
            [1, 0, 'X', 2],
            [1, 1, 'Y', 0],
            [3, 0, '', 1],
            [3, 1, 'ZZ', 0.5],
          ])
        )
      ),
      null: fixedWidthToJson(
        LineInjectedText.getFixedWidthInjectedTextRanges(null)
      ),
    },
    withText: lineInjectedToJson(line1[0].withText('changed')),
    ids,
  };

  // after an edit, injected text follows the decoration
  m.applyEdits([{ range: new Range(2, 1, 2, 1), text: 'XX' }]);
  (out as any).afterEdit = {
    line2: m.getLineInjectedText(2).map(lineInjectedToJson),
  };

  m.dispose();
  return out;
}

// ---------------------------------------------------------------------------
// trimAutoWhitespace execution path
// ---------------------------------------------------------------------------

function autoWhitespaceOp(
  startLineNumber: number,
  startColumn: number,
  endLineNumber: number,
  endColumn: number,
  text: string
): any {
  return {
    range: new Range(startLineNumber, startColumn, endLineNumber, endColumn),
    text,
    isAutoWhitespaceEdit: true,
  };
}

function editOp(
  startLineNumber: number,
  startColumn: number,
  endLineNumber: number,
  endColumn: number,
  text: string
): any {
  return {
    range: new Range(startLineNumber, startColumn, endLineNumber, endColumn),
    text,
  };
}

function attachEvents(m: any): any[] {
  const events: any[] = [];
  m.onDidChangeContent((e: any) => events.push(contentEventToJson(e)));
  return events;
}

function trimCaseEnterTwice(): unknown {
  const m = model('    some  line abc  ');
  const events = attachEvents(m);
  const stages: unknown[] = [];
  const snap = (label: string) => ({
    label,
    lines: m.getLinesContent(),
    versionId: m.getVersionId(),
    events: events.splice(0),
  });

  m.pushEditOperations(
    null,
    [autoWhitespaceOp(1, 21, 1, 21, '\n    ')],
    null
  );
  stages.push(snap('after enter 1'));

  m.pushEditOperations(
    null,
    [autoWhitespaceOp(2, 5, 2, 5, '\n    ')],
    null
  );
  stages.push(snap('after enter 2'));

  m.pushEditOperations(
    null,
    [autoWhitespaceOp(3, 5, 3, 5, '\n    ')],
    null
  );
  stages.push(snap('after enter 3'));

  m.undo();
  stages.push(snap('after undo'));
  m.redo();
  stages.push(snap('after redo'));

  m.dispose();
  return { name: 'enter twice trims the previous blank line', stages };
}

function trimCaseAllWhitespace(): unknown {
  const m = model('    ');
  const events = attachEvents(m);
  const stages: unknown[] = [];
  const snap = (label: string) => ({
    label,
    lines: m.getLinesContent(),
    events: events.splice(0),
  });

  m.pushEditOperations(
    null,
    [autoWhitespaceOp(1, 5, 1, 5, '\n    ')],
    null
  );
  stages.push(snap('after enter 1'));
  m.pushEditOperations(
    null,
    [autoWhitespaceOp(2, 5, 2, 5, '\n    ')],
    null
  );
  stages.push(snap('after enter 2'));

  m.dispose();
  return { name: 'all-whitespace line keeps its indent when a new line is added', stages };
}

function trimCaseDisabled(): unknown {
  const m = model('    ', { trimAutoWhitespace: false });
  const stages: unknown[] = [];
  m.pushEditOperations(
    null,
    [autoWhitespaceOp(1, 5, 1, 5, '\n    ')],
    null
  );
  stages.push({ label: 'after enter 1', lines: m.getLinesContent() });
  m.pushEditOperations(
    null,
    [autoWhitespaceOp(2, 5, 2, 5, '\n    ')],
    null
  );
  stages.push({ label: 'after enter 2', lines: m.getLinesContent() });
  m.dispose();
  return { name: 'trimAutoWhitespace: false keeps whitespace', stages };
}

function trimCaseCursorHeuristic(): unknown {
  const run = (beforeCursorState: any[] | null) => {
    const m = model('    some  line abc  \nline2\nline3');
    const events = attachEvents(m);
    m.pushEditOperations(
      null,
      [autoWhitespaceOp(1, 21, 1, 21, '\n    ')],
      null
    );
    events.splice(0);
    m.pushEditOperations(
      beforeCursorState,
      [editOp(4, 5, 4, 5, 'X')],
      null
    );
    const result = {
      beforeCursorState:
        beforeCursorState === null
          ? null
          : beforeCursorState.map((s: any) => ({
              selection: rangeArr(s),
            })),
      lines: m.getLinesContent(),
      events: events.splice(0),
    };
    m.dispose();
    return result;
  };

  return {
    name: 'trimAutoWhitespace cursor heuristic',
    noCursorState: run(null),
    cursorOnLine1: run([new Selection(1, 1, 1, 1)]),
    cursorOnEditedLine: run([new Selection(4, 1, 4, 1)]),
  };
}

function trimCaseApplyEditsRecordsCandidates(): unknown {
  const m = model('    some  line abc  \nline2');
  const events = attachEvents(m);
  const stages: unknown[] = [];
  const snap = (label: string) => ({
    label,
    lines: m.getLinesContent(),
    events: events.splice(0),
  });

  m.applyEdits([autoWhitespaceOp(1, 21, 1, 21, '\n    ')]);
  stages.push(snap('after applyEdits auto whitespace'));
  m.pushEditOperations(null, [autoWhitespaceOp(2, 5, 2, 5, '\n    ')], null);
  stages.push(snap('after pushEditOperations'));

  m.dispose();
  return { name: 'applyEdits records trim candidates', stages };
}

function trimCaseConflictAndNewlineExceptions(): unknown {
  // Candidate line 2, then replace line 2 with text -> no trim.
  const conflict = model('    some  line abc  \nline2');
  conflict.pushEditOperations(
    null,
    [autoWhitespaceOp(1, 21, 1, 21, '\n    ')],
    null
  );
  conflict.pushEditOperations(null, [editOp(2, 1, 2, 5, 'text')], null);
  const conflictLines = conflict.getLinesContent();
  conflict.dispose();

  // Candidate line 2, then insert a newline right after the candidate line.
  const newlineAfter = model('    some  line abc  \nline2');
  newlineAfter.pushEditOperations(
    null,
    [autoWhitespaceOp(1, 21, 1, 21, '\n    ')],
    null
  );
  newlineAfter.pushEditOperations(null, [editOp(2, 5, 2, 5, '\nX')], null);
  const newlineAfterLines = newlineAfter.getLinesContent();
  newlineAfter.dispose();

  // Candidate line 2, then insert a newline right before the candidate line.
  const newlineBefore = model('    some  line abc  \nline2');
  newlineBefore.pushEditOperations(
    null,
    [autoWhitespaceOp(1, 21, 1, 21, '\n    ')],
    null
  );
  newlineBefore.pushEditOperations(null, [editOp(2, 1, 2, 1, '\n')], null);
  const newlineBeforeLines = newlineBefore.getLinesContent();
  newlineBefore.dispose();

  return {
    name: 'trimAutoWhitespace conflict and newline exceptions',
    conflictLines,
    newlineAfterLines,
    newlineBeforeLines,
  };
}

function trimCaseOptionsToggled(): unknown {
  const m = model('    some  line abc  \nline2');
  const stages: unknown[] = [];
  m.pushEditOperations(
    null,
    [autoWhitespaceOp(1, 21, 1, 21, '\n    ')],
    null
  );
  stages.push({ label: 'after enter 1', lines: m.getLinesContent() });
  m.updateOptions({ trimAutoWhitespace: false } as any);
  m.pushEditOperations(
    null,
    [editOp(2, 5, 2, 5, '\n')],
    null
  );
  stages.push({ label: 'after edit with trim off', lines: m.getLinesContent() });
  m.updateOptions({ trimAutoWhitespace: true } as any);
  m.pushEditOperations(
    null,
    [editOp(2, 5, 2, 5, '\n')],
    null
  );
  stages.push({ label: 'after edit with trim back on', lines: m.getLinesContent() });
  m.dispose();
  return { name: 'trimAutoWhitespace option toggled between edits', stages };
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
  'src/vs/editor/test/common/model/modelInjectedText.test.ts': execFileSync(
    'git',
    ['-C', VSCODE, 'hash-object', INJECTED_TEST_FILE],
    { encoding: 'utf8' }
  ).trim(),
  'src/vs/editor/test/browser/controller/cursor.test.ts': execFileSync(
    'git',
    ['-C', VSCODE, 'hash-object', CURSOR_TEST_FILE],
    { encoding: 'utf8' }
  ).trim(),
};

const out = {
  meta: {
    description:
      'Frozen output of the real VS Code HEAD TextModel runtime for the remaining ITextModel surface (line heights, font decorations, LineInjectedText/getLineInjectedText, trimAutoWhitespace).',
    generator:
      'test/monaco/textbuffer/reference/capture_upstream_text_model_remaining.mts',
    upstreamRepo: 'microsoft/vscode',
    upstreamCommit: vscodeHead,
    upstreamVersion: vscodeVersion,
    upstreamTestFiles: testFileHashes,
    capturedAt: new Date().toISOString(),
    sourceHarness: 'src/vs/editor/test/common/testTextModel.ts (createTextModel)',
  },
  lineHeightDecorationCase: lineHeightDecorationCase(),
  fontDecorationCase: fontDecorationCase(),
  injectedTextCase: injectedTextCase(),
  trimCases: {
    enterTwice: trimCaseEnterTwice(),
    allWhitespace: trimCaseAllWhitespace(),
    disabled: trimCaseDisabled(),
    cursorHeuristic: trimCaseCursorHeuristic(),
    applyEditsRecordsCandidates: trimCaseApplyEditsRecordsCandidates(),
    conflictAndNewlineExceptions: trimCaseConflictAndNewlineExceptions(),
    optionsToggled: trimCaseOptionsToggled(),
  },
};

const outPath = path.join(HERE, 'upstream_text_model_remaining_reference.json');
fs.writeFileSync(outPath, JSON.stringify(out, null, 1));
console.log(`Wrote ${outPath}`);
console.log(
  `lineHeightStages=${out.lineHeightDecorationCase.stages.length} fontRanges=${out.fontDecorationCase.rangeOwner0.length} injectedLine1=${out.injectedTextCase.getLineInjectedText.line1.length} trimCases=${Object.keys(out.trimCases).length}`
);
fs.rmSync(shimPath, { force: true });
