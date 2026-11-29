// Truth harness for batch776: editor/contrib/hover/browser/markerHoverParticipant.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake editor / hover context / DOM / marker / code-action / menu / nls modules.
// Every case starts from a fresh `env`, so no fake state leaks between cases.
// The recorded JSON is replayed verbatim by test/monaco_batch776_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/hover/browser/markerHoverParticipant.ts');
const OUT = path.join(__dirname, 'batch776_truth.json');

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
    journal: [],
    hasModel: true,
    isValidRange: true,
    lineMaxColumn: 100,
    markers: [],
    readOnly: true,
    menuActions: [],
    markerController: true,
    codeActionController: true,
    codeActions: [],
    modelKey: 0,
  };
}

function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    if (typeof v.id === 'string') return v.id;
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (k === 'dispose' || k === 'owner' || k === 'provider' || k === 'completion'
          || k === 'target' || k === 'resource' || k === 'run' || k === 'cb') {
        continue;
      }
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

// ---------------------------------------------------------------------------
// Fake DOM.
// ---------------------------------------------------------------------------
class FakeElement {
  constructor(selector) {
    this.selector = selector;
    this.classes = [];
    for (const part of String(selector).split('.')) {
      if (part && part !== selector.split('.')[0]) this.classes.push(part);
    }
    // selector 'div.marker.hover-contents' -> classes ['marker','hover-contents']
    this.attributes = {};
    this.props = {};
    this.children = [];
  }
  get className() { return this.classes.join(' '); }
  set className(v) { this.classes = String(v).split(/\s+/).filter(Boolean); }
  get classList() {
    const el = this;
    return { add(...cs) { el.classes.push(...cs); } };
  }
  get style() {
    const el = this;
    return new Proxy({}, {
      set(t, k, v) { el.props[k] = v; return true; },
      get(t, k) { return el.props[k]; },
    });
  }
  set innerText(v) { this.props.innerText = v; }
  get innerText() { return this.props.innerText; }
  set textContent(v) { this.props.textContent = v; }
  get textContent() { return this.props.textContent; }
  set innerHTML(v) { this.props.innerHTML = v; }
  get innerHTML() { return this.props.innerHTML; }
  set href(v) { this.props.href = v; }
  setAttribute(n, v) { this.attributes[n] = v; }
  getAttribute(n) { return this.attributes[n] ?? null; }
  appendChild(child) { this.children.push(child); return child; }
  get firstElementChild() { return this.children[0] || null; }
  get lastElementChild() { return this.children[this.children.length - 1] || null; }
  _walk(out) {
    for (const c of this.children) { out.push(c); c._walk(out); }
  }
  querySelectorAll(sel) {
    const out = [];
    this._walk(out);
    const cls = sel.startsWith('.') ? sel.slice(1) : null;
    return out.filter((e) => cls ? e.classes.includes(cls) : e.selector === sel);
  }
  querySelector(sel) { return this.querySelectorAll(sel)[0] || null; }
}

function descEl(el) {
  if (!el) return null;
  return {
    selector: el.selector,
    className: el.className,
    attributes: norm(el.attributes),
    props: norm(el.props),
    children: el.children.map(descEl),
  };
}

// ---------------------------------------------------------------------------
// Fake value objects.
// ---------------------------------------------------------------------------
class FakeRange {
  constructor(a, b, c, d) {
    if (typeof a === 'object') {
      this.startLineNumber = a.startLineNumber;
      this.startColumn = a.startColumn;
      this.endLineNumber = a.endLineNumber;
      this.endColumn = a.endColumn;
    } else {
      this.startLineNumber = a; this.startColumn = b; this.endLineNumber = c; this.endColumn = d;
    }
  }
  static lift(r) { return new FakeRange(r); }
}
function descRange(r) {
  if (!r) return null;
  return [r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn];
}

class FakeURI {
  constructor(value, kind) { this.value = value; this.kind = kind; }
  static parse(v) { return new FakeURI(v, 'parse'); }
  static file(v) { return new FakeURI(v, 'file'); }
  toString() { return this.value; }
}

const MarkerSeverity = {
  Hint: 1, Info: 2, Warning: 4, Error: 8,
  compare: (a, b) => b - a,
  toString: (a) => ({ 1: 'Hint', 2: 'Info', 4: 'Warning', 8: 'Error' })[a] || '',
  toSeverity: (a) => (a === 8 ? 3 : a === 4 ? 2 : a === 2 ? 1 : a === 1 ? 0 : 1),
};

