// Truth harness for batch792:
// editor/browser/widget/multiDiffEditor/compressedVirtualizedScrollView.ts.
// Loads the REAL TS sources (view + layout, transpiled by TypeScript) with fake
// DOM / observable / scrollable / scheduler modules. The view instance is built
// with Object.create(proto) so the constructor DOM work is bypassed; every case
// seeds the private fields and drives `_update` directly, recording a journal
// of side effects and a final state snapshot. No fake state leaks between cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const DIR = path.join(VSCODE, 'editor/browser/widget/multiDiffEditor');
const SRC_VIEW = path.join(DIR, 'compressedVirtualizedScrollView.ts');
const SRC_LAYOUT = path.join(DIR, 'compressedVirtualizedScrollLayout.ts');
const OUT = path.join(__dirname, 'batch792_truth.json');

function compile(file) {
  return ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
}
function load(file, resolver, extra) {
  const mod = { exports: {} };
  let code = compile(file);
  if (extra) code += extra;
  new Function('require', 'module', 'exports', code)(resolver, mod, mod.exports);
  return mod.exports;
}

// ---------------------------------------------------------------------------
// Fakes shared by both transpiled modules.
// ---------------------------------------------------------------------------
class BugIndicatingError extends Error {
  constructor(message) { super(message); this.name = 'BugIndicatingError(' + message + ')'; }
}
const errorsStub = { BugIndicatingError };

class OffsetRange {
  constructor(start, endExclusive) { this.start = start; this.endExclusive = endExclusive; }
  static ofStartAndLength(start, length) { return new OffsetRange(start, start + length); }
  get length() { return this.endExclusive - this.start; }
  equals(o) { return this.start === o.start && this.endExclusive === o.endExclusive; }
  contains(o) { return this.start <= o && o < this.endExclusive; }
  isBefore(o) { return this.endExclusive <= o.start; }
  isAfter(o) { return this.start >= o.endExclusive; }
  toString() { return `[${this.start}, ${this.endExclusive})`; }
}
const offsetRangeStub = { OffsetRange };

const layout = load(SRC_LAYOUT, (spec) => {
  if (spec.includes('errors.js')) return errorsStub;
  if (spec.includes('offsetRange.js')) return offsetRangeStub;
  throw new Error('layout unexpected import: ' + spec);
});

// ---------------------------------------------------------------------------
// Per-case recorder.
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = { journal: [], appliedScrollTop: 0 };
}
function range(r) { return r === undefined || r === null ? null : [r.start, r.endExclusive]; }
function normLayout(l) {
  if (!l) return null;
  return {
    revision: l.revision,
    scrollTop: l.scrollTop,
    logicalScrollHeight: l.logicalScrollHeight,
    scrollHeight: l.scrollHeight,
    renderedHeight: l.renderedHeight,
    hiddenContentHeightAboveViewport: l.hiddenContentHeightAboveViewport,
    renderedViewport: range(l.renderedViewport),
    items: l.items.map((it) => [
      it.contentRange.start, it.contentRange.endExclusive,
      it.renderedRange.start, it.renderedRange.endExclusive,
      it.maxScrollOffset, it.scrollOffset, it.visibility,
    ]),
  };
}
function normGeom(g) {
  if (!g) return null;
  return {
    fromRevision: g.fromRevision, toRevision: g.toRevision,
    edits: g.edits.map((e) => [e.oldRange.start, e.oldRange.endExclusive,
      e.newRange.start, e.newRange.endExclusive]),
    anchorKind: g.anchorKind, anchorOffset: g.anchorOffset,
    mappedAnchorOffset: g.mappedAnchorOffset,
    anchorViewportOffset: g.anchorViewportOffset,
    desiredScrollTop: g.desiredScrollTop, appliedScrollTop: g.appliedScrollTop,
    leadingScrollSlack: g.leadingScrollSlack, trailingScrollSlack: g.trailingScrollSlack,
  };
}
function obs(name) {
  return {
    _v: undefined,
    get() { return this._v; },
    set(v, tx) { env.journal.push(['obsSet', name, name === 'geometryEdit' ? normGeom(v) : name === 'layout' ? normLayout(v) : v]); this._v = v; },
  };
}

