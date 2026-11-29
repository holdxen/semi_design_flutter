// Truth harness for batch789: dropIntoEditorController.ts.
// Loads the REAL TypeScript source with fakes for the editor / services /
// async / data-transfer modules, records getInitialActiveEditIndex and
// getDropEdits results.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/dropOrPasteInto/browser/dropIntoEditorController.ts');
const OUT = path.join(__dirname, 'batch789_truth.json');

function transpile() {
  return ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}

function norm(v, seen = new Set()) {
  if (v === undefined || v === null) return null;
  if (typeof v === 'string' || typeof v === 'number' || typeof v === 'boolean') return v;
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.map((x) => norm(x, seen));
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (typeof v[k] === 'function') continue;
      out[k] = norm(v[k], seen);
    }
    return out;
  }
  return String(v);
}

class HierarchicalKind {
  constructor(value) { this.value = value; }
  equals(other) { return this.value === other.value; }
  contains(other) {
    return this.equals(other) || this.value === '' ||
      other.value.startsWith(this.value + HierarchicalKind.sep);
  }
  intersects(other) { return this.contains(other) || other.contains(this); }
  append(parts) { return new HierarchicalKind((this.value ? [this.value, ...parts] : parts).join('.')); }
}
HierarchicalKind.sep = '.';
HierarchicalKind.None = new HierarchicalKind('@@none@@');
HierarchicalKind.Empty = new HierarchicalKind('');

function makeDeps(env) {
  class RawContextKey { constructor(id) { this.id = id; } toNegated() { return new RawContextKey('!' + this.id); } }
  class Disposable { _register(o) { return o; } dispose() {} }
  class DisposableStore { constructor() { this.items = []; } add(o) { this.items.push(o); return o; } dispose() {} }
  class VSDataTransfer { constructor() { this.entries = []; } get size() { return this.entries.length; } replace(type, value) { this.entries.push([type, value]); } }
  return {
    'base/common/actions.js': {},
    'base/common/arrays.js': { coalesce: (a) => a.filter((x) => !!x) },
    'base/common/async.js': {
      CancelablePromise: class {},
      createCancelablePromise: (fn) => ({ cancel: () => env.journal.push(['cancel']) }),
      raceCancellation: async (p) => await p,
    },
    'base/common/cancellation.js': { CancellationToken: {} },
    'base/common/dataTransfer.js': { VSDataTransfer },
    'base/common/errors.js': { isCancellationError: () => false },
    'base/common/hierarchicalKind.js': { HierarchicalKind },
    'base/common/lifecycle.js': { Disposable, DisposableStore, toDisposable: (fn) => ({ dispose: fn }) },
    'nls.js': { localize: (k, m) => typeof m === 'string' ? m : m.message },
    'platform/configuration/common/configuration.js': {},
    'platform/contextkey/common/contextkey.js': { RawContextKey },
    'platform/dnd/browser/dnd.js': { LocalSelectionTransfer: { getInstance: () => ({ hasData: () => false, getData: () => null }) } },
    'platform/instantiation/common/instantiation.js': {},
    'browser/dataTransfer.js': { toExternalVSDataTransfer: (d) => d },
    'browser/editorBrowser.js': {},
    'common/config/editorOptions.js': { EditorOption: {} },
    'common/core/position.js': {},
    'common/core/range.js': { Range: class {} },
    'common/editorCommon.js': {},
    'common/languages.js': {},
    'common/model.js': {},
    'common/services/languageFeatures.js': {},
    'common/services/treeViewsDnd.js': { DraggedTreeItemsIdentifier: class {} },
    'common/services/treeViewsDndService.js': {},
    'editorState/browser/editorState.js': { CodeEditorStateFlag: {}, EditorStateCancellationTokenSource: class { constructor() { this.token = {}; } } },
    'inlineProgress/browser/inlineProgress.js': { InlineProgressManager: class {} },
    'dropIntoEditorContribution.js': { PreferredDropConfiguration: {} },
    'edit.js': { sortEditsByYieldTo: (edits) => edits },
    'postEditWidget.js': { PostEditWidgetManager: class {} },
  };
}

