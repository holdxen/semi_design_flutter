// batch913 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// inlineEditsWordReplacementView.ts
//
// Extracts the REAL `_layout` derived body and runs it against fake observables
// (no alternative action branch). Dart test: test/monaco_batch913_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inlineEditsWordReplacementView.ts';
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
const mk = 'this._layout = derived(this, reader => {';
const s0 = src.indexOf(mk) + mk.length;
const end = src.indexOf('\n\t\t});', s0);
let body = src.slice(s0, end)
  .replace(/this\._renderTextEffect/g, 'renderTextEffect')
  .replace(/this\._start/g, 'startObs')
  .replace(/this\._end/g, 'endObs')
  .replace(/this\._editor/g, 'editorObs')
  .replace(/this\._viewData/g, 'viewData')
  .replace(/this\._keybindingService/g, 'keybindingService')
  .replace(/modifiedLineHeight/g, 'lineHeightObs')
  .replace(/altCount/g, 'altCountObs')
  .replace(/altModifierActive/g, 'altModifierActiveObs');
const fn = new Function('reader', 'renderTextEffect', 'startObs', 'endObs', 'editorObs',
  'viewData', 'keybindingService', 'lineHeightObs', 'altCountObs', 'altModifierActiveObs',
  'Point', 'Rect', 'EditorOption', 'localize', 'inlineSuggestCommitAlternativeActionId', body);

function rect(r) { return { left: r.left, top: r.top, right: r.right, bottom: r.bottom, width: r.width, height: r.height }; }

const cases = [
  { name: 'basic', start: new Point(10, 20), end: new Point(50, 20), lineHeight: 18, scrollLeft: 0, text: 'hello', fontWidth: 8 },
  { name: 'scrolled', start: new Point(0, 10), end: new Point(20, 10), lineHeight: 20, scrollLeft: 4, text: 'abc', fontWidth: 8 },
];
const out = cases.map(c => {
  const r = fn(
    {},
    { read: () => undefined },
    { read: () => c.start },
    { read: () => c.end },
    { scrollLeft: { read: () => c.scrollLeft }, getOption: () => ({ read: () => ({ typicalHalfwidthCharacterWidth: c.fontWidth }) }) },
    { edit: { text: c.text, range: { startLineNumber: 1, endLineNumber: 1, startColumn: 1, endColumn: 1 } }, editorType: 'textEditor', alternativeAction: undefined },
    null,
    { read: () => c.lineHeight },
    { read: () => null },
    { read: () => false },
    Point, Rect, { fontInfo: 0 },
    (k, msg, a, b) => msg, 'alt',
  );
  return {
    name: c.name,
    originalLine: rect(r.originalLine),
    codeLine: rect(r.codeLine),
    modifiedLine: rect(r.modifiedLine),
    lowerBackground: rect(r.lowerBackground),
    lineHeight: r.lineHeight,
  };
});
fs.writeFileSync(path.join(__dirname, '_batch913_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
