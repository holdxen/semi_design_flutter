// batch910 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// inlineEditsCustomView.ts
//
// Extracts the REAL `getState` `rect` derived body verbatim and runs it against
// fake observables (content state injected) for the three placements
// (end / below / above). Dart test: test/monaco_batch910_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inlineEditsCustomView.ts';
function resolveRel(from, spec) {
  if (!spec.startsWith('.')) return spec;
  let rel = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
  if (rel.endsWith('.js')) rel = rel.slice(0, -3) + '.ts';
  return rel;
}
const cache = new Map();
function load(rel) {
  if (cache.has(rel)) return cache.get(rel).exports;
  const mod = { exports: {} };
  cache.set(rel, mod);
  const code = ts.transpileModule(fs.readFileSync(ROOT + rel, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
    fileName: rel,
  }).outputText;
  new Function('require', 'module', 'exports', code)((id) => id.startsWith('.') ? load(resolveRel(rel, id)) : require(id), mod, mod.exports);
  return mod.exports;
}
const { Rect } = load('editor/common/core/2d/rect.ts');

const src = fs.readFileSync(ROOT + SRC, 'utf8');
const mk = 'const rect = derived(this, reader => {';
const s0 = src.indexOf(mk) + mk.length;
const end = src.indexOf('\n\t\t});', s0);
let body = src.slice(s0, end).replace(/this\._editorObs/g, 'editorObs').replace(/let position: 'end' \| 'below' \| 'above';/, 'let position;');
const fn = new Function('reader', 'contentState', 'editorObs', 'displayLocation',
  'startLineNumber', 'endLineNumber', 'fitsInsideViewport', 'Rect', 'EditorOption', 'MIN_END_OF_LINE_PADDING', 'PADDING_VERTICALLY', 'PADDING_HORIZONTALLY',
  'HORIZONTAL_OFFSET_WHEN_ABOVE_BELOW', 'VERTICAL_OFFSET_WHEN_ABOVE_BELOW', body);

function run(c) {
  const reader = { store: {} };
  const contentState = { read: () => c.cs };
  const editorObs = {
    getOption: () => ({ read: () => ({ typicalHalfwidthCharacterWidth: c.w }) }),
    layoutInfoContentLeft: { read: () => c.contentLeft },
    observeLineHeightForLine: () => ({ recomputeInitiallyAndOnChange: () => ({ read: () => c.lineHeight }) }),
    scrollTop: { read: () => c.scrollTop },
    scrollLeft: { read: () => c.scrollLeft },
    editor: { getTopForLineNumber: (n) => c.topFor[n] ?? 0 },
  };
  const displayLocation = { content: c.content, style: 1, range: c.range };
  return fn(reader, contentState, editorObs, displayLocation, c.range.startLineNumber, c.range.endLineNumber, c.fits, Rect, { fontInfo: 0 }, 14, 0, 4, 4, 2);
}
function rect(r) { return { left: r.left, top: r.top, right: r.right, bottom: r.bottom, width: r.width, height: r.height }; }

const cases = [
  {
    name: 'end placement',
    range: { startLineNumber: 1, endLineNumber: 1, startColumn: 1, endColumn: 4 },
    cs: { lineWidth: 100, lineWidthBelow: 50, lineWidthAbove: undefined, startContentLeftOffset: 95, endContentLeftOffset: 95 },
    w: 8, contentLeft: 100, lineHeight: 18, scrollTop: 0, scrollLeft: 0, topFor: { 1: 20 }, fits: true, content: 'abc',
  },
  {
    name: 'below placement',
    range: { startLineNumber: 1, endLineNumber: 1, startColumn: 1, endColumn: 4 },
    cs: { lineWidth: 500, lineWidthBelow: 5, lineWidthAbove: undefined, startContentLeftOffset: 100, endContentLeftOffset: 100 },
    w: 8, contentLeft: 50, lineHeight: 20, scrollTop: 10, scrollLeft: 3, topFor: { 2: 40 }, fits: false, content: 'abc',
  },
  {
    name: 'above placement',
    range: { startLineNumber: 2, endLineNumber: 3, startColumn: 1, endColumn: 4 },
    cs: { lineWidth: 500, lineWidthBelow: undefined, lineWidthAbove: 5, startContentLeftOffset: 100, endContentLeftOffset: 100 },
    w: 8, contentLeft: 50, lineHeight: 22, scrollTop: 5, scrollLeft: 0, topFor: { 1: 15 }, fits: false, content: 'abcdef',
  },
];
const out = cases.map(c => ({ name: c.name, rect: rect(run(c)) }));
fs.writeFileSync(path.join(__dirname, '_batch910_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
