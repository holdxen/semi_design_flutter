// batch911 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// inlineEditsInsertionView.ts
//
// Extracts the REAL `_state` and `_trimVertically` derived bodies verbatim and
// runs them against a fake editor/model. Dart test:
// test/monaco_batch911_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/inlineEditsInsertionView.ts';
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
const { Position } = load('editor/common/core/position.ts');

const src = fs.readFileSync(ROOT + SRC, 'utf8');
function sliceBody(marker, endMarker) {
  const s0 = src.indexOf(marker) + marker.length;
  return src.slice(s0, src.indexOf(endMarker, s0));
}
let stateBody = sliceBody('private readonly _state = derived(this, reader => {', '\n\t});')
  .replace(/this\._input/g, 'input').replace(/this\._editor/g, 'editor').replace(/\)!/g, ')');
const stateFn = new Function('reader', 'input', 'editor', stateBody);

let trimBody = sliceBody('private readonly _trimVertically = derived(this, reader => {', '\n\t});')
  .replace(/this\._state/g, 'stateObs').replace(/this\._editor/g, 'editor').replace(/\)!/g, ')');
const trimFn = new Function('reader', 'stateObs', 'editor', 'Position', trimBody);

function model(c) {
  return {
    getEOL: () => c.eol ?? '\n',
    getLineLength: (n) => (c.lineLengths[n] ?? 0),
    getLineContent: (n) => c.lineContents[n] ?? '',
  };
}
function editor(c) {
  const m = model(c);
  return { getModel: () => m, getLineHeightForPosition: () => c.lineHeight ?? 0, getEOL: () => c.eol ?? '\n' };
}

const stateCases = [
  { name: 'normal', input: { lineNumber: 2, startColumn: 2, text: 'abc' }, lineLengths: {}, lineContents: {} },
  { name: 'column 1 ending with eol moves up', input: { lineNumber: 3, startColumn: 1, text: 'a\n' }, lineLengths: { 3: 5, 2: 4 }, lineContents: {} },
  { name: 'no input', input: undefined, lineLengths: {}, lineContents: {} },
];
const stateOut = stateCases.map(c => {
  const r = stateFn({}, { read: () => c.input }, editor(c));
  return { name: c.name, state: r === undefined ? null : { lineNumber: r.lineNumber, column: r.column, text: r.text } };
});

const trimCases = [
  { name: 'simple two lines', state: { lineNumber: 1, column: 1, text: 'a\nb' }, lineHeight: 18 },
  { name: 'leading + trailing blank lines', state: { lineNumber: 1, column: 1, text: '\n\na\n' }, lineHeight: 20 },
  { name: 'only blank lines', state: { lineNumber: 1, column: 1, text: '\n\n' }, lineHeight: 15 },
  { name: 'no state', state: undefined, lineHeight: 10 },
];
const trimOut = trimCases.map(c => {
  const r = trimFn({}, { read: () => c.state }, editor(c), Position);
  return { name: c.name, trim: { topOffset: r.topOffset, contentHeight: r.contentHeight, linesTop: r.linesTop, linesBottom: r.linesBottom } };
});

const out = { state: stateOut, trim: trimOut };
fs.writeFileSync(path.join(__dirname, '_batch911_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
