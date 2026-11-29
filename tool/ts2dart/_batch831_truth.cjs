// batch831 truth harness — wordWrapIndicator.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes testViewModel /
// WordWrapIndicatorOverlay / ViewContext / viewEvents / sinon / assert,
// records per-case input fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/browser/view/wordWrapIndicator.test.ts');
const OUT = path.join(__dirname, 'batch831_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeViewModel {
  constructor(text, options) {
    this.text = text; this.options = options;
    this.viewLayout = {
      setMaxLineWidth: (w) => env.current.calls.push(['setMaxLineWidth', w]),
      setScrollPosition: (p) => env.current.calls.push(['setScrollPosition', norm(p)]),
    };
    env.current.calls.push(['testViewModel', norm(text), norm(options)]);
  }
  getLineCount() { return this.text.length; }
  getViewportViewLineRenderingData() { env.current.calls.push(['getViewportViewLineRenderingData']); return { content: '' }; }
  setMaxLineWidth(w) { env.current.calls.push(['setMaxLineWidth', w]); }
}
class FakeModel {
  getVersionId() { return 1; }
  getLineCount() { return 1; }
  getLineMaxColumn(n) { return 10; }
  deltaDecorations(oldIds, newDecorations) { env.current.calls.push(['deltaDecorations', norm(newDecorations)]); return []; }
}
class FakeConfiguration {
  updateOptions(opts) { env.current.calls.push(['updateOptions', norm(opts)]); }
  options = {};
}
class FakeOverlay {
  constructor(viewContext) { env.current.calls.push(['newOverlay']); }
  prepareRender(ctx) { env.current.calls.push(['prepareRender']); }
  render(startLineNumber, lineNumber) { env.current.calls.push(['render', startLineNumber, lineNumber]); return ''; }
  dispose() { env.current.calls.push(['overlayDispose']); }
  onDecorationsChanged() { return false; }
  onFlushed() { return false; }
  onLineMappingChanged() { return false; }
  onLinesChanged() { return false; }
  onLinesDeleted() { return false; }
  onLinesInserted() { return false; }
  onTokensChanged() { return false; }
  onZonesChanged() { return false; }
  onScrollChanged() { return false; }
  onConfigurationChanged() { return false; }
  onDidRender() { env.current.calls.push(['onDidRender']); }
  shouldRender() { env.current.calls.push(['shouldRender']); return false; }
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'sinon': {
    spy: () => ({ callCount: 0, restore() {} }),
    default: { spy: () => ({ callCount: 0, restore() {} }) },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'testThemeService.js': { TestColorTheme: class {} },
  'renderingContext.js': { RenderingContext: class { constructor() {} } },
  'wordWrapIndicator.js': { WordWrapIndicatorOverlay: FakeOverlay },
  'editorCommon.js': { ScrollType: { Smooth: 0, Immediate: 1 } },
  'core/range.js': { Range: class {} },
  'core/selection.js': { Selection: class { constructor(sl, sc, el, ec) {} } },
  'viewEvents.js': {
    ViewScrollChangedEvent: class {}, ViewDecorationsChangedEvent: class {},
    ViewFlushedEvent: class {}, ViewLineMappingChangedEvent: class {},
    ViewLinesChangedEvent: class {}, ViewLinesDeletedEvent: class {},
    ViewLinesInsertedEvent: class {}, ViewTokensChangedEvent: class {}, ViewZonesChangedEvent: class {},
    ViewConfigurationChangedEvent: class {},
  },
  'viewLayout/viewLinesViewportData.js': { ViewportData: class { constructor(...args) {} } },
  'viewModel/viewContext.js': { ViewContext: class { constructor(config, theme, vm) {} } },
  'testViewModel.js': {
    testViewModel(text, options, cb) {
      cb(new FakeViewModel(text, options), new FakeModel(), new FakeConfiguration());
    },
  },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
  if (id === 'sinon') return deps['sinon'];
  for (const [suffix, value] of Object.entries(deps)) {
    if (suffix !== 'assert' && id.endsWith(suffix)) return value;
  }
  throw new Error('unresolved dep: ' + id);
}

const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const suites = [];
let currentSuite = null;
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, () => {}, () => {});

function main() {
  const truth = { source: 'wordWrapIndicator.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
