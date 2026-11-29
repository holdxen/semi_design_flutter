// Truth harness for batch763:
// editor/common/model/tokens/treeSitter/treeSitterSyntaxTokenBackend.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake model / tokens / treeSitter / service / observable modules. Every case
// starts from a fresh `env`, so no fake state leaks between cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/common/model/tokens/treeSitter/treeSitterSyntaxTokenBackend.ts');
const OUT = path.join(__dirname, 'batch763_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
    },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

// ---------------------------------------------------------------------------
// Resettable fake environment.
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = {
    emitterCounter: 0,
    disposableCounter: 0,
    derivedCounter: 0,
    deriveds: [],
    observablePromises: [],
    autoruns: [],
    autorunRuns: [],
    reads: [],
    storeAdds: [],
    disposals: [],
    registers: [],
    emitterFires: [],
    emitterDisposals: [],
    eventRegistrations: [],
    serviceCalls: [],
    creates: [],
    obsSets: [],
    parserCreates: 0,
    parserDeletes: 0,
    parserSetLanguages: [],
    treeCounter: 0,
    tokCounter: 0,
    treeCalls: [],
    tokCalls: [],
    tokenEventListeners: {},
    backendTokenEvents: [],
    backendBgEvents: [],
    languages: Object.create(null),
    injectionQueries: Object.create(null),
    highlightingQueries: Object.create(null),
    lineContents: Object.create(null),
    lineCount: 42,
    hasTokens: true,
    accurateLines: Object.create(null),
    tokenizeLinesAtResult: null,
    ParserClass: null,
  };
}

