// batch909 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/jumpToView.ts
//
// Extracts the REAL `_layout = derived(...)` body verbatim and runs it against
// fake observables. The Dart test `test/monaco_batch909_test.dart` replays it.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/jumpToView.ts';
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
const { Point } = load('editor/common/core/2d/point.ts');
const { Rect } = load('editor/common/core/2d/rect.ts');

const src = fs.readFileSync(ROOT + SRC, 'utf8');
const mk = 'private readonly _layout = derived(this, reader => {';
const s0 = src.indexOf(mk) + mk.length;
const end = src.indexOf('\n\t});', s0);
let body = src.slice(s0, end)
  .replace(/this\._data/g, 'dataObs')
  .replace(/this\._editor/g, 'editor')
  .replace(/this\._pos/g, 'pos');
const fn = new Function('reader', 'dataObs', 'editor', 'pos', 'Rect', 'constObservable', body);

const constObservable = (v) => ({ read: () => v });
const reader = {};

function run(c) {
  const data = { read: () => c.data };
  const editor = {
    observeLineHeightForLine: () => ({ read: () => c.lineHeight }),
    scrollLeft: { read: () => c.scrollLeft },
    layoutInfo: { read: () => ({ contentLeft: c.contentLeft }) },
  };
  const pos = { read: () => c.point };
  return fn(reader, data, editor, pos, Rect, constObservable);
}

const cases = [
  { name: 'basic', data: { jumpToPosition: { lineNumber: 3, column: 5 } }, lineHeight: 18, scrollLeft: 0, contentLeft: 100, point: new Point(10, 20) },
  { name: 'scrolled', data: { jumpToPosition: { lineNumber: 1, column: 2 } }, lineHeight: 22, scrollLeft: 7, contentLeft: 50, point: new Point(5, 6) },
  { name: 'no data', data: undefined, lineHeight: 0, scrollLeft: 0, contentLeft: 0, point: new Point(0, 0) },
];
const out = cases.map(c => {
  const r = run(c);
  return {
    name: c.name,
    widgetRect: r === undefined ? null : {
      left: r.widgetRect.left, top: r.widgetRect.top,
      width: r.widgetRect.width, height: r.widgetRect.height,
    },
  };
});
fs.writeFileSync(path.join(__dirname, '_batch909_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
