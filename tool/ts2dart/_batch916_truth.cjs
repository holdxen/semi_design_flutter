// batch916 truth harness —
// longDistanceHint/longDistancePreviewEditor.ts — real
// `expandLineRangeWithContext` and `growUntilVariableBoundaries`.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');
const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';
const SRC = 'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsViews/longDistanceHint/longDistancePreviewEditor.ts';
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
const src = fs.readFileSync(ROOT + SRC, 'utf8');

function slice(marker) {
  const s0 = src.indexOf(marker) + marker.length;
  return src.slice(s0, src.indexOf('\n}', s0));
}
const expandFn = new Function('targetLineNumber', 'contextLineCount', 'lineCount', 'LineRange', slice('function expandLineRangeWithContext(targetLineNumber: number, contextLineCount: number, lineCount: number): LineRange {'));
let growBody = slice('function growUntilVariableBoundaries(textModel: ITextModel, range: Range, maxGrow: number): Range {').replace(/\((\w+): number\): boolean/g, '($1)');
const growFn = new Function('textModel', 'range', 'maxGrow', 'Range', growBody);

const expandCases = [
  { target: 5, ctx: 0, count: 10 },
  { target: 1, ctx: 2, count: 10 },
  { target: 10, ctx: 1, count: 10 },
];
const expandOut = expandCases.map(c => {
  const r = expandFn(c.target, c.ctx, c.count, LineRange);
  return { ...c, start: r.startLineNumber, endExclusive: r.endLineNumberExclusive };
});

const textModel = { getLineContent: () => 'const fooBar = baz;' };
const growCases = [
  { name: 'inside variable', range: [1, 8, 1, 10], maxGrow: 5 },
  { name: 'maxGrow limit', range: [1, 8, 1, 10], maxGrow: 1 },
  { name: 'at boundary', range: [1, 7, 1, 7], maxGrow: 5 },
];
const growOut = growCases.map(c => {
  const r = growFn(textModel, new Range(c.range[0], c.range[1], c.range[2], c.range[3]), c.maxGrow, Range);
  return { name: c.name, start: r.startColumn, endColumn: r.endColumn, startLine: r.startLineNumber, endLine: r.endLineNumber };
});

const out = { expand: expandOut, grow: growOut };
fs.writeFileSync(path.join(__dirname, '_batch916_truth.json'), JSON.stringify(out, null, 2) + '\n');
console.log(JSON.stringify(out, null, 2));
