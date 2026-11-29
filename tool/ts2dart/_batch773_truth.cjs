// Truth harness for batch773:
// editor/browser/widget/diffEditor/features/movedBlocksLinesFeature.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake DOM / observable / editor / diff model / view zone / action / service
// modules. Every case starts from a fresh `env`, so no state leaks between
// cases. The recorded JSON is replayed verbatim by
// test/monaco_batch773_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/browser/widget/diffEditor/features/movedBlocksLinesFeature.ts');
const OUT = path.join(__dirname, 'batch773_truth.json');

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
// Resettable fake environment and recursive normalizer.
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = {
    journal: [],
    idCounter: 0,
    reactions: [],
    signals: [],
    notifying: false,
    listeners: {},
    layouts: {
      original: {
        width: 1000, height: 600, verticalScrollbarWidth: 14,
        contentLeft: 70, glyphMarginWidth: 20, lineNumbersWidth: 40,
      },
      modified: {
        width: 1000, height: 600, verticalScrollbarWidth: 14,
        contentLeft: 70, glyphMarginWidth: 20, lineNumbersWidth: 40,
      },
    },
    scroll: { original: 100, modified: 200 },
    tops: { original: {}, modified: {} },
    svg: null,
    appliedZones: [],
    overlays: [],
    actions: [],
    actionBars: [],
    model: null,
    editors: null,
    feature: null,
  };
}

function nextId(prefix) {
  env.idCounter++;
  return prefix + ':' + env.idCounter;
}