function severityIconClassName(severity) {
  // Receives the already-toSeverity-mapped Severity value (the source calls
  // SeverityIcon.className(MarkerSeverity.toSeverity(severity))).
  const classes = { 3: 'codicon codicon-error', 2: 'codicon codicon-warning', 1: 'codicon codicon-info', 0: 'severity-ignore codicon codicon-info' };
  return 'marker-severity ' + (classes[severity] || '');
}

const IMarkerData = {
  makeKey(m) {
    return [m.source || '', m.code && m.code.value ? m.code.value : (typeof m.code === 'string' ? m.code : ''),
      m.severity, String(m.message), m.startLineNumber, m.startColumn, m.endLineNumber, m.endColumn].join('¦');
  },
};

function makeMarker(o) {
  return {
    owner: o.owner || 'test',
    resource: o.resource || new FakeURI('inmemory://markerHoverTest/model', 'parse'),
    severity: o.severity,
    message: o.message,
    source: o.source,
    code: o.code,
    relatedInformation: o.relatedInformation,
    startLineNumber: o.startLineNumber ?? 1,
    startColumn: o.startColumn ?? 1,
    endLineNumber: o.endLineNumber ?? 1,
    endColumn: o.endColumn ?? 1,
  };
}

class FakeDisposable {
  constructor(name) { this.name = name || 'd'; }
  dispose() { env.journal.push(['dispose', this.name]); }
}
class FakeStore {
  constructor(name) { this.name = name || 'store'; this.items = []; }
  add(o) { this.items.push(o); return o; }
  dispose() { env.journal.push(['storeDispose', this.name]); for (const i of this.items) if (i && i.dispose) i.dispose(); }
}
function toDisposable(fn) { return { dispose: fn }; }
function disposableTimeout(fn, ms, store) {
  env.journal.push(['disposableTimeout', ms]);
  return new FakeDisposable('timeout');
}

class FakeCancelablePromise {
  constructor(compute) {
    this._compute = compute;
    this._cancelled = false;
  }
  cancel() { this._cancelled = true; env.journal.push(['promiseCancel']); }
  then(ok, err) {
    env.journal.push(['promiseThen', this._cancelled]);
    Promise.resolve(this._compute({ id: 'token' })).then((v) => {
      if (!this._cancelled) ok(v);
    }).catch(err || (() => {}));
  }
}
function createCancelablePromise(compute) { return new FakeCancelablePromise(compute); }

// ---------------------------------------------------------------------------
// Fake modules substituted for the real imports (matched by suffix).
// ---------------------------------------------------------------------------
const dom = {
  $: (selector) => new FakeElement(selector),
  append: (parent, child) => { parent.appendChild(child); return child; },
  addDisposableListener: (el, type, handler) => {
    env.journal.push(['listener', type]);
    return new FakeDisposable('listener:' + type);
  },
  getDomNodePagePosition: () => ({ left: 10, top: 20, width: 30, height: 40 }),
};

function makeEditor() {
  const markerDecorationsService = {
    getMarker: (uri, d) => env.markers.find((m) => m.startLineNumber === d.range.startLineNumber
      && m.startColumn === d.range.startColumn) || null,
  };
  const openerService = { open: () => { env.journal.push(['openerOpen']); return Promise.resolve({}); } };
  const menuService = {
    getMenuActions: (menuId, ctx) => {
      env.journal.push(['getMenuActions', menuId]);
      return [['navigation', env.menuActions]];
    },
  };
  const contextKeyService = { id: 'ctx' };
  const languageFeaturesService = { codeActionProvider: { id: 'provider' } };
  const progressService = { id: 'progress' };
  const editor = {
    hasModel: () => env.hasModel,
    getModel: () => ({
      uri: new FakeURI('inmemory://markerHoverTest/model', 'parse'),
      isValidRange: (r) => env.isValidRange,
      getLineMaxColumn: (line) => env.lineMaxColumn,
    }),
    getOption: (opt) => env.readOnly,
    applyFontInfo: () => {},
    focus: () => env.journal.push(['focus']),
    setSelection: (r) => env.journal.push(['setSelection', descRange(r)]),
    markerDecorationsService,
    openerService,
    menuService,
    contextKeyService,
    languageFeaturesService,
    progressService,
    // Constructor-injected services (same fake instances as above).
    _services: [markerDecorationsService, openerService, languageFeaturesService, menuService, contextKeyService],
  };
  return editor;
}

