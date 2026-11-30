// batch915 truth harness —
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/
// originalEditorInlineDiffView.ts — real `allowsTrueInlineDiffRendering`.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/originalEditorInlineDiffView.ts';
const src = fs.readFileSync(ROOT + SRC, 'utf8');
const mk = 'function allowsTrueInlineDiffRendering(mapping: DetailedLineRangeMapping): boolean {';
const s0 = src.indexOf(mk) + mk.length;
const body = src.slice(s0, src.indexOf("\n}", s0));
const fn = new Function('rangeIsSingleLine', 'mapping', body);
const rangeIsSingleLine = (r) => r.startLineNumber === r.endLineNumber;
const range = (sl, el) => ({ startLineNumber: sl, endLineNumber: el });
const cases = [
  { name: 'no innerChanges', mapping: { innerChanges: null } },
  { name: 'all single-line', mapping: { innerChanges: [{ originalRange: range(1, 1), modifiedRange: range(2, 2) }, { originalRange: range(3, 3), modifiedRange: range(4, 4) }] } },
  { name: 'one multi-line', mapping: { innerChanges: [{ originalRange: range(1, 1), modifiedRange: range(2, 2) }, { originalRange: range(3, 5), modifiedRange: range(6, 6) }] } },
];
const out = cases.map(c => ({ name: c.name, result: fn(rangeIsSingleLine, c.mapping) }));
fs.writeFileSync(path.join(__dirname, '_batch915_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
