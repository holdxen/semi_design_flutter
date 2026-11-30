// JS-runtime truth for `base/common/diff/diff.ts`.
// Loads the real upstream TypeScript source (transpiled to CJS) and records
// `stringDiff`, `computeLevenshteinDistance` and numeric `LcsDiff` results.
// Output: docs/port-results/js_semantics_diff.json, consumed by
// test/monaco_flutter_js_semantics_diff_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const ROOT = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/';

const cache = new Map();
function resolveRel(from, spec) {
  if (!spec.startsWith('.')) return spec;
  let rel = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
  if (rel.endsWith('.js')) rel = rel.slice(0, -3) + '.ts';
  return rel;
}
function load(rel) {
  if (cache.has(rel)) return cache.get(rel).exports;
  const mod = { exports: {} };
  cache.set(rel, mod);
  const code = ts.transpileModule(fs.readFileSync(ROOT + rel, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
    fileName: rel,
  }).outputText;
  new Function('require', 'module', 'exports', code)(
    (id) => (id.startsWith('.') ? load(resolveRel(rel, id)) : require(id)),
    mod,
    mod.exports,
  );
  return mod.exports;
}

const { stringDiff, LcsDiff, StringDiffSequence, computeLevenshteinDistance } = load('base/common/diff/diff.ts');

const asTuple = (change) => [
  change.originalStart,
  change.originalLength,
  change.modifiedStart,
  change.modifiedLength,
];

const pairs = [
  ['', ''],
  ['abc', 'abc'],
  ['abc', ''],
  ['', 'abc'],
  ['abc', 'axc'],
  ['abc', 'abcabc'],
  ['abcabc', 'abc'],
  ['abcdef', 'abXdef'],
  ['abcde', 'abXde'],
  ['The quick brown fox jumps over the lazy dog', 'The quick red fox jumped over the lazy dog'],
  ['a\nb\nc\n', 'a\nx\nc\n'],
  ['let a = 1;\nlet b = 2;\n', 'let a = 1;\nlet b = 3;\nlet c = 4;\n'],
  ['a\u{1F600}b', 'a\u{1F601}b'],
  ['x\u{1F600}\u{1F601}y', 'x\u{1F601}\u{1F600}y'],
  ['\u{1F600}\u{1F600}\u{1F600}', '\u{1F600}\u{1F600}'],
];

const stringDiffCases = pairs.map(([original, modified]) => ({
  original,
  modified,
  notPretty: stringDiff(original, modified, false).map(asTuple),
  pretty: stringDiff(original, modified, true).map(asTuple),
}));

const levenshteinCases = [
  ['', ''],
  ['', 'abc'],
  ['abc', ''],
  ['abc', 'abc'],
  ['kitten', 'sitting'],
  ['flaw', 'lawn'],
  ['\u{1F600}\u{1F601}\u{1F602}', '\u{1F600}\u{1F602}'],
  // > 32 chars: exercises the bit-parallel long-string path.
  ['abcdefghijklmnopqrstuvwxyz0123456789', 'abcdefghijklmnopqrstuvwxyz01234567'],
  ['the quick brown fox jumps over the lazy dog', 'the quick brown cat jumps over a lazy dog'],
  ['\u{1F600}abcdefghijklmnopqrstuvwxyz0123456789', 'abcdefghijklmnopqrstuvwxyz0123456789\u{1F600}'],
].map(([a, b]) => ({ first: a, second: b, distance: computeLevenshteinDistance(a, b) }));

const numSeq = (arr) => ({
  getElements: () => Int32Array.from(arr),
  getStrictElement: () => null,
});
const numericPairs = [
  [[1, 2, 3, 4, 5], [1, 3, 5]],
  [[1, 2, 3], [4, 2, 3]],
  [[1, 2, 3], [1, 2, 3]],
  [[1, 2, 3, 4, 5], [0, 1, 2, 3, 4, 5]],
  [[7], []],
  [[], [8, 9]],
  [[1, 9, 2, 9, 3], [1, 2, 3]],
];
const lcsCases = numericPairs.map(([original, modified]) => {
  const notPretty = new LcsDiff(numSeq(original), numSeq(modified)).ComputeDiff(false);
  const pretty = new LcsDiff(numSeq(original), numSeq(modified)).ComputeDiff(true);
  return {
    original,
    modified,
    notPretty: { quitEarly: notPretty.quitEarly, changes: notPretty.changes.map(asTuple) },
    pretty: { quitEarly: pretty.quitEarly, changes: pretty.changes.map(asTuple) },
  };
});

// Surrogate path of stringDiff relies on CodePointDiffSequence offsets; also
// check plain StringDiffSequence on an ASCII sample.
const asciiSeq = new StringDiffSequence('abcdef');
const asciiDiff = new LcsDiff(asciiSeq, new StringDiffSequence('abXdef')).ComputeDiff(true);

const out = {
  upstream: 'vscode/src/vs/base/common/diff/diff.ts',
  stringDiff: stringDiffCases,
  levenshtein: levenshteinCases,
  lcs: lcsCases,
  asciiSequenceChanges: asciiDiff.changes.map(asTuple),
};

const target = path.join(__dirname, '..', '..', 'docs', 'port-results', 'js_semantics_diff.json');
fs.writeFileSync(target, JSON.stringify(out, null, 2) + '\n');
console.log(`wrote ${target}`);
console.log(JSON.stringify(out, null, 2));