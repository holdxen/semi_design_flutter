// Truth harness for batch784:
// editor/contrib/stickyScroll/browser/stickyScrollProvider.ts.
// Loads the REAL TypeScript source (transpiled) and fakes the editor /
// services / model provider / lifecycle / arrays modules. Exercises the
// candidate-selection recursion against the document-symbol tree from the
// official stickyScroll.test.ts first case.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/stickyScroll/browser/stickyScrollProvider.ts');
const OUT = path.join(__dirname, 'batch784_truth.json');

function transpile(file) {
  return ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}

function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (typeof v[k] === 'function') continue;
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

// Real binarySearch port (matches base/common/arrays.ts).
function binarySearch(array, key, comparator) {
  let low = 0, high = array.length - 1;
  while (low <= high) {
    const mid = ((low + high) / 2) | 0;
    const cmp = comparator(array[mid], key);
    if (cmp === 0) return mid;
    if (cmp < 0) low = mid + 1; else high = mid - 1;
  }
  if (low === 0) return -1;
  return -(high + 1) - 1 + 1; // placeholder, corrected below
}
// Exact insertion-point semantics from Monaco:
// returns -(insertion index) - 1 when not found, where insertion index is low.
function binarySearch2(array, key, comparator) {
  let low = 0, high = array.length;
  while (low < high) {
    const mid = ((low + high) / 2) | 0;
    if (comparator(array[mid], key) < 0) low = mid + 1; else high = mid;
  }
  // Monaco's binarySearch returns `low` if exact match else `-low - 1`.
  if (low < array.length && comparator(array[low], key) === 0) return low;
  return -low - 1;
}

class StickyRange { constructor(a, b) { this.startLineNumber = a; this.endLineNumber = b; } }
class StickyElement { constructor(range, children, parent) { this.range = range; this.children = children; this.parent = parent; } }
class StickyModel { constructor(uri, version, element, providerId) { this.uri = uri; this.version = version; this.element = element; this.outlineProviderId = providerId; } }

// The document-symbol tree from the official test (selectionRange used as sticky range).
function makeStickyTree() {
  // StickyRange = (selectionRange.startLineNumber, symbol.range.endLineNumber)
  const function1 = new StickyElement(new StickyRange(10, 11), [], null);
  const functionOfClass = new StickyElement(new StickyRange(9, 12), [function1], null);
  const testClass = new StickyElement(new StickyRange(7, 12), [functionOfClass], null);
  const foo = new StickyElement(new StickyRange(1, 3), [], null);
  const bar = new StickyElement(new StickyRange(13, 14), [], null);
  const root = new StickyElement(undefined, [foo, testClass, bar], null);
  function1.parent = functionOfClass;
  functionOfClass.parent = testClass;
  foo.parent = root; testClass.parent = root; bar.parent = root;
  return root;
}

const truth = { source: 'stickyScrollProvider.ts', cases: [] };

