// batch822 truth harness — openerService.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes OpenerService /
// URI / editorService / commandService / platform services / assert, records
// per-case open()-call fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/test/browser/services/openerService.test.ts');
const OUT = path.join(__dirname, 'batch822_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeURI) return { scheme: v.scheme, path: v.path, fragment: v.fragment, toStringValue: v.toString() };
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeURI {
  constructor(scheme, path, fragment = '') { this.scheme = scheme; this.path = path; this.fragment = fragment; }
  toString() { return this.scheme + '://' + this.path + (this.fragment ? '#' + this.fragment : ''); }
  with(change) {
    if (change.query !== undefined) this.query = change.query;
    if (change.fragment !== undefined) this.fragment = change.fragment;
    return this;
  }
}
// A selection object that provides all fields the test body reads.
const PLACEHOLDER_SELECTION = {
  startLineNumber: 1, startColumn: 1, endLineNumber: undefined, endColumn: undefined,
};
class FakeEditorService {
  constructor() {
    this.lastInput = { options: { selection: PLACEHOLDER_SELECTION }, resource: { fragment: '' } };
  }
}
class FakeOpenerService {
  constructor(editorService, commandService) {
    this.editorService = editorService;
    this.commandService = commandService;
    env.current.calls.push(['newOpenerService', commandService ? 'commandService' : 'nullCommandService']);
  }
  async open(uri, options) {
    env.current.calls.push(['open', norm(uri), norm(options)]);
    // Real OpenerService delegates command: URIs to commandService.executeCommand.
    if (uri && uri.scheme === 'command' && this.commandService && typeof this.commandService.executeCommand === 'function') {
      await this.commandService.executeCommand(uri.path, ...(options && options.arguments ? options.arguments : []));
    }
    return true;
  }
  registerOpener(opener) { env.current.calls.push(['registerOpener']); return { dispose() {} }; }
  registerValidator(fn) { env.current.calls.push(['registerValidator', typeof fn]); return { dispose() {} }; }
  registerExternalUriResolver(resolver) { env.current.calls.push(['registerExternalUriResolver']); return { dispose() {} }; }
  registerExternalOpener(opener) { env.current.calls.push(['registerExternalOpener']); return { dispose() {} }; }
  setDefaultExternalOpener(opener) { env.current.calls.push(['setDefaultExternalOpener']); return { dispose() {} }; }
  async resolveExternalUri(uri, options) { env.current.calls.push(['resolveExternalUri', norm(uri)]); return { uri, resolved: true, dispose() {} }; }
}
class FakeDisposable {
  constructor() {}
  dispose() {}
}
class FakeDisposableStore {
  add(x) { return x; }
  dispose() {}
}

const deps = {
  'assert': {
    default: {
      strictEqual(a, b, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      deepStrictEqual(a, b, msg) { env.current.asserts.push(['deepStrictEqual', 'EXPECTED', norm(b), norm(msg)]); },
      ok(v, msg) { env.current.asserts.push(['ok', 'EXPECTED', v ? true : 'falsy', norm(msg)]); },
      fail(msg) { env.current.asserts.push(['fail', 'EXPECTED', norm(msg)]); },
    },
  },
  'lifecycle.js': { Disposable: FakeDisposable, DisposableStore: FakeDisposableStore, toDisposable: (fn) => ({ dispose: fn }) },
  'uri.js': {
    URI: {
      parse(s) {
        const m = /^([a-zA-Z][\w+.-]*):\/*(.*)$/.exec(s);
        const scheme = m ? m[1] : 'file';
        const rest = m ? m[2] : s;
        const hashIdx = rest.indexOf('#');
        const path = hashIdx >= 0 ? rest.substring(0, hashIdx) : rest;
        const fragment = hashIdx >= 0 ? rest.substring(hashIdx + 1) : '';
        return new FakeURI(scheme, path, fragment);
      },
      file: (p) => new FakeURI('file', p),
    },
  },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'browser/services/openerService.js': { OpenerService: FakeOpenerService },
  'editorTestServices.js': { TestCodeEditorService: class extends FakeEditorService {} },
  'commands.js': {
    CommandsRegistry: { registerCommand: () => ({ dispose() {} }) },
    ICommandService: 'ICommandService',
  },
  'nullCommandService.js': { NullCommandService: {} },
  'editor.js': { ITextEditorOptions: class {}, ViewColumn: { ACTIVE: -1, ONE: 1, TWO: 2 } },
  'network.js': {
    Schemas: { http: 'http', https: 'https', file: 'file', command: 'command', mailto: 'mailto' },
    matchesScheme: (uri, scheme) => uri && uri.scheme === scheme,
    matchesSomeScheme: (uri, ...schemes) => uri && schemes.includes(uri.scheme),
  },
  'testThemeService.js': { TestThemeService: class {} },
  'opener.js': {
    IExternalOpener: 'IExternalOpener',
    IExternalUriOpenerService: 'IExternalUriOpenerService',
    ExternalUriOpenerPriority: { Option: 0, Default: 1, Preferred: 2 },
    OpenExternalOptions: class {},
  },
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
let setupFn = () => {}, teardownFn = () => {};
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

async function main() {
  const truth = { source: 'openerService.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      setupFn();
      try { await fn(); teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
