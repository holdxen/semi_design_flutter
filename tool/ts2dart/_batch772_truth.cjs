// Truth harness for batch772:
// editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsNewUsers.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake storage / configuration / observable / lifecycle / gutter-indicator /
// collapsed-view modules. Every case starts from a fresh `env`, so no fake
// state leaks between cases. The recorded JSON is replayed verbatim by
// test/monaco_batch772_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(
  VSCODE,
  'editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsNewUsers.ts',
);
const OUT = path.join(__dirname, 'batch772_truth.json');
const KEY = 'inlineEditsGutterIndicatorUserKind';
const DEBUG_SETTING = 'editor.inlineSuggest.edits.resetNewUserExperience';

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
      experimentalDecorators: true,
    },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

/** Recursive JSON normalizer (undefined -> null, stable key order). */
function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k]);
    return out;
  }
  return String(v);
}

// ---------------------------------------------------------------------------
// Resettable fake environment and reactive core.
// ---------------------------------------------------------------------------
let env;

function reset(setup) {
  env = {
    journal: [],
    storage: Object.create(null),
    config: Object.create(null),
    configListeners: [],
    currentStore: null,
    modelObs: null,
    indicatorObs: null,
    collapsedObs: null,
    modelListeners: [],
  };
  env.config[DEBUG_SETTING] = setup.configValue === true;
  if (setup.initialUserKind != null) {
    env.storage[KEY] = setup.initialUserKind;
  }
}

function toDisposable(fn) {
  let disposed = false;
  return {
    dispose() {
      if (!disposed) {
        disposed = true;
        fn();
      }
    },
  };
}

class DisposableStoreFake {
  constructor() {
    this.items = [];
    this._disposed = false;
  }
  add(x) {
    if (this._disposed) {
      if (x && typeof x.dispose === 'function') x.dispose();
      return x;
    }
    this.items.push(x);
    return x;
  }
  get isDisposed() {
    return this._disposed;
  }
  clear() {
    const items = this.items.slice();
    this.items.length = 0;
    for (const item of items) {
      if (item && typeof item.dispose === 'function') item.dispose();
    }
  }
  dispose() {
    if (this._disposed) return;
    this._disposed = true;
    this.clear();
  }
}

class DisposableFake {
  constructor() {
    this._store = new DisposableStoreFake();
  }
  _register(x) {
    return this._store.add(x);
  }
  register(x) {
    return this._store.add(x);
  }
  dispose() {
    this._store.dispose();
  }
}

class MutableDisposableFake {
  constructor() {
    this._value = undefined;
    this._disposed = false;
  }
  get value() {
    return this._value;
  }
  set value(v) {
    if (this._disposed || v === this._value) return;
    if (this._value && typeof this._value.dispose === 'function') this._value.dispose();
    this._value = v;
  }
  clear() {
    this.value = undefined;
  }
  dispose() {
    this._disposed = true;
    this.clear();
  }
}

class BugIndicatingErrorFake extends Error {
  constructor(message) {
    super(message);
    this.name = 'BugIndicatingError';
  }
}

/** 1:1 seam for `observableValue`: cached value plus change notifications. */
class Obs {
  constructor(name, initial) {
    this.name = name;
    this._v = initial;
    this._observers = new Set();
  }
  get() {
    return this._v;
  }
  read(reader) {
    if (reader && reader.track) reader.track(this);
    return this._v;
  }
  set(v) {
    if (Object.is(this._v, v)) return;
    const old = this._v;
    this._v = v;
    for (const o of Array.from(this._observers)) o(old, v);
  }
  addObserver(o) {
    this._observers.add(o);
    return toDisposable(() => this._observers.delete(o));
  }
  removeObserver(o) {
    this._observers.delete(o);
  }
}

function obsName(owner) {
  if (typeof owner === 'string') return owner;
  if (owner && typeof owner.name === 'string') return owner.name;
  return 'obs';
}

function observableValue(owner, initial) {
  return new Obs(obsName(owner), initial);
}

