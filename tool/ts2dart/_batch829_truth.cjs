// batch829 truth harness — contentHover.test.ts (pure logic cases only)
// 2 computeHoverPositions cases transcribed; 4 DOM/clipboard async cases skipped.
process.on('unhandledRejection', (e) => { console.error('UNHANDLED', e && e.stack || e); });
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/hover/test/browser/contentHover.test.ts');
const OUT = path.join(__dirname, 'batch829_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeRange) return [v.sl, v.sc, v.el, v.ec];
  if (v instanceof FakePosition) return [v.lineNumber, v.column];
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeRange {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
}
class FakePosition {
  constructor(lineNumber, column) { this.lineNumber = lineNumber; this.column = column; }
}
class FakeRenderedContentHover {
  static computeHoverPositions(editor, range, parts) {
    env.current.calls.push(['computeHoverPositions', norm(range), norm(parts)]);
    return { showAtPosition: new FakePosition(1, 1), showAtSecondaryPosition: new FakePosition(1, 1) };
  }
}

const deps = {
  'assert': {
    default: {
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
    },
  },
  'window.js': { mainWindow: { document: { createElement: () => ({ remove() {} }), body: { appendChild() {} } } } },
  'async.js': { DeferredPromise: class {} },
  'event.js': { Event: { toPromise: () => Promise.resolve(), filter: () => ({}) } },
  'htmlContent.js': { MarkdownString: class { appendText() { return this; } appendLink() { return this; } } },
  'lifecycle.js': { DisposableStore: class { add(x) { return x; } dispose() {} }, toDisposable: (fn) => ({ dispose: fn }) },
  'uri.js': { URI: { parse: (s) => ({ toString: () => s }) } },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'clipboardService.js': { IClipboardService: 'IClipboardService' },
  'testClipboardService.js': {
    TestClipboardService: class { constructor() { this.copied = { p: Promise.resolve('') }; } click() {} },
    RecordingClipboardService: class { constructor() { this.copied = { p: Promise.resolve('') }; } click() {} },
  },
  'markdownRenderer.js': { MarkdownRendererService: class {} },
  'core/position.js': { Position: FakePosition },
  'core/range.js': { Range: FakeRange },
  'services/languageFeatures.js': { ILanguageFeaturesService: 'ILanguageFeaturesService' },
  'testCodeEditor.js': {
    withTestCodeEditor: (text, opts, cb) => cb({ getLineDecorations: () => [] }),
    withAsyncTestCodeEditor: async (text, opts, cb) => await cb({}, {}, {}),
  },
  'links/browser/links.js': { LinkDetector: class {} },
  'contentHoverRendered.js': {
    RenderedContentHover: FakeRenderedContentHover,
    ContentHoverResult: class {},
  },
  'contentHoverTypes.js': { HoverRangeAnchor: class {} },
  'hoverOperation.js': {},
  'hoverTypes.js': { HoverStartSource: { Mouse: 0, Keyboard: 1 } },
  'markdownHoverParticipant.js': { MarkdownHoverParticipant: class { computeSync() { return []; } } },
};
function resolver(id) {
  if (id === 'assert') return deps['assert'];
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

const PURE_CASES = new Set([
  'issue #151235: Gitlens hover shows up in the wrong place',
  'issue #95328: Hover placement with word-wrap',
]);

async function main() {
  const truth = { source: 'contentHover.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      const isPure = PURE_CASES.has(name);
      env.current = { calls: [], asserts: [] };
      let skipped = !isPure;
      if (isPure) {
        try { await fn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      }
      truth.cases.push([name, JSON.stringify(norm({ skipped, calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main().catch((e) => console.error('MAIN ERR', e && e.stack || e));
