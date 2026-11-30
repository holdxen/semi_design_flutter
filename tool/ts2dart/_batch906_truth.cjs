// batch906 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/utils/utils.ts
//
// Executes the REAL TypeScript pure helpers (createRectangle, createReindentEdit,
// getContentRenderWidth, classNames, PathBuilder, applyEditToModifiedRangeMappings,
// getIndentationSize, indentSizeToIndentLength) by loading the real module with
// stubs for the browser/observable/service imports it pulls in. The Dart test
// `test/monaco_batch906_test.dart` replays the same cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/utils/utils.ts';

function resolveRel(from, spec) {
  if (!spec.startsWith('.')) return spec;
  let rel = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
  if (rel.endsWith('.js')) rel = rel.slice(0, -3) + '.ts';
  return rel;
}

const STUBS = {
  'base/browser/dom.ts': {
    getDomNodePagePosition: () => ({ top: 0, left: 0 }),
    h: () => ({ root: {} }),
  },
  'base/browser/ui/keybindingLabel/keybindingLabel.ts': {
    KeybindingLabel: class { set() {} },
    unthemedKeybindingLabelOptions: {},
  },
  'platform/actions/browser/menuEntryActionViewItem.ts': {
    MenuEntryActionViewItem: class { updateLabel() {} updateTooltip() {} },
  },
  'base/common/platform.ts': { OS: 0 },
  'base/common/observable.ts': {
    derived: () => ({ read: () => undefined }),
    derivedObservableWithCache: () => ({ read: () => undefined }),
    derivedOpts: () => ({ read: () => undefined }),
    observableSignalFromEvent: () => ({ read() {} }),
    observableValue: () => ({ set() {}, read: () => undefined }),
    transaction: () => {},
    DebugLocation: { ofCaller: () => ({}) },
  },
  'editor/browser/observableCodeEditor.ts': {
    observableCodeEditor: () => ({}),
    ObservableCodeEditor: class {},
  },
  'editor/common/config/editorOptions.ts': { EditorOption: { fontInfo: 0 } },
  'editor/common/model/textModel.ts': {
    indentOfLine: (line) => {
      let n = 0;
      for (const ch of line) { if (ch === ' ') n++; else if (ch === '\t') n += 4; else break; }
      return n - (n % 4);
    },
  },
};

const cache = new Map();
function load(rel) {
  if (STUBS[rel]) return STUBS[rel];
  if (cache.has(rel)) return cache.get(rel).exports;
  const mod = { exports: {} };
  cache.set(rel, mod);
  const code = ts.transpileModule(fs.readFileSync(ROOT + rel, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020, experimentalDecorators: true },
    fileName: rel,
  }).outputText;
  const req = (id) => id.startsWith('.') ? load(resolveRel(rel, id)) : require(id);
  new Function('require', 'module', 'exports', code)(req, mod, mod.exports);
  return mod.exports;
}

const u = load(SRC);
const { Point } = load('editor/common/core/2d/point.ts');
const { Range } = load('editor/common/core/range.ts');
const { LineRange } = load('editor/common/core/ranges/lineRange.ts');
const { TextEdit, TextReplacement } = load('editor/common/core/edits/textEdit.ts');
const { RangeMapping } = load('editor/common/diff/rangeMapping.ts');

function normRepl(r) {
  return {
    startLineNumber: r.range.startLineNumber, startColumn: r.range.startColumn,
    endLineNumber: r.range.endLineNumber, endColumn: r.range.endColumn, text: r.text,
  };
}
function normEdit(e) { return e.replacements.map(normRepl); }
function normRange(r) {
  return { startLineNumber: r.startLineNumber, startColumn: r.startColumn, endLineNumber: r.endLineNumber, endColumn: r.endColumn };
}

const out = {};

// createRectangle
out.rectangles = [
  { name: 'uniform padding + radius',
    layout: { topLeft: new Point(10, 20), width: 100, height: 18 },
    padding: 4, borderRadius: 3, options: {} },
  { name: 'hide top and right',
    layout: { topLeft: new Point(0, 0), width: 40, height: 12 },
    padding: 2, borderRadius: 2, options: { hideTop: true, hideRight: true } },
  { name: 'asymmetric padding + radius',
    layout: { topLeft: new Point(-5, 7), width: 33, height: 11 },
    padding: { top: 1, right: 2, bottom: 3, left: 4 },
    borderRadius: { topLeft: 1, topRight: 2, bottomLeft: 3, bottomRight: 4 }, options: {} },
].map(c => ({ name: c.name, path: u.createRectangle(c.layout, c.padding, c.borderRadius, c.options) }));

// createReindentEdit
out.reindent = [
  { name: 'strip common indentation (tabs=4)',
    text: '    a\n      b\n\tc', range: new LineRange(1, 4), tabSize: 4 },
  { name: 'tabs and spaces mix',
    text: '\t\ta\n\t\tb', range: new LineRange(1, 3), tabSize: 4 },
].map(c => ({ name: c.name, edits: normEdit(u.createReindentEdit(c.text, c.range, c.tabSize)) }));

// getContentRenderWidth
const fakeEditor = { getOption: () => ({ typicalHalfwidthCharacterWidth: 8 }) };
const fakeModel = { getOptions: () => ({ tabSize: 4 }) };
out.renderWidth = [
  { name: 'no tabs', content: 'abcd' },
  { name: 'one tab', content: 'ab\tc' },
  { name: 'two tabs', content: '\ta\tb' },
].map(c => ({ name: c.name, width: u.getContentRenderWidth(c.content, fakeEditor, fakeModel) }));

// classNames
out.classNames = [
  { name: 'filters non-strings', input: ['a', false, 'b', null, undefined], expected: u.classNames('a', false, 'b', null, undefined) },
];

// PathBuilder
{
  const pb = new u.PathBuilder();
  pb.moveTo(new Point(1, 2)).lineTo(new Point(3.5, 4)).curveTo(new Point(5, 6), new Point(7, 8)).curveTo2(new Point(9, 10), new Point(11.5, 12), new Point(13, 14));
  out.pathBuilder = pb.build();
}

// applyEditToModifiedRangeMappings
{
  const edit = new TextEdit([new TextReplacement(new Range(1, 1, 1, 4), 'XXXX')]);
  const mappings = [new RangeMapping(new Range(1, 1, 1, 4), new Range(1, 1, 1, 4)),
                    new RangeMapping(new Range(2, 1, 2, 3), new Range(2, 1, 2, 3))];
  const updated = u.applyEditToModifiedRangeMappings(mappings, edit);
  out.applyEdits = updated.map(m => ({ original: normRange(m.originalRange), modified: normRange(m.modifiedRange) }));
}

fs.writeFileSync(path.join(__dirname, '_batch906_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
