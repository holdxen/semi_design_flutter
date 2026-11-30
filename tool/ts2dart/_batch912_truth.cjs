// batch912 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// inlineEditsLineReplacementView.ts
//
// Runs the REAL `rangesToBubbleRanges` and the REAL `_layout` derived body
// (extracted verbatim) against fake editor observables. Dart test:
// test/monaco_batch912_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inlineEditsLineReplacementView.ts';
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
const { Range } = load('editor/common/core/range.ts');
const { LineRange } = load('editor/common/core/ranges/lineRange.ts');
const { Rect } = load('editor/common/core/2d/rect.ts');
const { OffsetRange } = load('editor/common/core/ranges/offsetRange.ts');

const src = fs.readFileSync(ROOT + SRC, 'utf8');
// rangesToBubbleRanges
const rk = 'function rangesToBubbleRanges(ranges: Range[]): Range[] {';
const rs0 = src.indexOf(rk) + rk.length;
const rsEnd = src.indexOf('\n}', rs0);
let bubbleBody = src.slice(rs0, rsEnd).replace(/: Range\[\]/g, '').replace(/\)!/g, ')');
const bubbleFn = new Function('Range', 'ranges', bubbleBody);

// _layout body
const lk = 'this._layout = derived(this, reader => {';
const ls0 = src.indexOf(lk) + lk.length;
const lEnd = src.indexOf('\n\t\t});', ls0);
let layoutBody = src.slice(ls0, lEnd)
  .replace(/this\._editor/g, 'editorObs')
  .replace(/this\._modifiedLineElements/g, 'modifiedElementObs')
  .replace(/this\._maxPrefixTrim/g, 'maxPrefixTrimObs')
  .replace(/this\._edit/g, 'editObs')
  .replace(/\)!/g, ')');
const layoutFn = new Function('reader', 'modifiedElementObs', 'maxPrefixTrimObs', 'editObs',
  'editorObs', 'Rect', 'OffsetRange', layoutBody);

function rect(r) { return { left: r.left, top: r.top, right: r.right, bottom: r.bottom, width: r.width, height: r.height }; }
function normRange(r) { return { sl: r.startLineNumber, sc: r.startColumn, el: r.endLineNumber, ec: r.endColumn }; }

const bubbleCases = [
  { name: 'single line unchanged', ranges: [new Range(1, 3, 1, 7)] },
  { name: 'multi line splits', ranges: [new Range(2, 4, 5, 6)] },
  { name: 'two ranges', ranges: [new Range(1, 1, 1, 2), new Range(3, 1, 4, 2)] },
];
const bubbleOut = bubbleCases.map(c => ({
  name: c.name,
  result: bubbleFn(Range, c.ranges.map(r => new Range(r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn))).map(normRange),
}));

function fakeEditorObs(c) {
  return {
    observeLineHeightsForLineRange: () => ({ read: () => c.heights }),
    layoutInfoContentLeft: { read: () => c.contentLeft },
    layoutInfoVerticalScrollbarWidth: { read: () => c.vscroll },
    scrollLeft: { read: () => c.scrollLeft },
    scrollTop: { read: () => c.scrollTop },
    editor: {
      getModel: () => ({ getLineMaxColumn: (l) => c.maxColumns[l] ?? 1 }),
      getOffsetForColumn: (l, col) => c.offsets[`${l}:${col}`] ?? 0,
      getTopForLineNumber: (l) => c.topFor[l] ?? 0,
      getBottomForLineNumber: (l) => c.bottomFor[l] ?? 0,
    },
  };
}

const layoutCases = [
  {
    name: 'basic',
    heights: [18, 18], contentLeft: 100, vscroll: 10, scrollLeft: 0, scrollTop: 0,
    maxColumns: { 1: 10, 2: 8 }, offsets: { '1:10': 80, '2:8': 60 }, topFor: { 1: 20 }, bottomFor: { 2: 50 },
    originalRange: new LineRange(1, 3), modifiedRange: new LineRange(1, 2),
    maxPrefixTrim: { prefixTrim: 2, prefixLeftOffset: 10 }, requiredWidth: 120,
  },
  {
    name: 'scrolled + padded heights',
    heights: [20], contentLeft: 40, vscroll: 5, scrollLeft: 4, scrollTop: 5,
    maxColumns: { 1: 10, 2: 8, 3: 6 }, offsets: { '1:10': 70, '2:8': 50, '3:6': 30 }, topFor: { 1: 15 }, bottomFor: { 3: 60 },
    originalRange: new LineRange(1, 4), modifiedRange: new LineRange(1, 3),
    maxPrefixTrim: { prefixTrim: 0, prefixLeftOffset: 0 }, requiredWidth: 50,
  },
];
const layoutOut = layoutCases.map(c => {
  const edit = { originalRange: c.originalRange, modifiedRange: c.modifiedRange, modifiedLines: [], replacements: [] };
  const r = layoutFn({}, { read: () => ({ requiredWidth: c.requiredWidth }) }, { read: () => c.maxPrefixTrim }, { read: () => edit }, fakeEditorObs(c), Rect, OffsetRange);
  return {
    name: c.name,
    originalLinesOverlay: rect(r.originalLinesOverlay),
    modifiedLinesOverlay: rect(r.modifiedLinesOverlay),
    background: rect(r.background),
    lowerBackground: rect(r.lowerBackground),
    lowerText: rect(r.lowerText),
    modifiedLineHeights: r.modifiedLineHeights,
    minContentWidthRequired: r.minContentWidthRequired,
  };
});

const out = { bubble: bubbleOut, layout: layoutOut };
fs.writeFileSync(path.join(__dirname, '_batch912_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