// ---------------------------------------------------------------------------
// View module fakes (only the resolver path matters; constructor is bypassed).
// ---------------------------------------------------------------------------
const viewExports = load(SRC_VIEW, (spec) => {
  if (spec.includes('dom.js')) return {
    addDisposableListener() { return { dispose() {} }; },
    Dimension: class {}, getWindow() { return {}; },
    h() { return { root: {}, content: {}, overflowWidgetsDomNode: {} }; },
    scheduleAtNextAnimationFrame() {},
  };
  if (spec.includes('scrollableElement.js')) return {
    SmoothScrollableElement: class {},
    ScrollbarVisibility: { Auto: 0, Hidden: 1, Visible: 2 },
  };
  if (spec.includes('arrays.js')) return {
    compareBy: (fn) => (a, b) => fn(a) - fn(b), numberComparator: (a, b) => a - b,
  };
  if (spec.includes('arraysFind.js')) return {
    findFirstMax: (items, cmp) => items.reduce((best, x) => best === null || cmp(x, best) > 0 ? x : best, null),
  };
  if (spec.includes('async.js')) return {
    RunOnceScheduler: class {}, TimeoutTimer: class {},
  };
  if (spec.includes('errors.js')) return errorsStub;
  if (spec.includes('lifecycle.js')) return {
    Disposable: class { _register(x) { return x; } dispose() {} },
  };
  if (spec.includes('observable.js')) return {
    autorun() { return { dispose() {} }; },
    globalTransaction(fn) { fn({ name: 'tx' }); },
    observableFromEvent() { return obs('fromEvent'); },
    observableSignal() { return { trigger() {} }; },
    observableValue(owner, initial) { const o = obs('observableValue'); o._v = initial; return o; },
  };
  if (spec.includes('scrollable.js')) return {
    Scrollable: class {}, ScrollbarVisibility: { Auto: 0, Hidden: 1, Visible: 2 },
  };
  if (spec.includes('offsetRange.js')) return offsetRangeStub;
  if (spec.includes('diffEditor/utils.js')) return { ObservableElementSizeObserver: class {} };
  if (spec.includes('compressedVirtualizedScrollLayout.js')) return layout;
  throw new Error('view unexpected import: ' + spec);
}, '\nexports.__arrayEquals = arrayEquals;\n');

const View = viewExports.CompressedVirtualizedScrollView;

// ---------------------------------------------------------------------------
// Case runner.
// ---------------------------------------------------------------------------
function makeView(spec) {
  reset();
  env.appliedScrollTop = spec.appliedScrollTop ?? 0;
  const view = Object.create(View.prototype);
  view._isUpdating = false;
  view._lastScrollTop = spec.lastScrollTop ?? 0;
  view._lastScrollDirection = spec.lastScrollDirection ?? undefined;
  view._clearScrollDirection = { schedule: () => env.journal.push(['schedule']) };
  view._previousItemHeights = spec.previousItemHeights ?? undefined;
  view._previousItemGap = spec.previousItemGap ?? 0;
  const items = Array.from({ length: spec.itemCount }, (_, i) => ({
    id: 'item' + i,
    render(range, scrollOffset, width, viewport, ctx) {
      env.journal.push(['render', this.id, range.start, range.endExclusive,
        scrollOffset, width, viewport.start, viewport.endExclusive]);
    },
    hide() { env.journal.push(['hide', this.id]); },
  }));
  view._previousItems = spec.previousItemsSame === false ? items.slice().reverse() : items;
  if (spec.pendingAnchor) {
    const pa = spec.pendingAnchor;
    view._pendingAnchor = {
      position: { revision: pa.revision ?? 0, offset: pa.offset },
      viewportOffset: pa.viewportOffset,
      item: pa.itemIndex === undefined ? undefined : items[pa.itemIndex],
      getItemOffset: pa.getOffset === undefined ? undefined : () => pa.getOffset,
    };
  } else {
    view._pendingAnchor = undefined;
  }
  view._revision = spec.revision ?? 0;
  view._leadingScrollSlack = spec.leadingScrollSlack ?? 0;
  view._trailingScrollSlack = spec.trailingScrollSlack ?? 0;
  view._lastGeometryEdit = obs('geometryEdit');
  view._lastGeometryEdit._v = spec.geometryEdit ?? undefined;
  view._layout = obs('layout');
  view._layout._v = spec.layout ?? layout.computeCompressedVirtualizedScrollLayout({
    revision: view._revision, scrollTop: 0, viewportHeight: 0, itemGap: 0, itemHeights: [],
  });
  view._scrollDimensions = obs('scrollDimensions');
  view._itemAnchorEditSignal = { trigger: () => env.journal.push(['itemAnchorTrigger']) };
  view._scrollableElements = {
    root: { style: { set height(v) { env.journal.push(['style', 'root.height', v]); }, get height() { return ''; } } },
    content: {
      style: {
        set height(v) { env.journal.push(['style', 'content.height', v]); }, get height() { return ''; },
        set transform(v) { env.journal.push(['style', 'content.transform', v]); }, get transform() { return ''; },
      },
    },
  };
  view._scrollable = {
    setScrollDimensions(d, immediate) {
      env.journal.push(['setScrollDimensions', d.width, d.height, d.scrollWidth, d.scrollHeight, immediate]);
    },
    setScrollPositionNow(p) { env.journal.push(['setScrollPositionNow', p.scrollTop]); },
  };
  view._scrollableElement = {
    getScrollPosition: () => ({ scrollTop: env.appliedScrollTop, scrollLeft: 0 }),
  };
  return { view, items };
}

function snapshot(view) {
  return {
    revision: view._revision,
    leadingScrollSlack: view._leadingScrollSlack,
    trailingScrollSlack: view._trailingScrollSlack,
    lastScrollTop: view._lastScrollTop,
    lastScrollDirection: view._lastScrollDirection ?? null,
    previousItemGap: view._previousItemGap,
    previousItemHeights: view._previousItemHeights ?? null,
    pendingAnchor: view._pendingAnchor ? true : false,
    geometryEdit: normGeom(view._lastGeometryEdit.get()),
    layout: normLayout(view._layout.get()),
    scrollDimensions: view._scrollDimensions.get(),
  };
}