function makeContext() {
  const fragment = new FakeElement('fragment');
  return {
    fragment,
    statusBar: {
      addAction: (o) => env.journal.push(['addAction', o.label, o.commandId]),
      append: (el) => el,
    },
    hide: () => env.journal.push(['hide']),
    focus: () => env.journal.push(['focusContext']),
    setMinimumDimensions: () => {},
    onContentsChanged: () => env.journal.push(['onContentsChanged']),
  };
}

const codeActionDeps = {
  CodeActionTriggerType: { Invoke: 1 },
  quickFixCommandId: 'editor.action.quickFix',
  ApplyCodeActionReason: { FromProblemsHover: 'fromProblemsHover' },
  getCodeActions: (provider, model, range, trigger, progress, token) => {
    env.journal.push(['getCodeActions', descRange(range), trigger.type]);
    const set = {
      validActions: env.codeActions.map((a) => ({ action: a })),
      dispose: () => {},
    };
    return Promise.resolve(set);
  },
  CodeActionController: {
    get: () => env.codeActionController ? { id: 'cac' } : undefined,
  },
};

const typesDeps = {
  CodeActionKind: { QuickFix: 'quickfix' },
  CodeActionTriggerSource: { QuickFixHover: 'quick fix hover window' },
  CodeActionTrigger: class CodeActionTrigger {},
};

const gotoErrorDeps = {
  MarkerController: { get: () => env.markerController ? { showAtMarker: (m) => env.journal.push(['showAtMarker', m.message]) } : undefined },
  NextMarkerAction: { ID: 'editor.action.marker.next' },
};

const actionsDeps = {
  IMenuService: class IMenuService {},
  MenuId: { MarkerHoverStatusBar: 'MarkerHoverParticipant.StatusBar' },
  MenuItemAction: class MenuItemAction {},
};

const deps = [
  ['browser/dom.js', dom],
  ['severityIcon/severityIcon.js', { SeverityIcon: { className: severityIconClassName } }],
  ['common/arrays.js', { isNonEmptyArray: (o) => Array.isArray(o) && o.length > 0 }],
  ['common/async.js', {
    createCancelablePromise,
    disposableTimeout,
    CancelablePromise: FakeCancelablePromise,
  }],
  ['common/errors.js', { onUnexpectedError: (e) => env.journal.push(['onUnexpectedError', String(e)]) }],
  ['common/lifecycle.js', {
    Disposable: FakeDisposable,
    DisposableStore: FakeStore,
    toDisposable,
  }],
  ['common/resources.js', { basename: (u) => u.value.split('/').pop() }],
  ['browser/editorBrowser.js', {}],
  ['common/config/editorOptions.js', { EditorOption: { readOnly: 'readOnly' } }],
  ['common/core/range.js', { Range: FakeRange }],
  ['common/languages.js', { CodeActionTriggerType: { Invoke: 1 } }],
  ['common/model.js', {}],
  ['common/services/languageFeatures.js', {}],
  ['common/services/markerDecorations.js', {}],
  ['codeAction/browser/codeAction.js', codeActionDeps],
  ['codeAction/browser/codeActionController.js', codeActionDeps],
  ['codeAction/common/types.js', typesDeps],
  ['gotoError/browser/gotoError.js', gotoErrorDeps],
  ['hoverTypes.js', {
    HoverAnchorType: { Range: 1, ForeignElement: 2 },
    RenderedHoverParts: class RenderedHoverParts {
      constructor(parts, disposables) { this.renderedHoverParts = parts; this.disposables = disposables; }
      dispose() { if (this.disposables && this.disposables.dispose) this.disposables.dispose(); }
    },
  }],
  ['nls.js', {
    localize: (key, message, ...args) => {
      let out = message;
      args.forEach((a, i) => { out = out.replace('{' + i + '}', String(a)); });
      return out;
    },
  }],
  ['actions/common/actions.js', actionsDeps],
  ['contextkey/common/contextkey.js', {}],
  ['editor/common/editor.js', {}],
  ['markers/common/markers.js', { MarkerSeverity }],
  ['opener/common/opener.js', {}],
  ['progress/common/progress.js', { Progress: { None: { id: 'none' } } }],
  ['common/themables.js', { ThemeIcon: { asClassName: (c) => c } }],
  ['common/codicons.js', { Codicon: { sparkle: 'codicon-sparkle' } }],
];

