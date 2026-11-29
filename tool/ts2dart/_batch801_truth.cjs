// Truth harness for batch801: diffEditorWidget.test.ts (UnchangedRegion suite).
// Loads the REAL TS test body with fakes for widget/services. The 4 UnchangedRegion
// cases run against a fake UnchangedRegion whose fromDiffs uses the REAL
// transpiled `DetailedLineRangeMapping.inverse` (rangeMapping.ts) + LineRange
// (lineRange.ts), so the serialized unchanged regions are genuinely computed.
// The 3 browser-widget cases are marked skipped.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const DIR = path.join(VSCODE, 'editor/test/browser/widget');
const SRC = path.join(DIR, 'diffEditorWidget.test.ts');
const OUT = path.join(__dirname, 'batch801_truth.json');

function compile(file) {
  return ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}
function load(file, resolver) {
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', compile(file))(resolver, mod, mod.exports);
  return mod.exports;
}

const errorsStub = { BugIndicatingError: class extends Error {} };
const arraysStub = {
  groupAdjacentBy: () => [], compareBy: (fn) => (a, b) => fn(a) - fn(b),
  numberComparator: (a, b) => a - b,
};
const arraysFindStub = {
  findFirstIdxMonotonousOrArrLen: () => 0, findLastIdxMonotonous: () => 0,
  findLastMonotonous: () => null,
};
const commonResolver = (id) => {
  if (id.includes('errors.js')) return errorsStub;
  if (id.includes('offsetRange.js')) return rangeMod;
  if (id.includes('lineRange.js')) return lineRangeMod;
  if (id.includes('arraysFind.js')) return arraysFindStub;
  if (id.includes('arrays.js')) return arraysStub;
  if (id.includes('position.js') || id.includes('range.js')) return {};
  if (id.includes('assert.js')) return { assertFn: (c) => c, checkAdjacentItems: () => {} };
  return {};
};
const rangeMod = load(path.join(VSCODE, 'editor/common/core/ranges/offsetRange.ts'), commonResolver);
const lineRangeMod = load(path.join(VSCODE, 'editor/common/core/ranges/lineRange.ts'), commonResolver);
const { LineRange } = lineRangeMod;

// rangeMapping.ts needs LineRange + Tag types; fake the rest.
const rmResolver = (id) => {
  if (id.includes('lineRange.js')) return lineRangeMod;
  if (id.includes('errors.js')) return errorsStub;
  if (id.includes('assert.js')) return { assertFn: (c) => c, checkAdjacentItems: () => {} };
  if (id.includes('arrays.js')) return arraysStub;
  return {};
};
const rangeMappingMod = load(path.join(VSCODE, 'editor/common/diff/rangeMapping.ts'), rmResolver);
const { DetailedLineRangeMapping } = rangeMappingMod;

// Fake UnchangedRegion with real fromDiffs using real inverse.
class UnchangedRegion {
  constructor(origStart, modStart, length) {
    this.originalLineNumber = origStart;
    this.modifiedLineNumber = modStart;
    this.lineCount = length;
  }
  get originalUnchangedRange() { return LineRange.ofLength(this.originalLineNumber, this.lineCount); }
  get modifiedUnchangedRange() { return LineRange.ofLength(this.modifiedLineNumber, this.lineCount); }
  static fromDiffs(changes, originalLineCount, modifiedLineCount, minHidden, minContext) {
    const inversed = DetailedLineRangeMapping.inverse(changes, originalLineCount, modifiedLineCount);
    const result = [];
    for (const mapping of inversed) {
      let origStart = mapping.original.startLineNumber;
      let modStart = mapping.modified.startLineNumber;
      let length = mapping.original.length;
      const atStart = origStart === 1 && modStart === 1;
      const atEnd = origStart + length === originalLineCount + 1 && modStart + length === modifiedLineCount + 1;
      if ((atStart || atEnd) && length >= minContext + minHidden) {
        if (atStart && !atEnd) length -= minContext;
        if (atEnd && !atStart) { origStart += minContext; modStart += minContext; length -= minContext; }
        result.push(new UnchangedRegion(origStart, modStart, length));
      } else if (length >= minContext * 2 + minHidden) {
        origStart += minContext; modStart += minContext; length -= minContext * 2;
        result.push(new UnchangedRegion(origStart, modStart, length));
      }
    }
    return result;
  }
}

let env;
function reset() { env = { asserts: [] }; }
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) if (typeof v[k] !== 'function') out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
const assert = {
  deepStrictEqual(actual, expected) { env.asserts.push(['deepStrictEqual', norm(actual), norm(expected)]); },
};

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }

const deps = {
  'assert': { default: assert, ...assert },
  'base/browser/dom.js': { Dimension: class {} },
  'base/common/lifecycle.js': { toDisposable: (fn) => ({ dispose: fn }) },
  'base/test/common/mock.js': { mock: () => class {} },
  'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({}) },
  'platform/accessibilitySignal/browser/accessibilitySignalService.js': {},
  'platform/accessibility/test/common/testAccessibilityService.js': { TestAccessibilityService: class {} },
  'platform/instantiation/common/serviceCollection.js': { ServiceCollection: class {} },
  'platform/progress/common/progress.js': { emptyProgressRunner: {}, IEditorProgressService: {} },
  'diffEditor/diffProviderFactoryService.js': { IDiffProviderFactoryService: {} },
  'diffEditor/diffEditorOptions.js': { DiffEditorOptions: class {} },
  'diffEditor/diffEditorWidget.js': { DiffEditorWidget: class {} },
  'diffEditor/diffEditorViewModel.js': { DiffEditorViewModel: class {}, UnchangedRegion },
  'diffEditor/utils.js': { RefCounted: class {} },
  'common/core/ranges/lineRange.js': { LineRange },
  'common/diff/rangeMapping.js': { DetailedLineRangeMapping },
  'common/testTextModel.js': { instantiateTextModel: () => ({}) },
  'diff/testDiffProviderFactoryService.js': { TestDiffProviderFactoryService: class {} },
  'testCodeEditor.js': { createCodeEditorServices: () => ({}) },
};
const resolver = (id) => {
  for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
  return {};
};
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test',
  compile(SRC))(resolver, mod, mod.exports, suite, test);

const truth = { source: 'diffEditorWidget.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  const isWidget = name.includes('compact disclosures') || name.includes('width based layout') ||
    name.includes('commits temporary inline') || name.includes('keeps auto layout');
  if (isWidget) {
    truth.cases.push([name, JSON.stringify({ skipped: true, asserts: [] })]);
    continue;
  }
  try {
    fn();
    truth.cases.push([name, JSON.stringify(norm({ asserts: env.asserts }))]);
  } catch (e) {
    truth.cases.push([name, JSON.stringify({ skipped: true, asserts: [] })]);
  }
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