function loadModule(env) {
  const deps = {
    'base/common/lifecycle.js': {
      Disposable: class { constructor() {} _register(o) { return o; } dispose() {} },
      DisposableStore: class { add(o) { return o; } clear() { env.journal.push(['storeClear']); } dispose() {} },
      toDisposable: (fn) => ({ dispose: fn }),
    },
    'base/common/async.js': {
      RunOnceScheduler: class { constructor(fn, delay) { this.fn = fn; this.delay = delay; } schedule() { env.journal.push(['schedule']); } dispose() {} },
    },
    'base/common/arrays.js': { binarySearch: binarySearch2 },
    'base/common/event.js': {
      Event: { None: {} },
      Emitter: class { constructor() { this.listeners = []; } get event() { return (h) => { this.listeners.push(h); return { dispose() {} }; }; } fire(v) { env.journal.push(['fire']); } dispose() {} },
    },
    'base/common/cancellation.js': {
      CancellationTokenSource: class { constructor() { this.token = { isCancellationRequested: false }; } dispose() { env.journal.push(['ctsDispose']); } },
    },
    'base/common/position.js': { Position: class { constructor(a, b) { this.lineNumber = a; this.column = b; } } },
    'base/common/core/position.js': { Position: class { constructor(a, b) { this.lineNumber = a; this.column = b; } } },
    'common/core/position.js': { Position: class { constructor(a, b) { this.lineNumber = a; this.column = b; } } },
    'editor/common/core/position.js': { Position: class { constructor(a, b) { this.lineNumber = a; this.column = b; } } },
    'base/common/core/range.js': { Range: class { constructor(a, b, c, d) { this.startLineNumber = a; this.startColumn = b; this.endLineNumber = c; this.endColumn = d; } } },
    'editor/common/core/range.js': { Range: class { constructor(a, b, c, d) { this.startLineNumber = a; this.startColumn = b; this.endLineNumber = c; this.endColumn = d; } } },
    'common/core/range.js': { Range: class { constructor(a, b, c, d) { this.startLineNumber = a; this.startColumn = b; this.endLineNumber = c; this.endColumn = d; } } },
    'stickyScrollElement.js': { StickyElement, StickyModel, StickyRange },
    'stickyScrollModelProvider.js': { StickyModelProvider: class { constructor() {} update() { return Promise.resolve(env.model); } dispose() {} } },
    'editor/common/config/editorOptions.js': { EditorOption: { stickyScroll: 'stickyScroll' } },
    // service interfaces are type-only at runtime
    'editorBrowser.js': {},
    'common/services/languageFeatures.js': {},
    'common/languages/languageConfigurationRegistry.js': {},
  };
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return new Proxy({}, { get: () => () => {} });
  };
  const code = transpile(SRC);
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

function makeEditor(env) {
  return {
    onDidChangeConfiguration: (h) => ({ dispose() {} }),
    onDidChangeModel: (h) => ({ dispose() {} }),
    onDidChangeHiddenAreas: (h) => ({ dispose() {} }),
    onDidChangeModelContent: (h) => ({ dispose() {} }),
    getOption: () => ({ enabled: true }),
    hasModel: () => true,
    getModel: () => ({
      isTooLargeForTokenization: () => false,
      isValidRange: () => true,
    }),
    getLineHeightForPosition: () => 19,
    _getViewModel: () => ({
      getHiddenAreas: () => env.hiddenRanges ?? null,
    }),
  };
}

async function run(name, fn) {
  const env = { journal: [], model: new StickyModel({}, 1, makeStickyTree(), 'outline') };
  const mod = loadModule(env);
  const editor = makeEditor(env);
  const langFeatures = { documentSymbolProvider: { onDidChange: () => ({ dispose() {} }) } };
  const langConfig = {};
  const provider = new mod.StickyLineCandidateProvider(editor, langFeatures, langConfig);
  await provider.update();
  env.journal.length = 0; // clear construction journal
  const value = fn(provider, env, mod);
  truth.cases.push([name, { journal: env.journal.slice(), result: JSON.parse(JSON.stringify(norm(value))) }]);
}

async function main() {
  await run('range_1_4', (p) => p.getCandidateStickyLinesIntersecting(new StickyRange(1, 4)));
  await run('range_8_10', (p) => p.getCandidateStickyLinesIntersecting(new StickyRange(8, 10)));
  await run('range_10_13', (p) => p.getCandidateStickyLinesIntersecting(new StickyRange(10, 13)));
  await run('range_empty', (p) => p.getCandidateStickyLinesIntersecting(new StickyRange(20, 25)));
  await run('hidden_ranges', (p, env) => {
    // Hide line 7 and 8-9 -> candidate (7,11) and (9,11) should be filtered.
    // candidate (7,11): start=7 >= 7 && end=11 <= 7+1=8? no -> kept
    // candidate (9,11): start=9 >= 8 && end=11 <= 9+1=10? no -> kept
    // Use a wide hidden range that covers both fully.
    env.hiddenRanges = [
      { startLineNumber: 7, endLineNumber: 11, startColumn: 1, endColumn: 1 },
    ];
    return p.getCandidateStickyLinesIntersecting(new StickyRange(8, 10));
  });
  await run('updateIndex_cases', (p) => ({
    minus1: p.updateIndex(-1),
    minus2: p.updateIndex(-2),
    minus5: p.updateIndex(-5),
    zero: p.updateIndex(0),
    three: p.updateIndex(3),
  }));
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => { console.error(e); process.exit(1); });