/** 1:1 seam for `derived`: recompute on dependency change, cache the value. */
class Derived {
  constructor(name, fn) {
    this.name = name;
    this._fn = fn;
    this._deps = new Set();
    this._observers = new Set();
    this._v = undefined;
    this._onDep = () => this._recompute();
    this._recompute();
  }
  _recompute() {
    for (const d of this._deps) d.removeObserver(this._onDep);
    this._deps.clear();
    const reader = { track: (o) => this._deps.add(o), store: env.currentStore };
    const v = this._fn(reader);
    const old = this._v;
    this._v = v;
    for (const d of this._deps) d.addObserver(this._onDep);
    if (old !== v) {
      for (const o of Array.from(this._observers)) o(old, v);
    }
  }
  get() {
    return this._v;
  }
  read(reader) {
    if (reader && reader.track) reader.track(this);
    return this._v;
  }
  addObserver(o) {
    this._observers.add(o);
    return toDisposable(() => this._observers.delete(o));
  }
  removeObserver(o) {
    this._observers.delete(o);
  }
}

function derived(owner, fn) {
  if (typeof owner === 'function') return new Derived('derived', owner);
  return new Derived(obsName(owner), fn);
}

/** 1:1 seam for `autorun`: initial run plus re-run on dependency changes. */
function autorun(fn) {
  let deps = new Set();
  let store = new DisposableStoreFake();
  const onDep = () => {
    store.dispose();
    store = new DisposableStoreFake();
    run();
  };
  function run() {
    for (const d of deps) d.removeObserver(onDep);
    deps.clear();
    const reader = { track: (o) => deps.add(o), store };
    fn(reader);
    for (const d of deps) d.addObserver(onDep);
  }
  run();
  return toDisposable(() => {
    store.dispose();
    for (const d of deps) d.removeObserver(onDep);
  });
}

/** 1:1 seam for `runOnChange`: callback on change only (never on first run). */
function runOnChange(obs, cb) {
  const d = obs.addObserver((oldValue, value) => cb(value, oldValue, []));
  return toDisposable(() => d.dispose());
}

/** 1:1 seam for `runOnChangeWithCancellationToken` (+ cancelOnDispose). */
function runOnChangeWithCancellationToken(obs, cb) {
  let token = { isCancellationRequested: false };
  const d = obs.addObserver((oldValue, value) => {
    token = { isCancellationRequested: false };
    Promise.resolve()
      .then(() => cb(value, oldValue, [], token))
      .catch((e) => env.journal.push(['asyncError', String(e && e.message || e)]));
  });
  return toDisposable(() => {
    token.isCancellationRequested = true;
    d.dispose();
  });
}

function timeout(ms) {
  env.journal.push(['timeout', ms]);
  return Promise.resolve();
}

// ---------------------------------------------------------------------------
// Fake modules.
// ---------------------------------------------------------------------------
function makeModel(id) {
  return {
    id: 'model:' + id,
    inlineEdit: { inlineCompletion: { identity: { id } } },
    onDidAccept(cb) {
      env.modelListeners.push(cb);
      return toDisposable(() => {
        const i = env.modelListeners.indexOf(cb);
        if (i >= 0) env.modelListeners.splice(i, 1);
      });
    },
  };
}

function makeIndicator(id, visible, hovered) {
  return {
    id: 'indicator:' + id,
    isVisible: observableValue({ name: 'isVisible:' + id }, visible === true),
    isHoveredOverIcon: observableValue({ name: 'isHoveredOverIcon:' + id }, hovered === true),
    async triggerAnimation() {
      env.journal.push(['animation', id]);
      await Promise.resolve();
    },
  };
}

function makeStorageService() {
  return {
    get(key, scope, fallback) {
      const has = Object.prototype.hasOwnProperty.call(env.storage, key);
      const value = has ? env.storage[key] : fallback;
      env.journal.push(['storageGet', key, scope, fallback, value]);
      return value;
    },
    store(key, value, scope, target) {
      env.storage[key] = value;
      env.journal.push(['storageStore', key, value, scope, target]);
    },
    remove(key, scope) {
      delete env.storage[key];
      env.journal.push(['storageRemove', key, scope]);
    },
  };
}

function makeConfigService() {
  return {
    getValue(key) {
      const value = env.config[key] === true;
      env.journal.push(['configGetValue', key, value]);
      return value;
    },
    onDidChangeConfiguration(cb) {
      env.configListeners.push(cb);
      env.journal.push(['configOnDidChangeConfiguration']);
      return toDisposable(() => {
        const i = env.configListeners.indexOf(cb);
        if (i >= 0) env.configListeners.splice(i, 1);
      });
    },
  };
}

