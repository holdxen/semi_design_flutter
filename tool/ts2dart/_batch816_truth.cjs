// batch816 truth harness — snippetVariables.test.ts
// Loads the REAL TS test body (bfbf12b) via transpile, fakes SnippetParser/
// Variable/resolvers/services/sinon/assert, records each case's resolve-call
// fingerprint + official EXPECTED (actual not compared).
process.on('unhandledRejection', () => {});
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VS = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VS, 'editor/contrib/snippet/test/browser/snippetVariables.test.ts');
const OUT = path.join(__dirname, 'batch816_truth.json');

const env = { cases: [], current: null };
function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (v instanceof FakeResolver) return { kind: v._kind };
  if (v instanceof FakeSelection) return [v.sl, v.sc, v.el, v.ec];
  if (v instanceof FakeURI) return { scheme: v.scheme, path: v.path, fsPath: v.fsPath, toStringValue: v.toString() };
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k], seen);
    return out;
  }
  return String(v);
}
class FakeResolver {
  constructor(kind) { this._kind = kind; }
  resolve(variable) {
    env.current.calls.push(['resolve', this._kind, variable.name]);
    return 'PLACEHOLDER';
  }
}
class FakeURI {
  constructor(scheme, path) {
    this.scheme = scheme; this.path = path;
    this.fsPath = path;
  }
  toString() { return this.scheme + '://' + this.path; }
}
class FakeSelection {
  constructor(sl, sc, el, ec) { this.sl = sl; this.sc = sc; this.el = el; this.ec = ec; }
}
class FakeVariable {
  constructor(name) {
    this.name = name;
    this.children = [];
  }
  resolve(resolver) {
    const value = resolver.resolve(this);
    if (value) this.children = ['resolved'];
    return value;
  }
  toString() { return 'PLACEHOLDER:' + this.name; }
}
class FakeSnippet {
  constructor(text) {
    this.text = text;
    const m = /\$([A-Za-z_][A-Za-z0-9_]*)/.exec(text);
    this.children = [new FakeVariable(m ? m[1] : '')];
  }
  toString() { return 'SNIPPET:' + this.text; }
  resolveVariables(resolver) {
    for (const c of this.children) c.resolve(resolver);
    return this;
  }
}

const deps = {
  'assert': {
    default: {
      ok(value, msg) { env.current.asserts.push(['ok', 'EXPECTED', value ? true : 'falsy', norm(msg)]); },
      strictEqual(actual, expected, msg) { env.current.asserts.push(['strictEqual', 'EXPECTED', norm(expected), norm(msg)]); },
    },
  },
  'lifecycle.js': {
    DisposableStore: class { add(x) { return x; } clear() {} dispose() {} },
    toDisposable: (fn) => ({ dispose: fn }),
  },
  'path.js': { sep: '/', posix: { sep: '/' }, win32: { sep: '\\' } },
  'platform.js': { isWindows: false },
  'resources.js': { dirname: (uri) => { const p = uri.path; const i = p.lastIndexOf('/'); return new FakeURI(uri.scheme, i >= 0 ? p.substring(0, i) : ''); }, extUriBiasedIgnorePathCase: {} },
  'uri.js': { URI: { parse: (s) => { const m = /^([a-z]+):\/*(.*)$/i.exec(s); return new FakeURI(m ? m[1] : 'file', m ? m[2] : s); }, file: (p) => new FakeURI('file', p) } },
  'mock.js': { mock: () => class {} },
  'utils.js': { ensureNoDisposablesAreLeakedInTestSuite: () => ({ add(x) { return x; } }) },
  'core/selection.js': { Selection: FakeSelection },
  'snippetParser.js': {
    SnippetParser: class {
      parse(text) { return new FakeSnippet(text); }
    },
    Variable: FakeVariable,
    Text: class {},
    VariableResolver: class {},
  },
  'snippetVariables.js': {
    CompositeSnippetVariableResolver: class extends FakeResolver { constructor(delegates) { super('composite'); this.delegates = delegates; } },
    ModelBasedVariableResolver: class extends FakeResolver { constructor(label, model) { super('model'); } },
    SelectionBasedVariableResolver: class extends FakeResolver { constructor() { super('selection'); } },
    ClipboardBasedVariableResolver: class extends FakeResolver { constructor() { super('clipboard'); } },
    CommentBasedVariableResolver: class extends FakeResolver { constructor() { super('comment'); } },
    TimeBasedVariableResolver: class extends FakeResolver { constructor() { super('time'); } },
    WorkspaceBasedVariableResolver: class extends FakeResolver { constructor() { super('workspace'); } },
  },
  'testTextModel.js': {
    createTextModel(text, lang, opts, uri) {
      env.current.calls.push(['createTextModel', text, norm(uri)]);
      return { getValue() { return text; }, dispose() {}, uri };
    },
  },
  'testLanguageConfigurationService.js': { TestLanguageConfigurationService: class {} },
  'suggestOvertypingCapturer.js': { OvertypingCapturer: class {} },
  'label.js': { ILabelService: 'ILabelService' },
  'workspace.js': {
    Workspace: class { constructor(configPath, folders) { this.configPath = configPath; this.folders = folders; } },
    toWorkspaceFolder: (uri) => ({ uri }),
    toWorkspaceFolders: (folders, configPath) => folders.map((f) => ({ uri: new FakeURI('file', f.path) })),
    WORKSPACE_EXTENSION: 'workspace',
    isSingleFolderWorkspaceIdentifier: () => false,
    toWorkspaceIdentifier: () => ({}),
    isEmptyWorkspaceIdentifier: () => true,
  },
  'testWorkspace.js': {
    Workspace: class { constructor(workspaceConfigPath, folders, configuration) { this.configPath = workspaceConfigPath; this.folders = folders; } },
    toWorkspaceFolder: (uri) => ({ uri }),
    toWorkspaceFolders: (folders, configPath) => folders.map((f) => ({ uri: FakeURI.file ? FakeURI.file(f.path) : new FakeURI('file', f.path) })),
  },
  'workspaces.js': {
    IWorkspaceContextService: class {},
    toWorkspaceFolders: (folders, configPath) => folders.map((f) => ({ uri: new FakeURI('file', f.path) })),
  },
  'sinon': {
    useFakeTimers: (opts) => ({ restore() {}, tick() {} }),
    stub: () => ({ returns() {}, callsFake() {} }),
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
let setupFn = () => {}, teardownFn = () => {};
function suite(name, fn) { currentSuite = { name, tests: [] }; suites.push(currentSuite); fn(); currentSuite = null; }
function test(name, fn) { currentSuite.tests.push([name, fn]); }
function setup(fn) { setupFn = fn; }
function teardown(fn) { teardownFn = fn; }
const mod = { exports: {} };
new Function('require', 'module', 'exports', 'suite', 'test', 'setup', 'teardown',
  code)(resolver, mod, mod.exports, suite, test, setup, teardown);

function main() {
  const truth = { source: 'snippetVariables.test.ts', cases: [] };
  for (const s of suites) {
    for (const [name, fn] of s.tests) {
      env.current = { calls: [], asserts: [] };
      try { setupFn(); fn(); teardownFn(); } catch (e) { env.current.asserts.push(['error', 'EXPECTED', e.message]); }
      truth.cases.push([name, JSON.stringify(norm({ calls: env.current.calls, asserts: env.current.asserts }))]);
    }
  }
  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
  console.log('wrote', OUT, truth.cases.length, 'cases');
}
main();