function loadModule() {
  return transpile(SRC, (id) => {
    for (const [k, v] of deps) {
      if (id.endsWith(k) || id === k) return v;
    }
    return {};
  });
}

// ---------------------------------------------------------------------------
// Cases.
// ---------------------------------------------------------------------------
const truth = { cases: [] };
async function run(name, fn) {
  reset();
  const mod = loadModule();
  const value = await fn(mod);
  truth.cases.push([name, { journal: env.journal, result: norm(value) }]);
}

function makeParticipant(mod) {
  const editor = makeEditor();
  return { participant: new mod.MarkerHoverParticipant(editor, ...editor._services), editor };
}

function makeHover(mod, participant, o) {
  const marker = makeMarker(o);
  return new mod.MarkerHover(participant, FakeRange.lift(marker), marker);
}

(async () => {
  // --- MarkerHover.isValidForHoverAnchor ---
  await run('isValidForHoverAnchor_range', async (mod) => {
    const { participant } = makeParticipant(mod);
    const hover = makeHover(mod, participant, { severity: 8, message: 'm', startColumn: 5, endColumn: 20 });
    return { valid: hover.isValidForHoverAnchor({ type: 1, range: new FakeRange(1, 7, 1, 10) }) };
  });
  await run('isValidForHoverAnchor_outside', async (mod) => {
    const { participant } = makeParticipant(mod);
    const hover = makeHover(mod, participant, { severity: 8, message: 'm', startColumn: 5, endColumn: 20 });
    return { valid: hover.isValidForHoverAnchor({ type: 1, range: new FakeRange(1, 2, 1, 4) }) };
  });
  await run('isValidForHoverAnchor_foreign', async (mod) => {
    const { participant } = makeParticipant(mod);
    const hover = makeHover(mod, participant, { severity: 8, message: 'm', startColumn: 5, endColumn: 20 });
    return { valid: hover.isValidForHoverAnchor({ type: 2, range: new FakeRange(1, 7, 1, 10) }) };
  });

  // --- getAccessibleContent ---
  await run('accessibleContent_simple', async (mod) => {
    const { participant } = makeParticipant(mod);
    const hover = makeHover(mod, participant, { severity: 8, message: 'Boom' });
    return { text: participant.getAccessibleContent(hover) };
  });
  await run('accessibleContent_hint', async (mod) => {
    const { participant } = makeParticipant(mod);
    const hover = makeHover(mod, participant, { severity: 1, message: 'Hint text' });
    return { text: participant.getAccessibleContent(hover) };
  });
  await run('accessibleContent_related', async (mod) => {
    const { participant } = makeParticipant(mod);
    const hover = makeHover(mod, participant, {
      severity: 4, message: 'Multi\nLine',
      relatedInformation: [{
        resource: new FakeURI('/related.ts', 'file'), message: 'Related message',
        startLineNumber: 2, startColumn: 3, endLineNumber: 2, endColumn: 6,
      }],
    });
    return { text: participant.getAccessibleContent(hover) };
  });

  // --- computeSync ---
  await run('computeSync_no_model', async (mod) => {
    const { participant } = makeParticipant(mod);
    env.hasModel = false;
    const result = participant.computeSync({ type: 1, range: new FakeRange(1, 1, 1, 5) }, []);
    return { count: result.length };
  });
  await run('computeSync_invalid_range', async (mod) => {
    const { participant } = makeParticipant(mod);
    env.isValidRange = false;
    const result = participant.computeSync({ type: 1, range: new FakeRange(1, 1, 1, 5) }, []);
    return { count: result.length };
  });
  await run('computeSync_markers', async (mod) => {
    const { participant } = makeParticipant(mod);
    env.markers = [
      makeMarker({ severity: 8, message: 'err', startLineNumber: 3, startColumn: 2, endColumn: 9 }),
      makeMarker({ severity: 4, message: 'warn', startLineNumber: 4, startColumn: 6, endColumn: 11 }),
    ];
    const decorations = [
      { range: new FakeRange(3, 2, 3, 9) },
      { range: new FakeRange(4, 6, 4, 11) },
      { range: new FakeRange(7, 1, 7, 4) },
    ];
    const anchorRange = new FakeRange(3, 5, 3, 8);
    const result = participant.computeSync({ type: 1, range: anchorRange }, decorations);
    return {
      count: result.length,
      ranges: result.map((h) => descRange(h.range)),
      messages: result.map((h) => h.marker.message),
    };
  });

  // --- renderHoverParts: official severity-sort case ---
  await run('render_severity_sort', async (mod) => {
    const { participant } = makeParticipant(mod);
    const parts = [
      makeHover(mod, participant, { severity: 1, message: 'Hint diagnostic', startColumn: 10, endColumn: 15 }),
      makeHover(mod, participant, { severity: 2, message: 'Info diagnostic', startColumn: 10, endColumn: 15 }),
      makeHover(mod, participant, { severity: 4, message: 'First warning', startColumn: 10, endColumn: 15 }),
      makeHover(mod, participant, { severity: 4, message: 'Second warning', startColumn: 12, endColumn: 15 }),
      makeHover(mod, participant, { severity: 8, message: 'Expected to find )', startColumn: 14, endColumn: 15 }),
    ];
    const original = parts.slice();
    const context = makeContext();
    const rendered = participant.renderHoverParts(context, parts);
    return {
      messages: rendered.renderedHoverParts.map((p) => p.hoverPart.marker.message),
      icons: Array.from(context.fragment.querySelectorAll('.marker-severity')).map((icon) => ({
        className: icon.className,
        role: icon.getAttribute('role'),
        label: icon.getAttribute('aria-label'),
      })),
      accessibleContent: rendered.renderedHoverParts.map((p) => participant.getAccessibleContent(p.hoverPart)),
      inputUnchanged: parts.every((p, i) => p === original[i]),
    };
  });

  // --- renderHoverParts: single marker with code + related ---
  await run('render_single_with_code_related', async (mod) => {
    const { participant } = makeParticipant(mod);
    const hover = makeHover(mod, participant, {
      severity: 4, message: 'First line\nSecond line', source: 'test-source',
      code: { value: 'test-code', target: new FakeURI('https://example.com/diagnostic', 'parse') },
      startColumn: 1, endColumn: 5,
      relatedInformation: [{
        resource: new FakeURI('/related.ts', 'file'), message: 'Related message',
        startLineNumber: 2, startColumn: 3, endLineNumber: 2, endColumn: 6,
      }],
    });
    const context = makeContext();
    participant.renderHoverParts(context, [hover]);
    const message = context.fragment.querySelector('.marker-message');
    return {
      messageHtml: message ? descEl(message.firstElementChild) : null,
      whiteSpace: message ? message.querySelector('span').style.whiteSpace : null,
      code: message ? message.querySelector('.code-link').getAttribute('href') : null,
      source: message ? message.children[1].firstElementChild.innerText : null,
      related: message ? message.lastElementChild.innerText : null,
      accessibleContent: participant.getAccessibleContent(hover),
    };
  });

  // --- renderHoverParts empty ---
  await run('render_empty', async (mod) => {
    const { participant } = makeParticipant(mod);
    const rendered = participant.renderHoverParts(makeContext(), []);
    return { count: rendered.renderedHoverParts.length };
  });

  // --- statusbar branches ---
  await run('statusbar_readonly_menu', async (mod) => {
    const { participant } = makeParticipant(mod);
    env.readOnly = true;
    env.menuActions = [{ id: 'fix', label: 'Fix', class: 'codicon-sparkle', enabled: true }];
    const hover = makeHover(mod, participant, { severity: 8, message: 'err' });
    participant.renderHoverParts(makeContext(), [hover]);
    return { journal: env.journal };
  });
  await run('statusbar_editable_quickfix', async (mod) => {
    const { participant } = makeParticipant(mod);
    env.readOnly = false;
    env.codeActions = [{ title: 'AI Fix', isAI: true, command: { id: 'ai.fix' } }];
    const hover = makeHover(mod, participant, { severity: 8, message: 'err' });
    participant.renderHoverParts(makeContext(), [hover]);
    await new Promise((r) => setImmediate(r));
    return { journal: env.journal };
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
