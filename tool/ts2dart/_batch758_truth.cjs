// Truth harness for batch758: multiDiffEditorWidget.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake DOM / editor / view-model / services / observable modules.
// Every case starts from a fresh `env`, so no fake state leaks between cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const SRC = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/editor/browser/widget/multiDiffEditor/multiDiffEditorWidget.ts';
const OUT = path.join(__dirname, 'batch758_truth.json');

// ---------------------------------------------------------------------------
// Resettable fake environment
// ---------------------------------------------------------------------------
let env;
const OBS_NAMES = [
  'dimension',
  'viewModel',
  'diffLayoutOptions',
  'paddingBottomPx',
  'widgetImplValue',
];

function reset() {
  env = {
    obsNameIdx: 0,
    implCounter: 0,
    vmCounter: 0,
    creates: [],
    hotReads: [],
    autoruns: [],
    transactions: 0,
    derivedCounter: 0,
    sets: [],
    mutableSets: [],
    mutableClears: 0,
    disposals: [],
    editorCalls: [],
    eventRegistrations: [],
    impls: [],
    implCtor: null,
    activeControl: null,
    visibleItems: [],
    viewState: 'vs0',
    focusMode: 'none',
    implFocusResult: true,
  };
}

function norm(v) {
  if (v === undefined) return null;
  if (v && typeof v === 'object' && v.__obs) return 'obs:' + v.name;
  if (v && typeof v === 'object' && typeof v.name === 'string') return v.name;
  if (Array.isArray(v)) return v.map(norm);
  if (v && typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k]);
    return out;
  }
  return v;
}

class Obs {
  constructor(initial, name) {
    this.__obs = true;
    this.name = name || OBS_NAMES[env.obsNameIdx++] || ('extra' + env.obsNameIdx);
    this._v = initial;
  }
  get() {
    return this._v;
  }
  read() {
    return this._v;
  }
  set(v, tx) {
    env.sets.push([this.name, norm(v), tx === undefined ? null : norm(tx)]);
    this._v = v;
  }
}
function observableValue(owner, initial, name) {
  return new Obs(initial, name);
}
const reader = {
  read: (o) => o.get(),
  store: { name: 'store' },
};
function derived(owner, fn) {
  return {
    name: 'derived' + (++env.derivedCounter),
    get: () => fn(reader),
    read: (r) => fn(r || reader),
  };
}
function transaction(fn) {
  env.transactions++;
  fn({ name: 'tx' });
}

class DisposableStore {
  constructor() {
    this.items = [];
    this._isDisposed = false;
  }
  add(x) {
    this.items.push(x);
    return x;
  }
  get isDisposed() {
    return this._isDisposed;
  }
  dispose() {
    if (this._isDisposed) return;
    this._isDisposed = true;
    const items = this.items.slice();
    this.items.length = 0;
    for (const item of items) {
      if (item && typeof item.dispose === 'function') item.dispose();
    }
  }
}
class Disposable {
  constructor() {
    this._store = new DisposableStore();
  }
  _register(x) {
    return this._store.add(x);
  }
  dispose() {
    this._store.dispose();
  }
}
class MutableDisposable {
  constructor() {
    this._value = undefined;
  }
  get value() {
    return this._value;
  }
  set value(v) {
    if (v === this._value) return;
    if (this._value && typeof this._value.dispose === 'function') this._value.dispose();
    this._value = v;
    env.mutableSets.push(v ? norm(v) : null);
  }
  clear() {
    env.mutableClears++;
    this.value = undefined;
  }
  dispose() {
    this.clear();
    env.disposals.push('mutableDisposable');
  }
}
function autorun(fn) {
  const d = { dispose() {} };
  env.autoruns.push(fn);
  fn(reader);
  return d;
}
function readHotReloadableExport(value, r) {
  const n = norm(value);
  env.hotReads.push(n);
  if (n === 'MultiDiffEditorWidgetImpl' && env.implCtor) return env.implCtor;
  return value;
}
function eventFromObservableLight(obs) {
  env.eventRegistrations.push(obs && obs.__obs ? obs.name : norm(obs));
  return () => ({ dispose() {} });
}
function getMultiDiffEditorVariantConfiguration(variant) {
  return { name: 'cfg:' + variant };
}