function runUpdate(spec) {
  const { view, items } = makeView(spec);
  const call = spec.call;
  let error = null;
  try {
    view._update(items, call.itemHeights, call.itemGap, call.width, call.height,
      call.scrollWidth, call.requestedScrollTop, { name: 'tx' });
  } catch (e) {
    error = e.name + ': ' + e.message;
  }
  return { journal: env.journal, state: snapshot(view), error };
}

function runArrayEquals(spec) {
  return { result: viewExports.__arrayEquals(spec.a, spec.b) };
}

function runSetLogical(spec) {
  reset();
  const view = Object.create(View.prototype);
  view._leadingScrollSlack = spec.leadingScrollSlack ?? 0;
  view._scrollableElement = {
    setScrollPosition: (p) => env.journal.push(['setScrollPosition', p.scrollTop, p.reuseAnimation]),
  };
  // setLogicalScrollPosition delegates to setScrollPosition, which uses _scrollableElement.
  view.setScrollPosition = function (position, smooth = false) {
    this._scrollableElement.setScrollPosition({ ...position, reuseAnimation: smooth });
  };
  view.setLogicalScrollPosition(spec.scrollTop, spec.smooth ?? false);
  return { journal: env.journal };
}

// ---------------------------------------------------------------------------
// Cases.
// ---------------------------------------------------------------------------
const CASES = [];
function add(name, run) { CASES.push([name, JSON.stringify(run())]); }

// 1. First update: no previous geometry -> plain layout + render.
add('initial', () => runUpdate({
  itemCount: 3,
  call: { itemHeights: [100, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 0 },
}));
// 2. Geometry grows: revision +1, viewportTop anchor, geometryEdit set.
add('geometry_grow', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: true, lastScrollTop: 0,
  call: { itemHeights: [150, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 0 },
}));
// 3. Geometry shrinks while scrolling up: viewportBottom anchor + itemEnd affinity.
add('geometry_shrink_scroll_up', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: true, lastScrollDirection: 'up', lastScrollTop: 40,
  call: { itemHeights: [60, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 40 },
}));
// 4. Pending logical anchor over a geometry change.
add('anchor_logical', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: true, lastScrollTop: 50,
  pendingAnchor: { revision: 0, offset: 120, viewportOffset: 20 },
  call: { itemHeights: [100, 150, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 50 },
}));
// 5. Pending item anchor with getItemOffset.
add('anchor_item', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: true, lastScrollTop: 30,
  pendingAnchor: { revision: 0, offset: 30, viewportOffset: 10, itemIndex: 0, getOffset: 15 },
  call: { itemHeights: [140, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 30 },
}));
// 6. Leading slack consumed on downward scroll (no geometry change).
add('consume_leading_slack', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: true, leadingScrollSlack: 20, lastScrollTop: 10,
  call: { itemHeights: [100, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 30 },
}));
// 7. Trailing slack recomputed on upward scroll (no geometry change).
add('trailing_slack_shrink', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: true, trailingScrollSlack: 30, lastScrollTop: 250,
  call: { itemHeights: [100, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 230 },
}));
// 8. Items changed but geometry stable -> itemsChanged branch, geometryEdit cleared.
add('items_changed', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: false, lastScrollTop: 20,
  call: { itemHeights: [100, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 20 },
}));
// 9. Gap change with stable items -> geometryChanged via itemGap.
add('gap_change', () => runUpdate({
  itemCount: 3, previousItemHeights: [100, 100, 100], previousItemGap: 10,
  previousItemsSame: true, lastScrollTop: 0,
  call: { itemHeights: [100, 100, 100], itemGap: 20, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 0 },
}));
// 10. Applied scroll top differs from computed -> layout recomputed at applied position.
add('applied_scroll_correction', () => runUpdate({
  itemCount: 3, appliedScrollTop: 60, lastScrollTop: 0,
  call: { itemHeights: [100, 100, 100], itemGap: 10, width: 80, height: 100, scrollWidth: 80, requestedScrollTop: 0 },
}));
// 11. arrayEquals direct cases.
add('arrayEquals', () => ({
  equal: runArrayEquals({ a: [100, 100, 100], b: [100, 100, 100] }).result,
  diff: runArrayEquals({ a: [100, 100], b: [100, 100, 100] }).result,
  value: runArrayEquals({ a: [1, 2, 3], b: [1, 9, 3] }).result,
}));
// 12. setLogicalScrollPosition adds leading slack.
add('setLogical', () => runSetLogical({ leadingScrollSlack: 25, scrollTop: 40, smooth: false }));

fs.writeFileSync(OUT, JSON.stringify({ batch: 792, source: 'editor/browser/widget/multiDiffEditor/compressedVirtualizedScrollView.ts', cases: CASES }, null, 2));
console.log(`wrote ${OUT} with ${CASES.length} cases`);