// Recursive normalizer used for every recorded value.
function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.__tokenName || v.name || 'fn';
  if (typeof v === 'object') {
    if (typeof v.name === 'string') return v.name;
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (k === 'getDataOrThrow' || k === 'dispose' || k === 'setLanguage'
          || k === 'delete' || k === 'read' || k === 'get' || k === 'set'
          || k === 'add' || k === 'store' || k === 'promiseResult'
          || k === 'onDidChangeTokens' || k === 'onDidChangeBackgroundTokenization'
          || k === 'getLineTokens' || k === 'handleContentChanged'
          || k === 'hasAccurateTokensForLine' || k === 'tokenizeEncoded'
          || k === 'tokenizeLinesAt' || k === 'hasTokens'
          || k === 'getLineContent' || k === 'getLineCount'
          || k === 'createInstance' || k === 'getParserClass'
          || k === 'getLanguage' || k === 'getInjectionQueries'
          || k === 'getHighlightingQueries' || k === 'handleContentChange') {
        continue;
      }
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

// ---------------------------------------------------------------------------
// Minimal observable carriers (cached derived values, eager autoruns).
// ---------------------------------------------------------------------------
function invalidateDeriveds() {
  for (const d of env.deriveds) d._valid = false;
}
function runAutoruns() {
  for (const run of env.autoruns) _runAutorun(run);
}
class Obs {
  constructor(name, initial) {
    this.name = name;
    this._v = initial;
  }
  get() { return this._v; }
  read(reader) {
    const storeId = reader && reader.store ? reader.store.id : 'none';
    env.reads.push([storeId, this.name]);
    return this._v;
  }
  set(v, tx) {
    env.obsSets.push([this.name, norm(v), tx === undefined ? null : norm(tx)]);
    this._v = v;
    invalidateDeriveds();
    runAutoruns();
  }
}
function makeReader(storeId) {
  const items = [];
  const store = {
    id: storeId,
    items,
    add(x) {
      env.storeAdds.push([storeId, norm(x)]);
      items.push(x);
      return x;
    },
    dispose() {
      for (const x of items.slice().reverse()) {
        if (x && typeof x.dispose === 'function') x.dispose();
      }
      items.length = 0;
    },
  };
  return { store, read: (o) => o.get() };
}
const _getReader = makeReader('getStore');

class Derived {
  constructor(name, fn) {
    this.name = name;
    this._fn = fn;
    this._value = undefined;
    this._valid = false;
  }
  _compute(reader) {
    if (!this._valid) {
      this._value = this._fn(reader);
      this._valid = true;
    }
    return this._value;
  }
  get() { return this._compute(_getReader); }
  read(r) { return this._compute(r || _getReader); }
}
function derived(owner, fn) {
  const d = new Derived('derived' + (++env.derivedCounter), fn);
  env.deriveds.push(d);
  return d;
}

class PromiseResult {
  constructor(data) { this.data = data; this.name = 'promiseResult:resolved'; }
  getDataOrThrow() { return this.data; }
}
class ObservablePromise {
  constructor(promise) {
    this.promiseResult = new Obs('promiseResult', undefined);
    this.promise = promise;
    env.observablePromises.push(this);
  }
}
function resolveParserClass() {
  const op = env.observablePromises[0];
  if (!op) throw new Error('no ObservablePromise created');
  op.promiseResult.set(new PromiseResult(env.ParserClass), null);
}

function autorun(fn) {
  const run = { fn, store: null };
  env.autoruns.push(run);
  _runAutorun(run);
  return { dispose() {}, name: 'autorunDisposable' };
}
function _runAutorun(run) {
  if (run.store) run.store.dispose();
  const storeId = 'autorun' + (env.autorunRuns.length + 1);
  const reader = makeReader(storeId);
  run.store = reader.store;
  env.autorunRuns.push(storeId);
  run.fn(reader);
}

// ---------------------------------------------------------------------------
// Emitter / lifecycle fakes.
// ---------------------------------------------------------------------------
class Emitter {
  constructor(name) {
    this.name = name || ('emitter' + (++env.emitterCounter));
    this.listeners = [];
    const self = this;
    this.event = (listener) => {
      env.eventRegistrations.push([self.name, self.listeners.length]);
      self.listeners.push(listener);
      return { dispose() {}, name: 'listener:' + self.name };
    };
  }
  fire(value) {
    env.emitterFires.push([this.name, norm(value)]);
    if (this.name === 'onDidChangeTokens') {
      env.backendTokenEvents.push(norm(value));
    } else if (this.name === 'onDidChangeBackgroundTokenizationState') {
      env.backendBgEvents.push(norm(value));
    }
    for (const l of this.listeners.slice()) l(value);
  }
  dispose() { env.emitterDisposals.push(this.name); }
}
function toDisposable(fn) {
  const name = 'toDisposable' + (++env.disposableCounter);
  return { name, dispose() { fn(); } };
}

// ---------------------------------------------------------------------------
// Fake base class: AbstractSyntaxTokenBackend.
// ---------------------------------------------------------------------------
class AbstractSyntaxTokenBackend {
  constructor(languageIdCodec, textModel) {
    this._languageIdCodec = languageIdCodec;
    this._textModel = textModel;
    this._onDidChangeTokens = new Emitter('onDidChangeTokens');
    this.onDidChangeTokens = this._onDidChangeTokens.event;
    this._onDidChangeFontTokens = new Emitter('onDidChangeFontTokens');
    this.onDidChangeFontTokens = this._onDidChangeFontTokens.event;
    this._onDidChangeBackgroundTokenizationState =
        new Emitter('onDidChangeBackgroundTokenizationState');
  }
  get backgroundTokenizationState() { return this._backgroundTokenizationState; }
  _register(x) {
    env.registers.push(norm(x));
    return x;
  }
}

// ---------------------------------------------------------------------------
// Created carriers: parser / tree / tokenization impl.
// ---------------------------------------------------------------------------
class ParserClassToken {
  constructor() {
    env.parserCreates++;
    this.name = 'parser' + env.parserCreates;
  }
  setLanguage(lang) { env.parserSetLanguages.push(norm(lang)); }
  delete() { env.parserDeletes++; }
}
ParserClassToken.__tokenName = 'ParserClass';

function makeTree(args) {
  const id = 'tree' + (++env.treeCounter);
  return {
    name: id,
    languageId: args[0],
    dispose() { env.disposals.push(id); },
    handleContentChange(e) { env.treeCalls.push([id, 'handleContentChange', norm(e)]); },
  };
}
function makeTok(args) {
  const id = 'tok' + (++env.tokCounter);
  return {
    name: id,
    onDidChangeTokens(listener) {
      env.tokenEventListeners[id + ':tokens'] = listener;
      return { dispose() {}, name: 'listener:' + id + ':tokens' };
    },
    onDidChangeBackgroundTokenization(listener) {
      env.tokenEventListeners[id + ':bg'] = listener;
      return { dispose() {}, name: 'listener:' + id + ':bg' };
    },
    getLineTokens(line) {
      env.tokCalls.push([id, 'getLineTokens', line]);
      return ['empty', 'lineTokens:' + id + ':' + line];
    },
    handleContentChanged(e) { env.tokCalls.push([id, 'handleContentChanged', norm(e)]); },
    hasAccurateTokensForLine(line) {
      env.tokCalls.push([id, 'hasAccurateTokensForLine', line]);
      return env.accurateLines[line] === true;
    },
    tokenizeEncoded(line) { env.tokCalls.push([id, 'tokenizeEncoded', line]); },
    tokenizeLinesAt(line, lines) {
      env.tokCalls.push([id, 'tokenizeLinesAt', line, norm(lines)]);
      return env.tokenizeLinesAtResult;
    },
    hasTokens() {
      env.tokCalls.push([id, 'hasTokens']);
      return env.hasTokens;
    },
    dispose() { env.disposals.push(id); },
  };
}
const TreeSitterTreeToken = class TreeSitterTree {};
const TreeSitterTokenizationImplToken = class TreeSitterTokenizationImpl {};

function createInstance(ctor, ...args) {
  const ctorName = ctor && (ctor.__tokenName || ctor.name) || 'unknownCtor';
  env.creates.push([ctorName, ...args.map(norm)]);
  if (ctor === TreeSitterTreeToken) return makeTree(args);
  if (ctor === TreeSitterTokenizationImplToken) return makeTok(args);
  return { name: ctorName + ':instance', dispose() {} };
}

// ---------------------------------------------------------------------------
// Service / model fakes.
// ---------------------------------------------------------------------------
function makeLibraryService() {
  return {
    getParserClass() {
      env.serviceCalls.push(['getParserClass']);
      return Promise.resolve(env.ParserClass);
    },
    getLanguage(language, failOnError, reader) {
      env.serviceCalls.push(['getLanguage', norm(language), norm(failOnError),
        reader && reader.store ? reader.store.id : 'none']);
      return env.languages[language];
    },
    getInjectionQueries(language, reader) {
      env.serviceCalls.push(['getInjectionQueries', norm(language),
        reader && reader.store ? reader.store.id : 'none']);
      return env.injectionQueries[language];
    },
    getHighlightingQueries(language, reader) {
      env.serviceCalls.push(['getHighlightingQueries', norm(language),
        reader && reader.store ? reader.store.id : 'none']);
      return env.highlightingQueries[language];
    },
  };
}
function makeInstantiationService() {
  return { name: 'instantiationService', createInstance };
}
function makeTextModel() {
  return {
    name: 'textModel',
    getLineContent(line) {
      const c = env.lineContents[line];
      return c === undefined ? 'line' + line : c;
    },
    getLineCount() { return env.lineCount; },
  };
}
function makeLanguageIdCodec() { return { name: 'codec' }; }

// ---------------------------------------------------------------------------
// Load the real module with fake dependencies.
// ---------------------------------------------------------------------------
function loadBackend() {
  const deps = [
    ['base/common/event.js', { Emitter, Event: {} }],
    ['base/common/lifecycle.js', { toDisposable }],
    ['encodedTokenAttributes.js', {
      StandardTokenType: { Other: 0, Comment: 1, String: 2, RegEx: 3 },
    }],
    ['tokenizationTextModelPart.js', {
      BackgroundTokenizationState: { InProgress: 1, Completed: 2 },
    }],
    ['tokens/lineTokens.js', {
      LineTokens: {
        createEmpty(content) { return ['empty', content]; },
      },
    }],
    ['abstractSyntaxTokenBackend.js', { AbstractSyntaxTokenBackend }],
    ['base/common/observable.js', { autorun, derived, ObservablePromise }],
    ['treeSitterTree.js', { TreeSitterTree: TreeSitterTreeToken }],
    ['platform/instantiation/common/instantiation.js', {}],
    ['treeSitterTokenizationImpl.js', {
      TreeSitterTokenizationImpl: TreeSitterTokenizationImplToken,
    }],
    ['services/treeSitter/treeSitterLibraryService.js', {}],
  ];
  return transpile(SRC, (id) => {
    for (const [k, v] of deps) {
      if (id.endsWith(k)) return v;
    }
    return {};
  }).TreeSitterSyntaxTokenBackend;
}

// ---------------------------------------------------------------------------
// Snapshot helpers.
// ---------------------------------------------------------------------------
function snapshot(backend, extra = {}) {
  const state = {
    tree: norm(backend.tree.get()),
    tokenizationImpl: norm(backend.tokenizationImpl.get()),
    backgroundTokenizationState: backend._backgroundTokenizationState,
    lineTokens4: norm(backend.getLineTokens(4)),
    hasTokens: backend.hasTokens,
    ...extra,
  };
  return {
    env: {
      registers: env.registers,
      serviceCalls: env.serviceCalls,
      creates: env.creates,
      storeAdds: env.storeAdds,
      disposals: env.disposals,
      autoruns: env.autorunRuns,
      reads: env.reads,
      emitterFires: env.emitterFires,
      emitterDisposals: env.emitterDisposals,
      eventRegistrations: env.eventRegistrations,
      obsSets: env.obsSets,
      parserCreates: env.parserCreates,
      parserDeletes: env.parserDeletes,
      parserSetLanguages: env.parserSetLanguages,
      treeCalls: env.treeCalls,
      tokCalls: env.tokCalls,
      backendTokenEvents: env.backendTokenEvents,
      backendBgEvents: env.backendBgEvents,
    },
    state,
  };
}

function fullSetup(language = 'ts', langId = 'lang:ts') {
  env.languages[language] = langId;
  env.injectionQueries[language] = 'inj:' + language;
  env.highlightingQueries[language] = 'hi:' + langId;
}
function makeBackend(language) {
  const languageIdObs = new Obs('languageIdObs', language);
  const visibleLineRanges = new Obs('visibleLineRanges', []);
  const backend = new Backend(
    languageIdObs,
    makeLanguageIdCodec(),
    makeTextModel(),
    visibleLineRanges,
    makeLibraryService(),
    makeInstantiationService(),
  );
  return { backend, languageIdObs, visibleLineRanges };
}

const truth = { cases: [] };
function add(name, value) {
  truth.cases.push([name, { asserts: [['json', JSON.stringify(value)]] }]);
}
async function run(name, fn) {
  reset();
  env.ParserClass = ParserClassToken;
  add(name, await fn());
}

let Backend;

(async () => {
  Backend = loadBackend();

  await run('constructBeforeResolve', () => {
    const { backend } = makeBackend('ts');
    return snapshot(backend, {
      getLineTokens3: norm(backend.getLineTokens(3)),
      accurate5: backend.hasAccurateTokensForLine(5),
      cheap: backend.isCheapToTokenize(7),
      insertType: backend.getTokenTypeIfInsertingCharacter(1, 1, 'x'),
      linesAt: norm(backend.tokenizeLinesAt(2, ['a', 'b'])),
    });
  });

  await run('resolveCreatesTreeAndTokenizer', () => {
    fullSetup('ts');
    env.hasTokens = true;
    env.accurateLines[4] = true;
    const { backend } = makeBackend('ts');
    resolveParserClass();
    return snapshot(backend, {
      getLineTokens9: norm(backend.getLineTokens(9)),
      accurate4: backend.hasAccurateTokensForLine(4),
      accurate5: backend.hasAccurateTokensForLine(5),
      cheap: backend.isCheapToTokenize(10),
      insertType: backend.getTokenTypeIfInsertingCharacter(2, 3, 'y'),
    });
  });

  await run('missingLanguage', () => {
    const { backend } = makeBackend('zz');
    resolveParserClass();
    return snapshot(backend, {
      linesAt: norm(backend.tokenizeLinesAt(1, ['a'])),
    });
  });

  await run('missingInjectionQueries', () => {
    env.languages['ts'] = 'lang:ts';
    const { backend } = makeBackend('ts');
    resolveParserClass();
    return snapshot(backend);
  });

  await run('missingHighlightingQueries', () => {
    env.languages['ts'] = 'lang:ts';
    env.injectionQueries['ts'] = 'inj:ts';
    const { backend } = makeBackend('ts');
    resolveParserClass();
    return snapshot(backend, {
      linesAt: norm(backend.tokenizeLinesAt(1, ['a'])),
    });
  });

  await run('languageSwitch', () => {
    fullSetup('ts');
    const { backend, languageIdObs } = makeBackend('ts');
    resolveParserClass();
    const before = snapshot(backend);
    fullSetup('py', 'lang:py');
    languageIdObs.set('py', null);
    return { before, after: snapshot(backend) };
  });

  await run('resetTokenizationFires', () => {
    fullSetup('ts');
    const { backend } = makeBackend('ts');
    resolveParserClass();
    backend.todo_resetTokenization();
    return snapshot(backend);
  });

  await run('resetTokenizationNoFire', () => {
    fullSetup('ts');
    const { backend } = makeBackend('ts');
    resolveParserClass();
    backend.todo_resetTokenization(false);
    return snapshot(backend);
  });

  await run('contentChangedFlush', () => {
    fullSetup('ts');
    const { backend } = makeBackend('ts');
    resolveParserClass();
    backend.handleDidChangeContent({ isFlush: true, changes: [] });
    return snapshot(backend);
  });

  await run('contentChangedNonFlush', () => {
    fullSetup('ts');
    const { backend } = makeBackend('ts');
    resolveParserClass();
    backend.handleDidChangeContent({ isFlush: false, changes: ['e1'] });
    backend.forceTokenization(8);
    return snapshot(backend);
  });

  await run('forceTokenizationAccurate', () => {
    fullSetup('ts');
    env.accurateLines[9] = true;
    const { backend } = makeBackend('ts');
    resolveParserClass();
    backend.forceTokenization(9);
    return snapshot(backend);
  });

  await run('forceTokenizationInaccurate', () => {
    fullSetup('ts');
    const { backend } = makeBackend('ts');
    resolveParserClass();
    backend.forceTokenization(9);
    return snapshot(backend);
  });

  await run('tokenizeLinesAtWithoutModel', () => {
    const { backend } = makeBackend('ts');
    return snapshot(backend, {
      linesAt: norm(backend.tokenizeLinesAt(3, ['x', 'y'])),
    });
  });

  await run('tokenizeLinesAtWithModel', () => {
    fullSetup('ts');
    env.tokenizeLinesAtResult = [['empty', 'tl1'], ['empty', 'tl2']];
    const { backend } = makeBackend('ts');
    resolveParserClass();
    return snapshot(backend, {
      linesAt: norm(backend.tokenizeLinesAt(3, ['x', 'y'])),
    });
  });

  await run('backgroundTokenizationEvent', () => {
    fullSetup('ts');
    const { backend } = makeBackend('ts');
    resolveParserClass();
    const key = Object.keys(env.tokenEventListeners).find((k) => k.endsWith(':tokens'));
    const bgKey = Object.keys(env.tokenEventListeners).find((k) => k.endsWith(':bg'));
    env.tokenEventListeners[key]({ changes: ['c1', 'c2'] });
    env.tokenEventListeners[bgKey]();
    return snapshot(backend);
  });

  await run('gettersIdentity', () => {
    fullSetup('ts');
    const { backend } = makeBackend('ts');
    resolveParserClass();
    return snapshot(backend, {
      treeGetter: norm(backend.tree.get()),
      implGetter: norm(backend.tokenizationImpl.get()),
    });
  });

  await run('languageObsSetWithoutParser', () => {
    const { backend, languageIdObs } = makeBackend('ts');
    languageIdObs.set('py', null);
    return snapshot(backend);
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
