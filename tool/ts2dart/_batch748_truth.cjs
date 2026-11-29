// Truth harness for batch748: multiDiffEditorViewModel.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake lifecycle / observable / async / editor / model / service modules.
// Every case starts from a fresh `env` so no fake state leaks between cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const SRC = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/editor/browser/widget/multiDiffEditor/multiDiffEditorViewModel.ts';
const OUT = path.join(__dirname, 'batch748_truth.json');

// ---------------------------------------------------------------------------
// Resettable fake environment
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = {
    nextId: 1,
    synthetic: [],
    optionCreates: [],
    optionUpdates: [],
    diffVMCreates: [],
    itemCreates: [],
    waitsForState: 0,
    timeouts: 0,
    refNewCalls: 0,
    currentStore: null,
  };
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
  dispose() {
    this._store.dispose();
  }
  _register(x) {
    this._store.add(x);
    return x;
  }
}
const toDisposable = (fn) => ({ dispose: fn });

// Minimal observable implementation: every derived value recomputes on read,
// mirroring the fake used by the earlier multiDiffEditorViewModel harness.
class Obs {
  constructor(initial) {
    this._v = initial;
  }
  get() {
    return this._v;
  }
  read() {
    return this._v;
  }
  set(v) {
    this._v = v;
  }
}
const reader = {
  read: (o) => o.get(),
  get store() {
    return env.currentStore;
  },
};
function observableValue(owner, initial) {
  return new Obs(initial);
}
function constObservable(v) {
  return new Obs(v);
}
function derived(owner, fn) {
  return {
    get: () => fn(reader),
    read: (r) => fn(r || reader),
  };
}
function derivedObservableWithWritableCache(owner, fn) {
  let last;
  const compute = (r) => {
    last = fn(r || reader, last);
    return last;
  };
  return {
    get: () => compute(reader),
    read: (r) => compute(r || reader),
    setCache: (v) => {
      last = v;
    },
  };
}
function observableFromValueWithChangeEvent(owner, obs) {
  return obs;
}
function mapObservableArrayCached(owner, arr, fn) {
  let key;
  let cache;
  const o = {
    get() {
      const k = arr.get();
      if (!cache || k !== key) {
        key = k;
        cache = k.map((d) => fn(d, { add: (x) => x, isDisposed: false }));
      }
      return cache;
    },
    read() {
      return this.get();
    },
    recomputeInitiallyAndOnChange() {
      return o;
    },
  };
  return o;
}
function transaction(fn) {
  fn({});
}
class ObservablePromise {
  static fromFn(fn) {
    const promise = Promise.resolve().then(fn);
    // The source reads both `observable.get().promise` and (inside the
    // resolved-promise helper) `.promise` on the value returned by get().
    return {
      promise,
      get: () => ({ promise }),
    };
  }
}
class ObservableResolvedPromise {
  constructor(p, initial, store) {
    this.lastResolved = new Obs(initial);
    this.isResolving = new Obs(true);
    Promise.resolve(p.get().promise)
      .then((resolved) => {
        this.lastResolved.set(resolved);
        this.isResolving.set(false);
      })
      .catch(() => this.isResolving.set(false));
  }
}
async function waitForState(obs, fn) {
  env.waitsForState++;
  await Promise.resolve();
}
function timeout(ms) {
  env.timeouts++;
  return Promise.resolve();
}
function rejectIfNotCanceled(e) {
  throw e;
}
function cancelOnDispose(store) {
  return undefined;
}

class RefCountedFake {
  constructor(object, owner) {
    this.object = object;
    this.owner = owner;
  }
  createNewRef(owner) {
    env.refNewCalls++;
    return new RefCountedFake(this.object, owner);
  }
  dispose() {
    if (this.object && typeof this.object.dispose === 'function') {
      this.object.dispose();
    }
  }
}
const RefCounted = {
  create: (item, owner) => new RefCountedFake(item, owner),
  createWithDisposable: (item, store, owner) => new RefCountedFake(item, owner),
};

class DiffEditorOptionsFake {
  constructor(options) {
    this.options = options;
    env.optionCreates.push(options);
  }
  updateOptions(options) {
    env.optionUpdates.push(options);
  }
}
class DiffEditorViewModelFake {
  constructor(args, options) {
    this.args = args;
    this.options = options;
    env.diffVMCreates.push([
      { original: args.original && args.original.id, modified: args.modified && args.modified.id },
      options.options,
    ]);
  }
  waitForDiff() {
    return Promise.resolve();
  }
}