// Fake constructors / values used by the real source module.
const DiffEditorItemTemplate = { name: 'DiffEditorItemTemplate' };
const MultiDiffEditorViewModel = { name: 'MultiDiffEditorViewModel' };
function makeImplCtor(name) {
  return { name };
}
const MultiDiffEditorWidgetImpl = makeImplCtor('MultiDiffEditorWidgetImpl');

function makeEditor(implId, kind) {
  const name = 'editor:' + implId + ':' + kind;
  return {
    name,
    hasTextFocus() {
      const v = env.focusMode === kind;
      env.editorCalls.push([name, 'hasTextFocus', v]);
      return v;
    },
    focus() {
      env.editorCalls.push([name, 'focus']);
    },
  };
}

function makeImpl(ctorName) {
  const id = 'impl' + (++env.implCounter);
  const calls = [];
  const impl = {
    __impl: true,
    name: id,
    ctorName,
    calls,
    activeControl: observableValue(null, env.activeControl, 'activeControl:' + id),
    visibleDiffItems: observableValue(null, env.visibleItems, 'visibleDiffItems:' + id),
    layoutDebugState: { name: 'debug:' + id },
    dispose() {
      env.disposals.push(id);
      calls.push(['dispose']);
    },
    getViewState() {
      const v = { name: env.viewState };
      calls.push(['getViewState']);
      return v;
    },
    setPreserveFocusOnLoad(v) {
      calls.push(['setPreserveFocusOnLoad', v]);
    },
    setViewState(v, tx) {
      calls.push(['setViewState', norm(v), tx === undefined ? null : norm(tx)]);
    },
    clearPendingRestorationState() {
      calls.push(['clearPendingRestorationState']);
    },
    focus() {
      calls.push(['focus']);
      return env.implFocusResult;
    },
    reveal(resource, options) {
      calls.push(['reveal', norm(resource), norm(options)]);
    },
    tryGetCodeEditor(resource) {
      calls.push(['tryGetCodeEditor', norm(resource)]);
      return {
        diffEditor: { name: 'diffEditor:' + id },
        editor: { name: 'codeEditor:' + id },
      };
    },
    getRootElement() {
      calls.push(['getRootElement']);
      return { name: 'root:' + id };
    },
    getContextKeyService() {
      calls.push(['getContextKeyService']);
      return { name: 'ctxKey:' + id };
    },
    getScopedInstantiationService() {
      calls.push(['getScopedInstantiationService']);
      return { name: 'scopedInst:' + id };
    },
    resetWidthBasedLayout() {
      calls.push(['resetWidthBasedLayout']);
    },
    findDocumentDiffItem(resource) {
      calls.push(['findDocumentDiffItem', norm(resource)]);
      return { name: 'docDiff:' + id };
    },
    goToNextChange() {
      calls.push(['goToNextChange']);
    },
    goToPreviousChange() {
      calls.push(['goToPreviousChange']);
    },
  };
  const control = {
    name: 'control:' + id,
    getOriginalEditor: () => makeEditor(id, 'original'),
    getModifiedEditor: () => makeEditor(id, 'modified'),
  };
  impl.activeControl.set(control);
  env.impls.push(impl);
  return impl;
}

function createInstance(ctor, ...args) {
  const n = norm(ctor);
  env.creates.push([n, ...args.map(norm)]);
  if (n === 'MultiDiffEditorViewModel') {
    return { name: 'vm' + (++env.vmCounter) };
  }
  return makeImpl(n);
}

const element = { name: 'element' };
const factory = { name: 'factory' };
const diffEditorOptions = { name: 'dopts' };
const instantiationService = { name: 'instantiationService', createInstance };