const deps = [
  ['base/common/async.js', { timeout }],
  ['base/common/errors.js', { BugIndicatingError: BugIndicatingErrorFake }],
  ['base/common/lifecycle.js', {
    Disposable: DisposableFake,
    DisposableStore: DisposableStoreFake,
    MutableDisposable: MutableDisposableFake,
  }],
  ['base/common/observable.js', {
    autorun,
    derived,
    observableValue,
    runOnChange,
    runOnChangeWithCancellationToken,
  }],
  ['platform/configuration/common/configuration.js', { IConfigurationService: () => {} }],
  ['platform/storage/common/storage.js', {
    IStorageService: () => {},
    StorageScope: { APPLICATION: -1, PROFILE: 0, WORKSPACE: 1 },
    StorageTarget: { USER: 0, MACHINE: 1 },
  }],
  ['components/gutterIndicatorView.js', { InlineEditsGutterIndicator: class {} }],
  ['inlineEditsModel.js', { ModelPerInlineEdit: class {} }],
  ['inlineEditsViews/inlineEditsCollapsedView.js', { InlineEditsCollapsedView: class {} }],
];

function loadModule() {
  return transpile(SRC, (id) => {
    if (id === 'typescript') return ts;
    for (const [k, v] of deps) {
      if (id.endsWith(k)) return v;
    }
    return {};
  });
}

async function flush() {
  for (let i = 0; i < 12; i++) await Promise.resolve();
}

async function applyStep(instance, step) {
  switch (step.op) {
    case 'setModel':
      env.modelObs.set(step.model == null ? null : makeModel(step.model));
      break;
    case 'setIndicator':
      env.indicatorObs.set(step.indicator == null ? null : makeIndicator(step.indicator, step.visible === true, false));
      break;
    case 'setIndicatorVisible': {
      const indicator = env.indicatorObs.get();
      if (indicator) indicator.isVisible.set(step.value === true);
      break;
    }
    case 'setHovered': {
      const indicator = env.indicatorObs.get();
      if (indicator) indicator.isHoveredOverIcon.set(step.value === true);
      break;
    }
    case 'accept':
      for (const cb of env.modelListeners.slice()) cb();
      break;
    case 'setCollapsedVisible':
      env.collapsedObs.set(step.value === true);
      break;
    case 'fireConfig':
      env.config[step.setting] = step.value === true;
      env.journal.push(['configFire', step.setting, step.value === true]);
      for (const cb of env.configListeners.slice()) {
        cb({ affectsConfiguration: (key) => key === step.setting });
      }
      break;
    case 'dispose':
      instance.dispose();
      env.journal.push(['dispose']);
      break;
    case 'setFirstTime':
      try {
        instance.setNewUserType('firstTime');
      } catch (e) {
        env.journal.push(['bugIndicatingError', e && e.message || String(e)]);
      }
      break;
    default:
      throw new Error('unknown step: ' + JSON.stringify(step));
  }
  await flush();
}

const truth = { batch: 772, source: SRC, cases: [] };

async function run(name, setup, steps = []) {
  reset(setup);
  const mod = loadModule();
  const model = setup.modelId == null ? null : makeModel(setup.modelId);
  env.modelObs = observableValue({ name: 'model' }, model);
  const indicator = setup.indicatorId == null
    ? null
    : makeIndicator(setup.indicatorId, setup.indicatorVisible === true, setup.hovered === true);
  env.indicatorObs = observableValue({ name: 'indicator' }, indicator);
  env.collapsedObs = observableValue({ name: 'collapsedVisible' }, setup.collapsedVisible === true);
  const collapsedView = {
    isVisible: env.collapsedObs,
    triggerAnimation() {
      env.journal.push(['collapsedAnimation']);
    },
  };
  const instance = new mod.InlineEditsOnboardingExperience(
    env.modelObs,
    env.indicatorObs,
    collapsedView,
    makeStorageService(),
    makeConfigService(),
  );
  await flush();
  for (const step of steps) await applyStep(instance, step);
  truth.cases.push({
    name,
    setup,
    steps,
    journal: env.journal,
    snapshot: {
      storage: env.storage[KEY] == null ? null : env.storage[KEY],
      setupDone: instance._setupDone.get() === true,
      activeId: norm(instance._activeCompletionId.get()),
    },
  });
}

