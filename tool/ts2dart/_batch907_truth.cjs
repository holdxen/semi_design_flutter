// batch907 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// inlineEditsWordInsertView.ts
//
// Extracts the REAL `_layout = derived(...)` body verbatim from the TS file and
// executes it against fake observables (only `this._editor`/`this._edit`/
// `this._start` bindings are rebound). The Dart test
// `test/monaco_batch907_test.dart` replays the same cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inlineEditsWordInsertView.ts';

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
const { OffsetRange } = load('editor/common/core/ranges/offsetRange.ts');

const src = fs.readFileSync(ROOT + SRC, 'utf8');
const marker = 'this._layout = derived(this, reader => {';
const startIdx = src.indexOf(marker) + marker.length;
const endIdx = src.indexOf('\n\t\t});', startIdx);
let body = src.slice(startIdx, endIdx);
body = body
  .replace(/this\._editor/g, 'editor')
  .replace(/this\._edit/g, 'edit')
  .replace(/this\._start/g, 'startObs');

const fn = new Function('reader', 'editor', 'edit', 'startObs', 'Rect', 'Point',
  'OffsetRange', 'EditorOption', body);

function read(v) { return { read: () => v }; }
function fakeEditor(c) {
  return {
    layoutInfoContentLeft: read(c.contentLeft),
    scrollLeft: read(c.scrollLeft),
    observeLineHeightForPosition: () => read(c.lineHeight),
    getOption: () => read({ typicalHalfwidthCharacterWidth: c.fontWidth }),
  };
}
function rect(r) {
  return { left: r.left, top: r.top, right: r.right, bottom: r.bottom, width: r.width, height: r.height };
}

const cases = [
  { name: 'no scroll', contentLeft: 100, start: new Point(10, 20), lineHeight: 18, fontWidth: 8, text: 'abc', scrollLeft: 0 },
  { name: 'scrolled + longer text', contentLeft: 40, start: new Point(5, 7), lineHeight: 20, fontWidth: 7, text: 'abcdefg', scrollLeft: 5 },
];

const out = cases.map(c => {
  const result = fn({}, fakeEditor(c), { text: c.text, range: { getStartPosition: () => new Point(1, 1) } },
    read(c.start), Rect, Point, OffsetRange, { fontInfo: 0 });
  return {
    name: c.name,
    modified: rect(result.modified),
    center: { x: result.center.x, y: result.center.y },
    background: rect(result.background),
    lowerBackground: rect(result.lowerBackground),
  };
});

fs.writeFileSync(path.join(__dirname, '_batch907_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