// ---------------------------------------------------------------------------
// Load the real TS module with fake dependencies
// ---------------------------------------------------------------------------
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: {
    module: ts.ModuleKind.CommonJS,
    target: ts.ScriptTarget.ES2020,
  },
}).outputText;
const mod = { exports: {} };
new Function('require', 'module', 'exports', code)((id) => {
  const deps = {
    'lifecycle.js': { Disposable, DisposableStore, toDisposable },
    'observable.js': {
      derived,
      derivedObservableWithWritableCache,
      observableFromValueWithChangeEvent,
      observableValue,
      transaction,
      constObservable,
      mapObservableArrayCached,
      ObservablePromise,
      ObservableResolvedPromise,
      waitForState,
    },
    'async.js': { rejectIfNotCanceled, timeout },
    'instantiation.js': {},
    'resolverService.js': {},
    'types.js': { isDefined: (x) => x !== undefined && x !== null },
    'diffEditorOptions.js': { DiffEditorOptions: DiffEditorOptionsFake },
    'diffEditorViewModel.js': { DiffEditorViewModel: DiffEditorViewModelFake },
    'utils.js': { RefCounted },
    'cancellation.js': { cancelOnDispose },
  };
  for (const [k, v] of Object.entries(deps)) {
    if (id.includes(k)) return v;
  }
  return {};
}, mod, mod.exports);
const { MultiDiffEditorViewModel, DocumentDiffItemViewModel } = mod.exports;

// ---------------------------------------------------------------------------
// Per-case fixtures (all close over the freshly reset `env`)
// ---------------------------------------------------------------------------
function createEnv() {
  const insta = {
    createInstance: (ctor, ...args) => {
      if (ctor === DocumentDiffItemViewModel) {
        env.itemCreates.push([
          args[0] && args[0].object && args[0].object.id,
          args[2] && args[2].id,
          args[3] && args[3].id,
        ]);
        // TS: the 6th constructor parameter is DI-injected by createInstance.
        return new ctor(...args, insta);
      }
      if (ctor === DiffEditorOptionsFake || ctor === DiffEditorViewModelFake) {
        return new ctor(...args);
      }
      throw new Error('unknown ctor: ' + (ctor && ctor.name));
    },
  };
  const textService = {
    createSyntheticDocument: async (content, language) => {
      const id = 'synthetic:' + env.nextId++;
      env.synthetic.push([content, language, id]);
      return { object: { textEditorModel: { id } } };
    },
  };
  function makeDoc(id, opts = {}) {
    const mkUri = (s) => ({ toString: () => s });
    const original = opts.original === false
      ? undefined
      : {
          uri: mkUri('original:/' + id),
          textModel: opts.noOriginalTextModel ? undefined : { id: 'orig:' + id },
        };
    const modified = opts.modified === false
      ? undefined
      : {
          uri: mkUri('modified:/' + id),
          textModel: opts.noModifiedTextModel ? undefined : { id: 'mod:' + id },
        };
    const handlers = [];
    const doc = {
      id,
      original,
      modified,
      options: opts.options === undefined ? null : opts.options,
      contextKeys: opts.contextKeys,
      onOptionsDidChange: opts.optionsDidChange
        ? (h) => {
            handlers.push(h);
            return { dispose() {} };
          }
        : null,
      fireOptions: () => handlers.forEach((h) => h()),
    };
    const ref = new RefCountedFake(doc, null);
    return ref;
  }
  async function makeVM(documents, contextKeys = { k: 1 }) {
    const model = {
      documents: new Obs(documents),
      contextKeys,
      onDidChange: () => ({ dispose() {} }),
    };
    const vm = new MultiDiffEditorViewModel(model, insta, textService);
    env.currentStore = vm._store;
    // Let the fake ObservableResolvedPromise settle before actions/snapshots.
    await settle();
    return { vm, model };
  }
  return { insta, textService, makeDoc, makeVM };
}

async function settle() {
  for (let i = 0; i < 6; i++) await Promise.resolve();
  await new Promise((r) => setTimeout(r, 0));
  for (let i = 0; i < 3; i++) await Promise.resolve();
}

function envSnap() {
  return {
    synthetic: env.synthetic,
    optionCreates: env.optionCreates,
    optionUpdates: env.optionUpdates,
    diffVMCreates: env.diffVMCreates,
    itemCreates: env.itemCreates,
    waitsForState: env.waitsForState,
    timeouts: env.timeouts,
  };
}

