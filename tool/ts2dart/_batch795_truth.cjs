// Truth harness for batch795: outlineModel.test.ts (test-file port).
// Loads the REAL TS outlineModel.ts + the REAL TS test body (transpiled), with
// fakes for the service/URI/model/lifecycle modules. The 3 synchronous
// updateMarker cases run against the real OutlineElement/OutlineGroup logic;
// their asserted marker counts are recorded. The 2 async service cases
// (create cached / cached-cancel) are marked skipped (browser/debounce heavy).
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC_MODEL = path.join(VSCODE, 'editor/contrib/documentSymbols/browser/outlineModel.ts');
const SRC_TEST = path.join(VSCODE, 'editor/contrib/documentSymbols/test/browser/outlineModel.test.ts');
const OUT = path.join(__dirname, 'batch795_truth.json');

function compile(file) {
  return ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}
function load(file, resolver, extra) {
  const mod = { exports: {} };
  let code = compile(file);
  if (extra) code += extra;
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

// --- Range fake (semantics from range.ts) ----------------------------------
class Range {
  constructor(a, b, c, d) {
    this.startLineNumber = a; this.startColumn = b;
    this.endLineNumber = c; this.endColumn = d;
  }
  static areIntersecting(a, b) {
    if (a.endLineNumber < b.startLineNumber || (a.endLineNumber === b.startLineNumber && a.endColumn <= b.startColumn)) return false;
    if (b.endLineNumber < a.startLineNumber || (b.endLineNumber === a.startLineNumber && b.endColumn <= a.startColumn)) return false;
    return true;
  }
  static compareRangesUsingStarts(a, b) {
    if (a && b) {
      const al = a.startLineNumber | 0, bl = b.startLineNumber | 0;
      if (al === bl) {
        const ac = a.startColumn | 0, bc = b.startColumn | 0;
        if (ac === bc) {
          const ae = a.endLineNumber | 0, be = b.endLineNumber | 0;
          if (ae === be) return (a.endColumn | 0) - (b.endColumn | 0);
          return ae - be;
        }
        return ac - bc;
      }
      return al - bl;
    }
    return a ? -1 : (b ? 1 : 0);
  }
}

const SymbolKind = { Boolean: 27 };
const MarkerSeverity = { Error: 8, Warning: 4, Info: 2, Hint: 1 };

function binarySearch(array, value, comparator) {
  let low = 0, high = array.length - 1;
  while (low <= high) {
    const mid = ((low + high) / 2) | 0;
    const cmp = comparator(array[mid], value);
    if (cmp === 0) return mid;
    if (cmp < 0) low = mid + 1; else high = mid - 1;
  }
  return ~(low);
}
function coalesceInPlace(array) {
  let to = 0;
  for (const el of array) if (el !== undefined) array[to++] = el;
  array.length = to;
}

const deps = {
  'base/common/arrays.js': { binarySearch, coalesceInPlace, equals: (a, b) => a === b },
  'base/common/cancellation.js': {
    CancellationToken: { None: { isCancellationRequested: false, onCancellationRequested: () => ({ dispose() {} }) } },
    CancellationTokenSource: class { constructor() { this.token = { onCancellationRequested: () => ({ dispose() {} }) }; } cancel() {} dispose() {} },
  },
  'base/common/errors.js': { onUnexpectedExternalError: () => {} },
  'base/common/iterator.js': { Iterable: { from: (x) => x } },
  'base/common/map.js': { LRUCache: class {} },
  'base/common/strings.js': { commonPrefixLength: () => 0 },
  'base/common/uri.js': { URI: { file: (p) => ({ path: p, toString: () => p }) } },
  'common/core/position.js': { Position: class {}, IPosition: class {} },
  'common/core/range.js': { Range, IRange: class {} },
  'common/model.js': {},
  'common/languages.js': { DocumentSymbol: class {}, SymbolKind },
  'platform/markers/common/markers.js': { MarkerSeverity },
  'common/services/languageFeatureDebounce.js': {},
  'platform/instantiation/common/instantiation.js': { createDecorator: () => ({}) },
  'platform/instantiation/common/extensions.js': { InstantiationType: {}, registerSingleton: () => {} },
  'common/services/model.js': {},
  'base/common/lifecycle.js': { DisposableStore: class { clear() {} dispose() {} add() {} } },
  'common/languageFeatureRegistry.js': { LanguageFeatureRegistry: class {} },
  'common/services/languageFeatures.js': {},
};
const resolver = (id) => {
  for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
  return {};
};

const model = load(SRC_MODEL, resolver);
const { OutlineElement, OutlineGroup } = model;

// --- capture asserted marker counts from the real test bodies --------------
let env;
function reset() { env = { asserts: [] }; }

function norm(v) {
  if (v === null || v === undefined) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) if (typeof v[k] !== 'function') out[k] = norm(v[k]);
    return out;
  }
  return String(v);
}

const assert = {
  strictEqual(actual, expected) { env.asserts.push(['strictEqual', norm(actual), norm(expected)]); },
};

let cases = [];
function suite(name, fn) { fn(); }
function test(name, fn) { cases.push([name, fn]); }
function setup(fn) {}
function teardown(fn) {}

// helpers reused from the test body
function fakeSymbolInformation(range, name = 'foo') {
  return { name, detail: 'fake', kind: SymbolKind.Boolean, tags: [], selectionRange: range, range };
}
function fakeMarker(range) {
  return { ...range, owner: 'ffff', message: 'test', severity: MarkerSeverity.Error, resource: null };
}

function loadTest() {
  const testDeps = {
    'assert': { default: assert, ...assert },
    'base/common/cancellation.js': deps['base/common/cancellation.js'],
    'base/common/lifecycle.js': deps['base/common/lifecycle.js'],
    'base/common/uri.js': deps['base/common/uri.js'],
    'common/core/range.js': { Range },
    'common/languages.js': { DocumentSymbol: class {}, SymbolKind },
    'common/services/languageFeatureDebounce.js': {},
    'common/services/languageFeaturesService.js': { LanguageFeaturesService: class {} },
    'common/services/model.js': {},
    'test/common/testTextModel.js': { createModelServices: () => ({ get: () => ({}) }), createTextModel: () => ({}) },
    'platform/log/common/log.js': { NullLogService: class {} },
    'platform/markers/common/markers.js': { IMarker: class {}, MarkerSeverity },
    'browser/outlineModel.js': model,
    'base/test/common/mock.js': { mock: () => class {} },
    'platform/environment/common/environment.js': {},
    'base/test/common/utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => {} },
  };
  const r = (id) => {
    for (const [k, v] of Object.entries(testDeps)) if (id.endsWith(k)) return v;
    return {};
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
    compile(SRC_TEST))(r, mod, mod.exports, suite, test, setup, teardown);
}
loadTest();

const truth = { source: 'outlineModel.test.ts', cases: [] };
for (const [name, fn] of cases) {
  reset();
  const isAsync = fn.constructor.name === 'AsyncFunction';
  if (isAsync) {
    truth.cases.push([name, JSON.stringify({ skipped: true, asserts: [] })]);
    continue;
  }
  fn();
  truth.cases.push([name, JSON.stringify(norm({ asserts: env.asserts }))]);
}
fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