// ---------------------------------------------------------------------------
// Load the real TS module with fake dependencies.
// ---------------------------------------------------------------------------
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: {
    module: ts.ModuleKind.CommonJS,
    target: ts.ScriptTarget.ES2020,
  },
}).outputText;
const mod = { exports: {} };
new Function('require', 'module', 'exports', code)((id) => {
  const deps = [
    ['dom.js', {}],
    ['event.js', { Event: { fromObservableLight: eventFromObservableLight } }],
    ['hotReloadHelpers.js', { readHotReloadableExport }],
    ['lifecycle.js', { Disposable, MutableDisposable }],
    ['observable.js', { autorun, derived, observableValue, transaction }],
    ['uri.js', { URI: class {} }],
    ['instantiation.js', {}],
    ['contextkey.js', {}],
    ['range.js', { Range: class {} }],
    ['editorOptions.js', {}],
    ['editorCommon.js', {}],
    ['multiDiffEditor.js', {}],
    ['editorBrowser.js', {}],
    ['diffEditorWidget.js', { DiffEditorWidget: class {} }],
    ['colors.js', {}],
    ['diffEditorItemTemplate.js', { DiffEditorItemTemplate }],
    ['model.js', {}],
    ['multiDiffEditorOptions.js', {
      getMultiDiffEditorVariantConfiguration,
      MultiDiffEditorVariant: {},
    }],
    ['multiDiffEditorViewModel.js', {
      DocumentDiffItemViewModel: { name: 'DocumentDiffItemViewModel' },
      MultiDiffEditorViewModel,
    }],
    ['multiDiffEditorWidgetImpl.js', { MultiDiffEditorWidgetImpl }],
    ['workbenchUIElementFactory.js', {}],
  ];
  for (const [k, v] of deps) {
    if (id.endsWith(k)) return v;
  }
  return {};
}, mod, mod.exports);
const { MultiDiffEditorWidget } = mod.exports;

// ---------------------------------------------------------------------------
// Per-case fixtures (all close over the freshly reset `env`)
// ---------------------------------------------------------------------------
function makeWidget(opts = {}) {
  return new MultiDiffEditorWidget(
    element,
    factory,
    {
      variant: opts.variant || 'cards',
      diffEditorOptions,
    },
    instantiationService,
  );
}

function resource(name) {
  return { name };
}

function snap(w) {
  const apiImpl = w._widgetImpl.get();
  return {
    creates: env.creates,
    hotReads: env.hotReads,
    autoruns: env.autoruns.length,
    transactions: env.transactions,
    sets: env.sets,
    mutable: {
      sets: env.mutableSets,
      clears: env.mutableClears,
    },
    disposals: env.disposals,
    editorCalls: env.editorCalls,
    eventRegistrations: env.eventRegistrations,
    observables: {
      dimension: norm(w._dimension.get()),
      viewModel: norm(w.viewModel.get()),
      diffLayoutOptions: norm(w._diffLayoutOptions.get()),
      paddingBottomPx: norm(w._paddingBottomPx.get()),
      widgetImplValue: norm(w._widgetImplValue.get()),
    },
    impls: env.impls.map((i) => ({
      id: i.name,
      ctorName: i.ctorName,
      calls: i.calls,
      activeControl: norm(i.activeControl.get()),
      visibleDiffItems: norm(i.visibleDiffItems.get()),
    })),
    widget: {
      variant: w._variant,
      activeControl: norm(w.getActiveControl()),
      visibleDiffItems: norm(w.visibleDiffItems.get()),
      debugState: norm(apiImpl.layoutDebugState),
    },
  };
}

async function run(name, fn) {
  reset();
  const actual = await fn();
  truth.cases.push([name, { asserts: [['json', JSON.stringify(actual)]] }]);
}

const truth = { cases: [] };