/** Recursive normalizer applied to every recorded value. */
function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.__tokenName || v.name || 'fn';
  if (typeof v === 'object') {
    if (typeof v.id === 'string') return v.id;
    if (typeof v.name === 'string' && Object.keys(v).length <= 2) return v.name;
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (k === 'dispose' || k === 'cb' || k === 'callback' || k === 'domNode'
          || k === 'run' || k === 'getValue' || k === 'onDidChangeViewZones'
          || k === 'onDidScrollChange' || k === 'onDidLayoutChange'
          || k === 'onDidFocusEditorWidget') {
        continue;
      }
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

function j(...args) {
  env.journal.push(args.map(norm));
}

// ---------------------------------------------------------------------------
// Fake observable system (synchronous, recompute-on-read, broadcast notify).
// ---------------------------------------------------------------------------
function notify() {
  if (env.notifying) return;
  env.notifying = true;
  try {
    for (const r of env.reactions.slice()) {
      if (!r.disposed) r.run();
    }
  } finally {
    env.notifying = false;
  }
}

function reader(store) {
  return { read() {}, store };
}

class FakeDisposable {
  constructor() { this.items = []; this.disposed = false; }
  _register(o) { this.items.push(o); return o; }
  dispose() {
    if (this.disposed) return;
    this.disposed = true;
    for (const o of this.items) {
      if (o && typeof o.dispose === 'function') o.dispose();
    }
    this.items = [];
  }
}

class FakeStore {
  constructor() { this.items = []; }
  add(o) {
    this.items.push(o);
    j('storeAdd', o && o.kind ? o.kind : 'object');
    return o;
  }
  dispose() {
    for (const o of this.items) {
      if (o && typeof o.dispose === 'function') o.dispose();
    }
    this.items = [];
  }
}

class ObsValue {
  constructor(owner, value, name) {
    this.owner = owner;
    this.value = value;
    this.name = name || null;
  }
  read() { return this.value; }
  get() { return this.value; }
  set(value, tx) {
    if (Object.is(this.value, value)) return;
    this.value = value;
    if (this.name) j('set', this.name, value);
    notify();
  }
  map(fn) { return new DerivedMap(this, fn); }
}

class DerivedMap {
  constructor(source, fn) { this.source = source; this.fn = fn; }
  read(r) { return this.fn(this.source.read(r)); }
  get() { return this.read(null); }
}

class Derived {
  constructor(owner, compute) {
    this.owner = owner;
    this.compute = compute;
    this.store = null;
    this.value = undefined;
  }
  _recompute() {
    if (this.store) this.store.dispose();
    const store = new FakeStore();
    this.store = store;
    const result = this.compute(reader(store));
    this.value = result;
  }
  read() { this._recompute(); return this.value; }
  get() { this._recompute(); return this.value; }
  map(fn) { return new DerivedMap(this, fn); }
}

class FromEventObservable {
  constructor(owner, event, getValue) {
    this.owner = owner;
    this.getValue = getValue;
    this.value = getValue();
    event(() => {
      this.value = this.getValue();
      notify();
    });
  }
  read() { return this.value; }
  get() { return this.value; }
  map(fn) { return new DerivedMap(this, fn); }
}

class Signal {
  constructor(name, event) {
    this.name = name;
    this.version = 0;
    env.signals.push(this);
    event(() => {
      this.version++;
      notify();
    });
  }
  read() { return undefined; }
  trigger() {
    this.version++;
    notify();
  }
}

function makeReaction(kind, run) {
  const r = { kind, disposed: false, run };
  env.reactions.push(r);
  r.run();
  return {
    kind,
    dispose() { r.disposed = true; },
  };
}

function autorun(fn) {
  return makeReaction('autorun', () => {
    if (env.feature && fn && fn.__desc) { /* no-op, description only */ }
    fn(reader(null));
  });
}

function autorunWithStore(fn) {
  let store = null;
  const r = {
    kind: 'autorunWithStore',
    disposed: false,
    run() {
      if (store) store.dispose();
      store = new FakeStore();
      fn(reader(null), store);
    },
  };
  env.reactions.push(r);
  r.run();
  return {
    kind: 'autorunWithStore',
    dispose() { r.disposed = true; if (store) store.dispose(); },
  };
}

function autorunHandleChanges(options, fn) {
  const previous = new Map();
  for (const s of env.signals) previous.set(s, s.version);
  const r = {
    kind: 'autorunHandleChanges',
    disposed: false,
    run() {
      const changed = new Map();
      for (const s of env.signals) {
        const before = previous.get(s);
        changed.set(s, before !== undefined && s.version !== before);
      }
      const summary = options.changeTracker.createChangeSummary();
      const shouldRun = options.changeTracker.handleChange(
        { didChange: (s) => !!changed.get(s) }, summary,
      );
      for (const s of env.signals) previous.set(s, s.version);
      if (shouldRun) fn(reader(null));
    },
  };
  env.reactions.push(r);
  r.run();
  return {
    kind: 'autorunHandleChanges',
    dispose() { r.disposed = true; },
  };
}

function recomputeInitiallyAndOnChange(observable) {
  return autorun(() => { observable.read(reader(null)); });
}

function constObservable(value) {
  return { read() { return value; }, get() { return value; } };
}

function toDisposable(fn) {
  return { kind: 'disposable', dispose: fn };
}

// ---------------------------------------------------------------------------
// Fake DOM.
// ---------------------------------------------------------------------------
function camelToKebab(key) {
  return key.replace(/[A-Z]/g, (m) => '-' + m.toLowerCase());
}

function setStyle(node, key, value) {
  node.styleValues[key] = value;
  j('styleSet', node.id, key, value);
}

function makeNode(tag, ns) {
  const styleValues = {};
  const node = {
    id: nextId(tag),
    kind: 'dom',
    tag,
    ns,
    attrs: {},
    classes: new Set(),
    styleValues,
    style: {},
    children: [],
    removed: false,
    classList: {
      add(c) { node.classes.add(c); j('classAdd', node.id, c); },
      toggle(c, force) {
        if (force) node.classes.add(c); else node.classes.delete(c);
        j('classToggle', node.id, c, force);
      },
    },
    setAttribute(k, v) {
      node.attrs[k] = String(v);
      j('setAttribute', node.id, k, String(v));
    },
    appendChild(c) { node.children.push(c); j('appendChild', node.id, c.id); },
    replaceChildren() { node.children = []; j('replaceChildren', node.id); },
    remove() { node.removed = true; j('remove', node.id); },
  };
  for (const p of ['left', 'height', 'width']) {
    Object.defineProperty(node.style, p, {
      get() { return styleValues[camelToKebab(p)]; },
      set(v) { setStyle(node, camelToKebab(p), v); },
    });
  }
  if (ns === 'http://www.w3.org/2000/svg' && tag === 'svg') env.svg = node;
  return node;
}

function createElementNS(ns, tag) {
  const node = makeNode(tag, ns);
  j('createElementNS', node.id, ns, tag);
  return node;
}

global.document = { createElementNS };

function h(spec, attrs, children) {
  const match = /^([a-z]+)(?:\.([\w-]+))?(?:@(\w+))?$/.exec(spec);
  if (!match) throw new Error('bad h spec: ' + spec);
  const node = makeNode(match[1], 'html');
  j('hCreate', node.id, spec);
  if (match[2]) node.classList.add(match[2]);
  const result = { root: node };
  if (match[3]) result[match[3]] = node;
  if (attrs && attrs.style) {
    for (const [k, v] of Object.entries(attrs.style)) setStyle(node, camelToKebab(k), v);
  }
  if (children) {
    for (const child of children) {
      const childNode = child && child.root ? child.root : child;
      node.appendChild(childNode);
      if (child && child.root) {
        for (const key of Object.keys(child)) {
          if (key !== 'root') result[key] = child[key];
        }
      }
    }
  }
  return result;
}

function sortObj(obj) {
  const out = {};
  for (const k of Object.keys(obj).sort()) out[k] = norm(obj[k]);
  return out;
}

function descNode(node) {
  return {
    nodeId: node.id,
    tag: node.tag,
    ns: node.ns,
    removed: node.removed,
    classes: [...node.classes].sort(),
    attrs: sortObj(node.attrs),
    style: sortObj(node.styleValues),
    children: node.children.map(descNode),
  };
}

// ---------------------------------------------------------------------------
// Fake view zones / overlay / actions / services.
// ---------------------------------------------------------------------------
function PlaceholderViewZone(afterLineNumber, heightInPx) {
  const zone = {
    id: nextId('zone'),
    kind: 'viewZone',
    afterLineNumber,
    heightInPx,
    actualTop: new ObsValue(null, null, 'top'),
    actualHeight: new ObsValue(null, null, 'height'),
    setZoneId(zoneId) { this.zoneId = zoneId; },
  };
  const afterValue = afterLineNumber && typeof afterLineNumber.get === 'function'
    ? afterLineNumber.get() : afterLineNumber;
  j('viewZone', zone.id, afterValue, heightInPx);
  return zone;
}

function applyStyle(domNode, style) {
  return autorun(() => {
    for (const [key, raw] of Object.entries(style)) {
      let val = raw;
      if (val && typeof val === 'object' && 'read' in val) val = val.read(reader(null));
      if (typeof val === 'number') val = `${val}px`;
      setStyle(domNode, camelToKebab(key), val);
    }
  });
}

function applyViewZones(editor, viewZones) {
  return autorun(() => {
    const zones = viewZones.read(reader(null));
    env.appliedZones.push([editor.id, zones.map((z) => z.id)]);
    j('applyViewZones', editor.id, zones.map((z) => z.id));
    for (const z of zones) z.setZoneId(nextId('zoneId'));
  });
}

class ViewZoneOverlayWidget extends FakeDisposable {
  constructor(editor, viewZone, htmlElement) {
    super();
    this.editorId = editor.id;
    this.zoneId = viewZone.id;
    this.id = htmlElement.id;
    env.overlays.push(this);
    j('overlayCreate', editor.id, viewZone.id, htmlElement.id);
    j('overlayWidgetAdd', editor.id, htmlElement.id);
    this._register(applyStyle(htmlElement, {
      height: viewZone.actualHeight,
      top: viewZone.actualTop,
    }));
  }
  dispose() {
    if (this.editorId) j('overlayWidgetRemove', this.editorId);
    super.dispose();
  }
}

class FakeActionBar extends FakeDisposable {
  constructor(container, options) {
    super();
    this.id = nextId('actionBar');
    this.actions = [];
    env.actionBars.push(this);
    j('actionBarCreate', container.id, options.highlightToggledItems);
  }
  push(action, options) {
    this.actions.push(action);
    j('actionPush', action.id, action.label, options.icon, options.label);
  }
}

class FakeAction {
  constructor(id, label, cssClass, enabled, run) {
    this.id = id || nextId('action');
    this.label = label;
    this.cssClass = cssClass;
    this.enabled = enabled;
    this._run = run;
    this._checked = false;
    env.actions.push(this);
    j('actionCreate', this.id, label, cssClass, enabled);
  }
  get checked() { return this._checked; }
  set checked(v) {
    this._checked = v;
    j('actionChecked', this.id, v);
  }
  run() {
    j('actionRun', this.id);
    if (this._run) this._run();
  }
}

function localize(key, message, ...args) {
  j('localize', key, message, args);
  let text = message;
  for (let i = 0; i < args.length; i++) {
    text = text.replace('{' + i + '}', String(args[i]));
  }
  return text;
}

// ---------------------------------------------------------------------------
// Fake comparators / ranges / events / editors / model.
// ---------------------------------------------------------------------------
const numberComparator = (a, b) => a - b;
const booleanComparator = (a, b) => numberComparator(a ? 1 : 0, b ? 1 : 0);
const compareBy = (selector, comparator) => (a, b) => comparator(selector(a), selector(b));
const tieBreakComparators = (...comparators) => (a, b) => {
  for (const c of comparators) {
    const r = c(a, b);
    if (r !== 0) return r;
  }
  return 0;
};
function findMaxIdx(array, comparator) {
  if (array.length === 0) return -1;
  let maxIdx = 0;
  for (let i = 1; i < array.length; i++) {
    if (comparator(array[i], array[maxIdx]) > 0) maxIdx = i;
  }
  return maxIdx;
}

class OffsetRange {
  constructor(start, endExclusive) {
    this.start = start;
    this.endExclusive = endExclusive;
  }
  get length() { return this.endExclusive - this.start; }
  intersect(other) {
    const start = Math.max(this.start, other.start);
    const end = Math.min(this.endExclusive, other.endExclusive);
    return start <= end ? new OffsetRange(start, end) : undefined;
  }
  static addRange(range, sortedRanges) {
    let i = 0;
    while (i < sortedRanges.length && sortedRanges[i].endExclusive < range.start) i++;
    let j = i;
    while (j < sortedRanges.length && sortedRanges[j].start <= range.endExclusive) j++;
    if (i === j) sortedRanges.splice(i, 0, range);
    else {
      const start = Math.min(range.start, sortedRanges[i].start);
      const end = Math.max(range.endExclusive, sortedRanges[j - 1].endExclusive);
      sortedRanges.splice(i, j - i, new OffsetRange(start, end));
    }
  }
}

class OffsetRangeSet {
  constructor() { this._sortedRanges = []; }
  get ranges() { return [...this._sortedRanges]; }
  addRange(range) { OffsetRange.addRange(range, this._sortedRanges); }
  intersectsStrict(other) {
    let i = 0;
    while (i < this._sortedRanges.length && this._sortedRanges[i].endExclusive <= other.start) i++;
    return i < this._sortedRanges.length && this._sortedRanges[i].start < other.endExclusive;
  }
  intersectWithRange(other) {
    const result = new OffsetRangeSet();
    for (const range of this._sortedRanges) {
      const intersection = range.intersect(other);
      if (intersection) result.addRange(intersection);
    }
    return result;
  }
  intersectWithRangeLength(other) { return this.intersectWithRange(other).length; }
  get length() { return this._sortedRanges.reduce((prev, cur) => prev + cur.length, 0); }
}

function makeEvent(name) {
  const event = (cb) => {
    (env.listeners[name] ||= []).push(cb);
    j('listen', name);
    return { kind: 'listener', dispose() {} };
  };
  event.__name = name;
  return event;
}

function fireEvent(name) {
  const listeners = env.listeners[name] || [];
  for (const cb of listeners.slice()) cb(undefined);
}

function topFor(editorId, lineNumber) {
  const saved = env.tops[editorId][lineNumber];
  return saved === undefined ? lineNumber * 20 : saved;
}

function makeEditor(id) {
  const editor = {
    id,
    onDidScrollChange: makeEvent(id + '.onDidScrollChange'),
    onDidChangeViewZones: makeEvent(id + '.onDidChangeViewZones'),
    onDidLayoutChange: makeEvent(id + '.onDidLayoutChange'),
    onDidFocusEditorWidget: makeEvent(id + '.onDidFocusEditorWidget'),
    getScrollTop() { return env.scroll[id]; },
    getTopForLineNumber(lineNumber, includeViewZones) {
      const value = topFor(id, lineNumber);
      j('getTopForLineNumber', id, lineNumber, includeViewZones, value);
      return value;
    },
    getLayoutInfo() { return env.layouts[id]; },
    addOverlayWidget(widget) { j('addOverlayWidget', id); },
    removeOverlayWidget(widget) { j('removeOverlayWidget', id); },
    focus() { j('focusEditor', id); },
  };
  return editor;
}

function makeLineRange(startLineNumber, endLineNumberExclusive) {
  return {
    startLineNumber,
    endLineNumberExclusive,
    contains(n) { return n >= startLineNumber && n < endLineNumberExclusive; },
  };
}

function makeMove(id, original, modified, changeCount) {
  return {
    id,
    changes: new Array(changeCount || 0).fill({}),
    lineRangeMapping: {
      original: makeLineRange(original[0], original[1]),
      modified: makeLineRange(modified[0], modified[1]),
    },
  };
}

function makeModel(moves, active, compare, hasDiff) {
  const model = {
    id: 'model',
    diff: new ObsValue(null, hasDiff === false ? undefined : { id: 'diff', movedTexts: moves }, 'diff'),
    activeMovedText: new ObsValue(null, active || null, 'activeMovedText'),
    movedTextToCompare: new ObsValue(null, compare || null, 'movedTextToCompare'),
    setActiveMovedText(move) {
      j('setActiveMovedText', move);
      this.activeMovedText.value = move;
      notify();
    },
  };
  return model;
}

// ---------------------------------------------------------------------------
// Module dependencies.
// ---------------------------------------------------------------------------
const observableModule = {
  observableFromEvent: (ownerOrEvent, eventOrGetValue, getValue) => typeof getValue === 'function'
    ? new FromEventObservable(ownerOrEvent, eventOrGetValue, getValue)
    : new FromEventObservable(null, ownerOrEvent, eventOrGetValue),
  observableSignalFromEvent: (name, event) => new Signal(name, event),
  observableValue: (owner, value) => new ObsValue(owner, value, null),
  derived: (ownerOrCompute, compute) => typeof compute === 'function'
    ? new Derived(ownerOrCompute, compute)
    : new Derived(null, ownerOrCompute),
  autorun,
  autorunHandleChanges,
  autorunWithStore,
  constObservable,
  recomputeInitiallyAndOnChange,
  observableSignalFromEvent2: undefined,
};

const deps = [
  ['base/browser/dom.js', { h }],
  ['base/browser/ui/actionbar/actionbar.js', { ActionBar: FakeActionBar }],
  ['base/common/actions.js', { Action: FakeAction }],
  ['base/common/arrays.js', { booleanComparator, compareBy, numberComparator, tieBreakComparators }],
  ['base/common/arraysFind.js', { findMaxIdx }],
  ['base/common/codicons.js', { Codicon: { compareChanges: { id: 'compareChanges' } } }],
  ['base/common/lifecycle.js', { Disposable: FakeDisposable, toDisposable }],
  ['base/common/observable.js', observableModule],
  ['base/common/themables.js', { ThemeIcon: { asClassName: (icon) => 'codicon-' + icon.id } }],
  ['editorBrowser.js', {}],
  ['components/diffEditorEditors.js', {}],
  ['diffEditorViewModel.js', {}],
  ['utils.js', { PlaceholderViewZone, ViewZoneOverlayWidget, applyStyle, applyViewZones }],
  ['editorOptions.js', {}],
  ['lineRange.js', {}],
  ['offsetRange.js', { OffsetRange, OffsetRangeSet }],
  ['linesDiffComputer.js', {}],
  ['nls.js', { localize }],
];

function loadModule() {
  return transpile(SRC, (id) => {
    for (const [k, v] of deps) {
      if (id.endsWith(k)) return v;
    }
    return {};
  });
}

// ---------------------------------------------------------------------------
// Case helpers.
// ---------------------------------------------------------------------------
const truth = { cases: [] };
async function run(name, fn) {
  reset();
  const mod = loadModule();
  const value = await fn(mod);
  truth.cases.push([name, { journal: env.journal, result: norm(value) }]);
}

function setup(mod, options) {
  const o = options || {};
  if (o.layoutOriginal) env.layouts.original = o.layoutOriginal;
  if (o.layoutModified) env.layouts.modified = o.layoutModified;
  if (o.scroll) Object.assign(env.scroll, o.scroll);
  if (o.tops) Object.assign(env.tops, o.tops);
  const root = makeNode('div', 'html');
  const model = makeModel(o.moves || [], o.active, o.compare, o.hasDiff);
  const original = makeEditor('original');
  const modified = makeEditor('modified');
  const editors = {
    original,
    modified,
    originalCursor: new ObsValue(null, o.originalCursor || null, 'originalCursor'),
    modifiedCursor: new ObsValue(null, o.modifiedCursor || null, 'modifiedCursor'),
  };
  const diffModel = new ObsValue(null, model, 'diffModel');
  const originalLayout = o.layoutOriginal === null
    ? constObservable(null)
    : new FromEventObservable(null, original.onDidLayoutChange, () => env.layouts.original);
  const modifiedLayout = o.layoutModified === null
    ? constObservable(null)
    : new FromEventObservable(null, modified.onDidLayoutChange, () => env.layouts.modified);
  const feature = new mod.MovedBlocksLinesFeature(
    root, diffModel, originalLayout, modifiedLayout, editors,
  );
  feature.width.name = 'width';
  env.model = model;
  env.editors = editors;
  env.feature = feature;
  return { root, model, editors, feature };
}

function describe(mod, setupResult) {
  const m = setupResult.model;
  return {
    padding: mod.MovedBlocksLinesFeature.movedCodeBlockPadding,
    width: setupResult.feature.width.get(),
    dom: env.svg ? descNode(env.svg) : null,
    active: m.activeMovedText.get(),
    compare: m.movedTextToCompare.get(),
    zones: env.appliedZones.map(([editorId, zones]) => [editorId, zones]),
    overlays: env.overlays.map((o) => ({
      editor: o.editorId, zone: o.zoneId, root: o.id,
    })),
    actions: env.actions.map((a) => ({
      actionId: a.id, label: a.label, cssClass: a.cssClass,
      enabled: a.enabled, checked: a.checked,
    })),
  };
}

function setScroll(which, value) {
  env.scroll[which] = value;
  fireEvent(which + '.onDidScrollChange');
}

function setLayout(which, layout) {
  env.layouts[which] = layout;
  fireEvent(which + '.onDidLayoutChange');
}

function setCursor(which, position) {
  const observable = env.editors[which + 'Cursor'];
  observable.set(position, undefined);
}

function focus(which) {
  fireEvent(which + '.onDidFocusEditorWidget');
}

function pos(lineNumber) { return { lineNumber, column: 1 }; }

// ---------------------------------------------------------------------------
// Cases.
// ---------------------------------------------------------------------------
(async () => {
  await run('no_diff', async (mod) => {
    const s = setup(mod, { hasDiff: false });
    return describe(mod, s);
  });

  await run('empty_moves', async (mod) => {
    const s = setup(mod, { moves: [] });
    return describe(mod, s);
  });

  await run('single_move_no_changes', async (mod) => {
    const s = setup(mod, { moves: [makeMove('move:A', [10, 15], [20, 25], 0)] });
    return describe(mod, s);
  });

  await run('single_move_with_changes', async (mod) => {
    const s = setup(mod, { moves: [makeMove('move:A', [10, 15], [20, 25], 2)] });
    return describe(mod, s);
  });

  await run('scroll_offsets', async (mod) => {
    const s = setup(mod, {
      moves: [makeMove('move:A', [10, 15], [30, 35], 0)],
      scroll: { original: 137, modified: 245 },
      tops: { original: { 10: 200, 15: 260 }, modified: { 30: 620, 35: 680 } },
    });
    return describe(mod, s);
  });

  await run('two_moves_non_overlap', async (mod) => {
    const s = setup(mod, {
      moves: [
        makeMove('move:A', [10, 15], [20, 25], 0),
        makeMove('move:B', [30, 35], [40, 45], 0),
      ],
    });
    return describe(mod, s);
  });

  await run('two_moves_overlap', async (mod) => {
    const s = setup(mod, {
      moves: [
        makeMove('move:A', [10, 25], [20, 35], 0),
        makeMove('move:B', [15, 30], [25, 40], 0),
      ],
    });
    return describe(mod, s);
  });

  await run('sort_by_direction', async (mod) => {
    const s = setup(mod, {
      moves: [
        makeMove('move:down', [40, 45], [10, 15], 0),
        makeMove('move:up', [10, 15], [40, 45], 0),
      ],
    });
    return describe(mod, s);
  });

  await run('sort_tie_break', async (mod) => {
    const s = setup(mod, {
      moves: [
        makeMove('move:far', [50, 55], [60, 65], 0),
        makeMove('move:near', [10, 15], [20, 25], 0),
        makeMove('move:mid', [30, 35], [40, 45], 0),
      ],
    });
    return describe(mod, s);
  });

  await run('six_tracks_overflow', async (mod) => {
    const moves = [];
    for (let i = 0; i < 8; i++) {
      moves.push(makeMove('move:' + i, [10 + i, 40 - i], [50 + i, 80 - i], 0));
    }
    const s = setup(mod, { moves });
    return describe(mod, s);
  });

  await run('touching_ranges', async (mod) => {
    const s = setup(mod, {
      moves: [
        makeMove('move:A', [10, 20], [30, 40], 0),
        makeMove('move:B', [20, 30], [40, 50], 0),
      ],
      tops: { original: { 10: 200, 15: 300, 20: 400, 30: 600 }, modified: { 30: 600, 40: 800, 50: 1000 } },
    });
    return describe(mod, s);
  });

  await run('missing_original_layout', async (mod) => {
    const s = setup(mod, {
      moves: [makeMove('move:A', [10, 15], [20, 25], 0)],
      layoutOriginal: null,
    });
    return describe(mod, s);
  });

  await run('missing_modified_layout', async (mod) => {
    const s = setup(mod, {
      moves: [makeMove('move:A', [10, 15], [20, 25], 0)],
      layoutModified: null,
    });
    return describe(mod, s);
  });

  await run('view_zone_change_recompute', async (mod) => {
    const s = setup(mod, { moves: [makeMove('move:A', [10, 15], [20, 25], 0)] });
    const before = describe(mod, s);
    fireEvent('modified.onDidChangeViewZones');
    return { before, after: describe(mod, s) };
  });

  await run('scroll_change_recompute', async (mod) => {
    const s = setup(mod, { moves: [makeMove('move:A', [10, 15], [20, 25], 0)] });
    setScroll('original', 300);
    return describe(mod, s);
  });

  await run('active_moved_text_toggle', async (mod) => {
    const moves = [
      makeMove('move:A', [10, 15], [20, 25], 0),
      makeMove('move:B', [30, 35], [40, 45], 0),
    ];
    const s = setup(mod, { moves, active: moves[0] });
    const before = describe(mod, s);
    s.model.activeMovedText.set(moves[1], undefined);
    return { before, after: describe(mod, s) };
  });

  await run('focus_original_selects_move', async (mod) => {
    const moves = [
      makeMove('move:A', [10, 15], [20, 25], 0),
      makeMove('move:B', [30, 35], [40, 45], 0),
    ];
    const s = setup(mod, { moves, compare: moves[0] });
    setCursor('original', pos(32));
    focus('modified');
    focus('original');
    return describe(mod, s);
  });

  await run('focus_modified_selects_move', async (mod) => {
    const moves = [
      makeMove('move:A', [10, 15], [20, 25], 0),
      makeMove('move:B', [30, 35], [40, 45], 0),
    ];
    const s = setup(mod, { moves, compare: moves[1] });
    setCursor('modified', pos(42));
    focus('original');
    focus('modified');
    return describe(mod, s);
  });

  await run('focus_no_cursor_clears', async (mod) => {
    const moves = [makeMove('move:A', [10, 15], [20, 25], 0)];
    const s = setup(mod, { moves, active: moves[0] });
    focus('modified');
    return describe(mod, s);
  });

  await run('compare_action_toggle', async (mod) => {
    const s = setup(mod, { moves: [makeMove('move:A', [10, 15], [20, 25], 0)] });
    const compareAction = env.actions.find((a) => a.label === 'Compare');
    compareAction.run();
    const afterFirst = describe(mod, s);
    compareAction.run();
    return { afterFirst, afterSecond: describe(mod, s) };
  });

  await run('layout_change_positioning', async (mod) => {
    const s = setup(mod, { moves: [makeMove('move:A', [10, 15], [20, 25], 0)] });
    const before = describe(mod, s);
    setLayout('original', {
      width: 1500, height: 900, verticalScrollbarWidth: 20,
      contentLeft: 90, glyphMarginWidth: 30, lineNumbersWidth: 50,
    });
    return { before, after: describe(mod, s) };
  });

  await run('custom_layout_formula', async (mod) => {
    const s = setup(mod, {
      moves: [makeMove('move:A', [10, 15], [20, 25], 0)],
      layoutOriginal: {
        width: 800, height: 500, verticalScrollbarWidth: 9,
        contentLeft: 60, glyphMarginWidth: 12, lineNumbersWidth: 24,
      },
      layoutModified: {
        width: 800, height: 500, verticalScrollbarWidth: 11,
        contentLeft: 80, glyphMarginWidth: 16, lineNumbersWidth: 32,
      },
    });
    return describe(mod, s);
  });

  await run('dispose_feature', async (mod) => {
    const s = setup(mod, { moves: [makeMove('move:A', [10, 15], [20, 25], 0)] });
    s.feature.dispose();
    return describe(mod, s);
  });

  await run('move_with_fractional_midpoints', async (mod) => {
    const s = setup(mod, {
      moves: [makeMove('move:A', [11, 14], [21, 24], 0)],
      tops: { original: { 11: 201, 14: 262 }, modified: { 21: 401, 24: 462 } },
    });
    return describe(mod, s);
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