function loadModule(env) {
  const deps = makeDeps(env);
  const resolver = (id) => {
    for (const [k, v] of Object.entries(deps)) if (id.endsWith(k)) return v;
    return new Proxy({}, { get: () => () => {} });
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', transpile())(resolver, mod, mod.exports);
  return mod.exports;
}

const truth = { source: 'dropIntoEditorController.ts', cases: [] };

function makeController(env) {
  const mod = loadModule(env);
  const editor = {
    getContribution: () => null,
    onDropIntoEditor: (h) => ({ dispose() {} }),
  };
  const configService = {
    getValue: (key, opts) => key === 'editor.dropIntoEditor.preferences' ? env.preferred : undefined,
  };
  const insta = {
    createInstance: (type, id, editor, ...rest) => ({ clear() {}, tryShowSelector() {} }),
  };
  const languageFeatures = { documentDropEditProvider: { ordered: () => env.providers || [] } };
  const treeService = {};
  const controller = new mod.DropIntoEditorController(editor, insta, configService, languageFeatures, treeService);
  return { mod, controller };
}

function run(name, fn) {
  const env = { journal: [], preferred: undefined, providers: [] };
  const { mod, controller } = makeController(env);
  const value = fn(controller, mod, env);
  truth.cases.push([name, JSON.parse(JSON.stringify(norm(value)))]);
}

// getInitialActiveEditIndex cases
run('index_no_preference', (p) => {
  const model = { uri: 'file:///test' };
  const edits = [{ kind: new HierarchicalKind('a.b') }, { kind: new HierarchicalKind('x') }];
  return p.getInitialActiveEditIndex(model, edits);
});

run('index_exact_match', (p, mod, env) => {
  env.preferred = ['a.b'];
  const model = { uri: 'file:///test' };
  const edits = [
    { kind: new HierarchicalKind('a.b.c') },
    { kind: new HierarchicalKind('x') },
  ];
  return p.getInitialActiveEditIndex(model, edits);
});

run('index_prefix_match', (p, mod, env) => {
  env.preferred = ['a'];
  const model = { uri: 'file:///test' };
  const edits = [
    { kind: new HierarchicalKind('x.y') },
    { kind: new HierarchicalKind('a.b') },
  ];
  return p.getInitialActiveEditIndex(model, edits);
});

run('index_multi_preference_first_wins', (p, mod, env) => {
  env.preferred = ['x', 'a'];
  const model = { uri: 'file:///test' };
  const edits = [
    { kind: new HierarchicalKind('a.b') },
    { kind: new HierarchicalKind('x.y') },
  ];
  return p.getInitialActiveEditIndex(model, edits);
});

run('index_no_match_falls_back', (p, mod, env) => {
  env.preferred = ['z'];
  const model = { uri: 'file:///test' };
  const edits = [
    { kind: new HierarchicalKind('a.b') },
    { kind: new HierarchicalKind('x') },
  ];
  return p.getInitialActiveEditIndex(model, edits);
});

// getDropEdits: provider aggregation + providerId injection.
function runAsync(name, fn) {
  const env = { journal: [], preferred: undefined, providers: [] };
  const { mod, controller } = makeController(env);
  fn(controller, mod, env).then((value) => {
    truth.cases.push([name, JSON.parse(JSON.stringify(norm(value)))]);
    fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
    console.log('wrote', OUT, truth.cases.length, 'cases');
  });
}

runAsync('get_drop_edits', async (p, mod, env) => {
  // Two providers returning edits; fake provideDropEdits via a global hook.
  global.__dropEditsByProvider = {
    p1: [{ kind: new HierarchicalKind('a.b'), handledMimeType: 'text/x' }],
    p2: [{ kind: new HierarchicalKind('x') }],
  };
  // Patch env's provideDropEdits through the module deps resolver is not exposed;
  // instead call getDropEdits with providers whose provideDocumentDropEdits is
  // read directly by the real module. Build real-shaped provider objects.
  const providers = [
    { id: 'p1', provideDocumentDropEdits: async () => ({ edits: global.__dropEditsByProvider.p1, dispose() {} }) },
    { id: 'p2', provideDocumentDropEdits: async () => ({ edits: global.__dropEditsByProvider.p2, dispose() {} }) },
  ];
  const result = await p.getDropEdits(providers, {}, {}, {}, {});
  return { edits: result.edits.map((e) => ({ kind: e.kind && e.kind.value, providerId: e.providerId })) };
});


console.log('wrote', OUT, truth.cases.length, 'cases');