async function snap(vm, includeDetails = false, extra = {}) {
  await settle();
  const items = vm.items.get();
  const out = {
    isLoading: vm.isLoading.get(),
    items: items.map((i) => i.documentDiffItem.id),
    collapsed: items.map((i) => i.collapsed.get()),
    focused: vm.focusedDiffItem.get() ? vm.focusedDiffItem.get().documentDiffItem.id : null,
    active: vm.activeDiffItem.get() ? vm.activeDiffItem.get().documentDiffItem.id : null,
    contextKeys: vm.contextKeys === undefined ? null : vm.contextKeys,
    ...extra,
  };
  if (includeDetails) {
    out.details = items.map((i) => {
      const t = i.lastTemplateData.get();
      return {
        id: i.documentDiffItem.id,
        key: i.getKey(),
        originalUri: i.originalUri ? i.originalUri.toString() : null,
        modifiedUri: i.modifiedUri ? i.modifiedUri.toString() : null,
        isBinary: i.isBinary,
        isActive: i.isActive.get(),
        isFirst: i.isFirst.get(),
        isAlive: i.isAlive.get(),
        isFocused: i.isFocused.get(),
        expandedHeight: t.expandedContentHeight,
        selections: t.selections ? t.selections : null,
        documentOptions: i.documentDiffItem.options === undefined ? null : i.documentDiffItem.options,
        diffOptions: i.diffEditorViewModelRef.object.options.options,
      };
    });
  }
  out.env = envSnap();
  return out;
}

const truth = { cases: [] };
function add(name, value) {
  truth.cases.push([name, { asserts: [['json', JSON.stringify(value)]] }]);
}
async function run(name, fn) {
  reset();
  const f = createEnv();
  add(name, await fn(f));
}

(async () => {
  await run('initial', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b')]);
    return snap(vm, true);
  });

  await run('collapseAll', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b'), makeDoc('c')]);
    vm.collapseAll();
    return snap(vm);
  });

  await run('expandAll', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b')]);
    vm.collapseAll();
    vm.expandAll();
    return snap(vm);
  });

  await run('collapseOneExpandOther', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b'), makeDoc('c')]);
    vm.collapseAll();
    const items = vm.items.get();
    vm.expand(items[0]);
    vm.collapse(items[2]);
    return snap(vm);
  });

  await run('focusFirst', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b')]);
    vm.items.get()[0].setIsFocused(constObservable(true), undefined);
    return snap(vm, true);
  });

  await run('focusSecond', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b')]);
    vm.items.get()[1].setIsFocused(constObservable(true), undefined);
    return snap(vm, true);
  });

  await run('activeCacheFallback', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b')]);
    const items = vm.items.get();
    items[0].setIsFocused(constObservable(true), undefined);
    await settle();
    items[1].setActive(undefined);
    items[0].setIsFocused(constObservable(false), undefined);
    return snap(vm, true);
  });

  await run('binaryAndSynthetic', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([
      makeDoc('binary', { noOriginalTextModel: true }),
      makeDoc('noOriginal', { original: false }),
      makeDoc('plain'),
    ]);
    return snap(vm, true);
  });

  await run('loading', async ({ makeVM }) => {
    const { vm } = await makeVM('loading');
    return snap(vm, true);
  });

  await run('waitForDiffOr1s', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b')]);
    let awaited = false;
    await vm.waitForDiffOr1s();
    awaited = true;
    return snap(vm, false, { awaited });
  });

  await run('waitForDiffOr1sLoading', async ({ makeVM }) => {
    const { vm } = await makeVM('loading');
    let awaited = false;
    await vm.waitForDiffOr1s();
    awaited = true;
    return snap(vm, false, { awaited });
  });

  await run('dispose', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a'), makeDoc('b')]);
    const items = vm.items.get();
    vm.dispose();
    return snap(vm, true, { aliveAfterDispose: items.map((i) => i.isAlive.get()) });
  });

  await run('optionsDidChange', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([
      makeDoc('a', { options: { lineDecorationsWidth: 7 }, optionsDidChange: true }),
      makeDoc('b'),
    ]);
    const items = vm.items.get();
    items[0].documentDiffItem.fireOptions();
    return snap(vm, false, { fired: true });
  });

  await run('lastTemplateDataAndContextKeys', async ({ makeDoc, makeVM }) => {
    const { vm } = await makeVM([makeDoc('a')], { k1: 'v1', k2: 2 });
    const item = vm.items.get()[0];
    item.lastTemplateData.set(
      { expandedContentHeight: 720, selections: [{ startLine: 1, startColumn: 2 }] },
      undefined,
    );
    return snap(vm, true);
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