(async () => {
  await run('constructorDefaults', () => {
    const w = makeWidget();
    return snap(w);
  });

  await run('constructorNoCardsNonCompact', () => {
    const w = makeWidget({ variant: 'noCardsNonCompact' });
    return snap(w);
  });

  await run('hotReloadReplacesImpl', () => {
    const w = makeWidget();
    env.implCtor = makeImplCtor('ImplReloaded');
    env.autoruns[0]();
    return snap(w);
  });

  await run('hotReloadFocusOriginal', () => {
    const w = makeWidget();
    env.focusMode = 'original';
    w.setViewModel({ name: 'vmA' }, { viewState: { name: 'vsRestore' } });
    env.implCtor = makeImplCtor('ImplReloaded');
    env.autoruns[0]();
    return snap(w);
  });

  await run('hotReloadFocusModified', () => {
    const w = makeWidget();
    env.focusMode = 'modified';
    env.implCtor = makeImplCtor('ImplReloaded');
    env.autoruns[0]();
    return snap(w);
  });

  await run('setVariantSame', () => {
    const w = makeWidget();
    w.setVariant('cards');
    return snap(w);
  });

  await run('setVariantDifferent', () => {
    const w = makeWidget();
    w.setVariant('noCards');
    return snap(w);
  });

  await run('reveal', () => {
    const w = makeWidget();
    w.reveal(resource('res1'), { range: { name: 'range1' }, highlight: true });
    return snap(w);
  });

  await run('revealWithoutOptions', () => {
    const w = makeWidget();
    w.reveal(resource('res2'));
    return snap(w);
  });

  await run('createViewModel', () => {
    const w = makeWidget();
    const vm = w.createViewModel({ name: 'model1' });
    return { ...snap(w), created: norm(vm) };
  });

  await run('setViewModelWithViewState', () => {
    const w = makeWidget();
    w.setViewModel({ name: 'vmA' }, {
      preserveFocus: true,
      viewState: { name: 'vsRestore' },
    });
    return snap(w);
  });

  await run('setViewModelWithoutViewState', () => {
    const w = makeWidget();
    w.setViewModel({ name: 'vmB' });
    return snap(w);
  });

  await run('setViewModelAfterDispose', () => {
    const w = makeWidget();
    w.dispose();
    w.setViewModel({ name: 'vmC' }, { preserveFocus: true });
    return snap(w);
  });

  await run('layout', () => {
    const w = makeWidget();
    w.layout({ width: 100, height: 200 });
    return snap(w);
  });

  await run('setRenderSideBySideFalseThenTrue', () => {
    const w = makeWidget();
    w.setRenderSideBySide(false);
    w.setRenderSideBySide(true);
    return snap(w);
  });

  await run('setRenderSideBySideWithInlineOption', () => {
    const w = makeWidget();
    w.setRenderSideBySide(false, { useInlineViewWhenSpaceIsLimited: true });
    return snap(w);
  });

  await run('setViewModeSideBySide', () => {
    const w = makeWidget();
    w.setViewMode('sideBySide');
    return snap(w);
  });

  await run('setViewModeInline', () => {
    const w = makeWidget();
    w.setViewMode('inline');
    return snap(w);
  });

  await run('setDiffLayoutOptionsAutomatic', () => {
    const w = makeWidget();
    w.setDiffLayoutOptions('automatic');
    return snap(w);
  });

  await run('setDiffLayoutOptionsAutomaticNoRepeatReset', () => {
    const w = makeWidget();
    w.setDiffLayoutOptions('automatic');
    w.setDiffLayoutOptions('automatic', 'on');
    return snap(w);
  });

  await run('toggleRenderSideBySide', () => {
    const w = makeWidget();
    w.toggleRenderSideBySide();
    w.toggleRenderSideBySide();
    return snap(w);
  });

  await run('setDiffWordWrap', () => {
    const w = makeWidget();
    w.setRenderSideBySide(true);
    w.setDiffWordWrap('inherit');
    return snap(w);
  });

  await run('setPaddingBottom', () => {
    const w = makeWidget();
    w.setPaddingBottom(42);
    return snap(w);
  });

  await run('derivedActiveControlAndVisibleItems', () => {
    env.activeControl = { name: 'controlExternal' };
    env.visibleItems = [{ name: 'vi1' }, { name: 'vi2' }];
    const w = makeWidget();
    const active = norm(w.getActiveControl());
    const visible = norm(w.visibleDiffItems.get());
    return { ...snap(w), active, visible };
  });

  await run('forwardingMethods', () => {
    const w = makeWidget();
    const results = {
      focus: w.focus(),
      viewState: norm(w.getViewState()),
      debugState: norm(w.getLayoutDebugState()),
      codeEditor: norm(w.tryGetCodeEditor(resource('resF'))),
      rootElement: norm(w.getRootElement()),
      ctxKey: norm(w.getContextKeyService()),
      scopedInst: norm(w.getScopedInstantiationService()),
      docDiff: norm(w.findDocumentDiffItem(resource('resD'))),
    };
    w.setViewState({ name: 'vsSet' });
    w.resetWidthBasedLayout();
    w.goToNextChange();
    w.goToPreviousChange();
    return { ...snap(w), results };
  });

  await run('dispose', () => {
    const w = makeWidget();
    w.dispose();
    return snap(w);
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