(async () => {
  await run('activeUserSkipsSetup', {
    initialUserKind: 'active', configValue: false,
    modelId: 'a1', indicatorId: 'ind1', indicatorVisible: true,
  }, [{ op: 'setModel', model: 'a2' }]);

  await run('firstTimeNoModel', {
    initialUserKind: 'firstTime', configValue: false,
  }, [{ op: 'setCollapsedVisible', value: true }]);

  await run('firstTimeSixAnimationsPromoteToSecondTime', {
    initialUserKind: 'firstTime', configValue: false,
  }, [
    { op: 'setIndicator', indicator: 'ind1' },
    { op: 'setModel', model: 'c1' },
    { op: 'setIndicatorVisible', value: true },
    { op: 'setModel', model: 'c2' },
    { op: 'setModel', model: 'c3' },
    { op: 'setModel', model: 'c4' },
    { op: 'setModel', model: 'c5' },
    { op: 'setModel', model: 'c6' },
    { op: 'setModel', model: 'c7' },
  ]);

  await run('hoverPromotesImmediately', {
    initialUserKind: 'firstTime', configValue: false, indicatorId: 'ind1',
  }, [
    { op: 'setHovered', value: true },
    { op: 'setIndicatorVisible', value: true },
    { op: 'setModel', model: 'h1' },
    { op: 'setModel', model: 'h2' },
  ]);

  await run('secondTimeNeedsFourAnimationsAndAccept', {
    initialUserKind: 'secondTime', configValue: false, indicatorId: 'ind1',
    indicatorVisible: true, modelId: 's0',
  }, [
    { op: 'setModel', model: 's1' },
    { op: 'setModel', model: 's2' },
    { op: 'setModel', model: 's3' },
    { op: 'accept' },
    { op: 'setModel', model: 's4' },
    { op: 'setModel', model: 's5' },
  ]);

  await run('secondTimeWithoutAcceptStaysSecondTime', {
    initialUserKind: 'secondTime', configValue: false, indicatorId: 'ind1',
    indicatorVisible: true,
  }, [
    { op: 'setModel', model: 't1' },
    { op: 'setModel', model: 't2' },
    { op: 'setModel', model: 't3' },
    { op: 'setModel', model: 't4' },
  ]);

  await run('collapsedViewAnimatesForNonActive', {
    initialUserKind: 'firstTime', configValue: false, collapsedVisible: true,
  }, [{ op: 'setCollapsedVisible', value: false }]);

  await run('collapsedViewQuietForActive', {
    initialUserKind: 'active', configValue: false, collapsedVisible: true,
  }, [{ op: 'setCollapsedVisible', value: false }]);

  await run('debugResetOnStartup', {
    initialUserKind: 'secondTime', configValue: true, indicatorId: 'ind1',
    indicatorVisible: true,
  }, [{ op: 'setModel', model: 'd1' }]);

  await run('debugResetOnConfigChange', {
    initialUserKind: 'active', configValue: false, indicatorId: 'ind1',
    indicatorVisible: true, collapsedVisible: true,
  }, [
    { op: 'fireConfig', setting: DEBUG_SETTING, value: true },
    { op: 'setModel', model: 'r1' },
    { op: 'setModel', model: 'r2' },
  ]);

  await run('unrelatedConfigChangeIgnored', {
    initialUserKind: 'active', configValue: false, indicatorId: 'ind1',
    indicatorVisible: true,
  }, [
    { op: 'fireConfig', setting: 'editor.other', value: true },
    { op: 'setModel', model: 'x1' },
  ]);

  await run('indicatorHiddenProducesNoAnimation', {
    initialUserKind: 'firstTime', configValue: false, indicatorId: 'ind1',
    indicatorVisible: false,
  }, [{ op: 'setModel', model: 'v1' }]);

  await run('indicatorAbsentProducesNoAnimation', {
    initialUserKind: 'firstTime', configValue: false,
  }, [{ op: 'setModel', model: 'v2' }]);

  await run('disposeStopsReactions', {
    initialUserKind: 'firstTime', configValue: false, indicatorId: 'ind1',
    indicatorVisible: true,
  }, [
    { op: 'setModel', model: 'z1' },
    { op: 'dispose' },
    { op: 'setModel', model: 'z2' },
  ]);

  await run('setFirstTimeThrows', {
    initialUserKind: 'secondTime', configValue: false,
  }, [{ op: 'setFirstTime' }]);

  await run('unknownUserKindTreatedAsNew', {
    initialUserKind: 'unknown', configValue: false, indicatorId: 'ind1',
    indicatorVisible: true,
  }, [{ op: 'setModel', model: 'u1' }]);

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
