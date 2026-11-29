// Truth harness for batch766: base/browser/ui/table/tableWidget.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake DOM / splitview / list / hover / event / lifecycle modules. Every case
// starts from a fresh `env`, so no fake state leaks between cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const SRC = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/base/browser/ui/table/tableWidget.ts';
const OUT = path.join(__dirname, 'batch766_truth.json');

function transpile(file) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
    },
  }).outputText;
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', code)((id) => {
    if (id.endsWith('table.css')) return {};
    if (id.endsWith('/dom.js')) return Dom;
    if (id.endsWith('/domStylesheets.js')) return { createStyleSheet };
    if (id.endsWith('hover/hoverDelegate2.js')) {
      return { getBaseLayerHoverDelegate };
    }
    if (id.endsWith('hover/hoverDelegateFactory.js')) {
      return { getDefaultHoverDelegate };
    }
    if (id.endsWith('list/listWidget.js')) {
      return { List, unthemedListStyles };
    }
    if (id.endsWith('splitview/splitview.js')) {
      return { SplitView, Orientation };
    }
    if (id.endsWith('common/event.js')) return { Emitter, Event };
    if (id.endsWith('common/lifecycle.js')) {
      return { Disposable, DisposableStore };
    }
    if (id.endsWith('common/scrollable.js')) {
      return { ScrollbarVisibility, ScrollEvent: class ScrollEvent {} };
    }
    return {};
  }, mod, mod.exports);
  return mod.exports;
}

// ---------------------------------------------------------------------------
// Resettable fake environment.
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = {
    nextElement: 1,
    elements: [],
    dollar: [],
    appends: [],
    clearNodes: [],
    contentSizes: [],
    styleSheetCreates: [],
    viewSizes: [80, 120, 60],
    splits: [],
    splitCalls: [],
    lists: [],
    listCalls: [],
    listEvents: [],
    emitters: [],
    emitterFires: [],
    eventRegistrations: [],
    registers: [],
    disposals: [],
    hovers: [],
    rendererCalls: [],
    projectCalls: [],
    sashListeners: [],
    renderer: null,
    table: null,
    contentHeight: 240,
    contentWidth: 800,
    headerRowHeight: 32,
    listState: {
      elements: ['r0', 'r1', 'r2'],
      indexOf: 1,
      scrollTop: 7,
      scrollLeft: 4,
      scrollHeight: 200,
      renderHeight: 90,
      relativeTop: 0.25,
      anchor: 1,
      selection: [0, 2],
      focus: [1],
      focusedElements: ['r1'],
    },
  };
}

function label(v) {
  if (v === null || v === undefined) return null;
  if (typeof v === 'number') {
    return Number.isFinite(v) ? v : (v > 0 ? 'Infinity' : '-Infinity');
  }
  if (typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (Array.isArray(v)) return v.map(label);
  if (typeof v === 'object') {
    if (typeof v.name === 'string') return v.name;
    if (v.column && typeof v.column.label === 'string') {
      return 'columnHeader:' + v.column.label;
    }
    if (typeof v.id === 'string' && typeof v.selector === 'string') return v.id;
    return 'object';
  }
  return String(v);
}

// Recursive JSON normalizer.
function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number') {
    return Number.isFinite(v) ? v : (v > 0 ? 'Infinity' : '-Infinity');
  }
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k]);
    return out;
  }
  return v;
}

function sortedMap(m) {
  const out = {};
  for (const k of Object.keys(m).sort()) out[k] = label(m[k]);
  return out;
}

// ---------------------------------------------------------------------------
// Fake DOM.
// ---------------------------------------------------------------------------
function makeElement(selector, kind) {
  const el = {
    id: 'e' + env.nextElement++,
    kind,
    selector,
    attrs: {},
    style: {},
    textContent: '',
    children: [],
    parent: null,
    removed: false,
    appendChild(child) {
      this.children.push(child.id);
      child.parent = this.id;
    },
    setAttribute(k, v) { this.attrs[k] = String(v); },
  };
  env.elements.push(el);
  return el;
}

const Dom = {
  $(selector, attrs, text) {
    const el = makeElement(selector, 'dollar');
    env.dollar.push([selector, attrs ? sortedMap(attrs) : null,
      text === undefined ? null : label(text)]);
    if (attrs) {
      for (const k of Object.keys(attrs).sort()) el.attrs[k] = String(attrs[k]);
    }
    if (text !== undefined) el.textContent = String(text);
    return el;
  },
  append(parent, child) {
    env.appends.push([parent.id, child.id]);
    parent.appendChild(child);
    return child;
  },
  clearNode(node) {
    env.clearNodes.push([node.id]);
    for (const id of node.children) {
      const child = env.elements.find((e) => e.id === id);
      if (child) child.parent = null;
    }
    node.children.length = 0;
    node.textContent = '';
  },
  getContentHeight(node) {
    const result = env.contentHeight;
    env.contentSizes.push(['height', node.id, result]);
    return result;
  },
  getContentWidth(node) {
    const result = env.contentWidth;
    env.contentSizes.push(['width', node.id, result]);
    return result;
  },
};

function createStyleSheet(node) {
  const el = makeElement('style', 'styleSheet');
  el.id = 'style' + (env.nextElement++);
  env.styleSheetCreates.push([node.id, el.id]);
  Dom.append(node, el);
  return el;
}

function elementSnapshot() {
  return env.elements.map((e) => ({
    id: e.id,
    kind: e.kind,
    selector: e.selector,
    attrs: sortedMap(e.attrs),
    style: sortedMap(e.style),
    textContent: e.textContent,
    children: e.children.slice(),
    parent: e.parent,
  }));
}

// ---------------------------------------------------------------------------
// Fake event / lifecycle.
// ---------------------------------------------------------------------------
class Emitter {
  constructor() {
    this.label = 'emitter' + (env.emitters.length + 1);
    env.emitters.push(this);
    this.listeners = [];
    const self = this;
    this.event = (listener) => {
      env.eventRegistrations.push([self.label, self.listeners.length]);
      self.listeners.push(listener);
      return {
        name: 'listener:' + self.label,
        dispose() { env.disposals.push('listener:' + self.label); },
      };
    };
  }
  fire(value) {
    env.emitterFires.push([this.label, label(value)]);
    for (const l of this.listeners.slice()) l(value);
  }
  dispose() { env.disposals.push(this.label); }
}

const Event = {
  None: () => ({ name: 'Event.None.disposable', dispose() {} }),
  any: (...events) => (listener, thisArgs, disposables) => {
    const ds = events.map((e) => e(listener));
    const d = {
      name: 'combinedDisposable',
      dispose() { for (const x of ds) x.dispose(); },
    };
    if (disposables && disposables.add) disposables.add(d);
    return d;
  },
};

class DisposableStore {
  constructor() { this.items = []; this._disposed = false; }
  add(x) {
    if (!x || x === Disposable.None) return x;
    env.registers.push(label(x));
    this.items.push(x);
    if (this._disposed && typeof x.dispose === 'function') x.dispose();
    return x;
  }
  dispose() {
    if (this._disposed) return;
    this._disposed = true;
    for (const x of this.items) {
      if (x && typeof x.dispose === 'function') x.dispose();
    }
    this.items.length = 0;
  }
}

class Disposable {
  constructor() { this._store = new DisposableStore(); }
  _register(x) { return this._store.add(x); }
  dispose() {
    env.disposals.push(label(this));
    this._store.dispose();
  }
}
Disposable.None = { name: 'Disposable.None', dispose() {} };

// ---------------------------------------------------------------------------
// Fake hover / splitview / list / cell renderer / column / delegate.
// ---------------------------------------------------------------------------
const baseLayerHoverDelegate = {
  name: 'baseLayerHoverDelegate',
  setupManagedHover(delegate, element, tooltip) {
    env.hovers.push([label(delegate), element.id, label(tooltip)]);
    return {
      name: 'managedHoverDisposable',
      dispose() { env.disposals.push('managedHoverDisposable'); },
    };
  },
};
function getBaseLayerHoverDelegate() { return baseLayerHoverDelegate; }
function getDefaultHoverDelegate(placement) {
  return { name: 'hoverDelegate:' + placement };
}

const Orientation = { VERTICAL: 0, HORIZONTAL: 1 };
const ScrollbarVisibility = { Auto: 1, Hidden: 2, Visible: 3 };
const unthemedListStyles = { name: 'unthemedListStyles' };

function SplitView(container, options) {
  const el = makeElement('.monaco-split-view2', 'splitViewElement');
  Dom.append(container, el);
  env.splits.push([
    label(options.orientation),
    label(options.scrollbarVisibility),
    label(options.getSashOrthogonalSize()),
    label(options.descriptor.size),
    options.descriptor.views.map((v) => label(v.size)),
    options.descriptor.views.map((v) => label(v.view)),
  ]);
  return {
    name: 'splitView',
    el,
    getViewSize(index) {
      const size = env.viewSizes[index] === undefined ? 0 : env.viewSizes[index];
      env.splitCalls.push(['getViewSize', label(index), label(size)]);
      return size;
    },
    layout(width) { env.splitCalls.push(['layout', label(width)]); },
    resizeView(index, size) {
      env.splitCalls.push(['resizeView', label(index), label(size)]);
    },
    onDidSashReset(listener, thisArgs, disposables) {
      env.splitCalls.push(['onDidSashReset']);
      env.sashListeners.push(listener);
      const d = {
        name: 'sashResetDisposable',
        dispose() { env.disposals.push('sashResetDisposable'); },
      };
      if (disposables && disposables.add) disposables.add(d);
      return d;
    },
    dispose() { env.disposals.push('splitView'); },
  };
}

function makeListEvent(name) {
  const fn = () => {
    env.listEvents.push([name]);
    return { name: 'listEventDisposable:' + name, dispose() {} };
  };
  Object.defineProperty(fn, 'name', { value: name });
  return fn;
}

function List(user, container, virtualDelegate, renderers, options) {
  env.renderer = renderers[0];
  const el = makeElement('.monaco-list', 'listElement');
  Dom.append(container, el);
  env.lists.push([
    label(user),
    label(container.id),
    label(virtualDelegate.getHeight('row0')),
    label(virtualDelegate.getTemplateId('row0')),
    renderers.map((r) => r.templateId),
    options ? label(options) : null,
  ]);
  const s = env.listState;
  const call = (method, args) =>
    env.listCalls.push([method, ...args.map(label)]);
  const list = {
    name: 'list',
    get onDidChangeFocus() { return makeListEvent('onDidChangeFocus'); },
    get onDidChangeSelection() { return makeListEvent('onDidChangeSelection'); },
    get onDidScroll() { return makeListEvent('onDidScroll'); },
    get onMouseClick() { return makeListEvent('onMouseClick'); },
    get onMouseDblClick() { return makeListEvent('onMouseDblClick'); },
    get onMouseMiddleClick() { return makeListEvent('onMouseMiddleClick'); },
    get onPointer() { return makeListEvent('onPointer'); },
    get onMouseUp() { return makeListEvent('onMouseUp'); },
    get onMouseDown() { return makeListEvent('onMouseDown'); },
    get onMouseOver() { return makeListEvent('onMouseOver'); },
    get onMouseMove() { return makeListEvent('onMouseMove'); },
    get onMouseOut() { return makeListEvent('onMouseOut'); },
    get onTouchStart() { return makeListEvent('onTouchStart'); },
    get onTap() { return makeListEvent('onTap'); },
    get onContextMenu() { return makeListEvent('onContextMenu'); },
    get onDidFocus() { return makeListEvent('onDidFocus'); },
    get onDidBlur() { return makeListEvent('onDidBlur'); },
    get onDidDispose() { return makeListEvent('onDidDispose'); },
    get scrollTop() { call('getScrollTop', []); return s.scrollTop; },
    set scrollTop(v) { call('setScrollTop', [v]); s.scrollTop = v; },
    get scrollLeft() { call('getScrollLeft', []); return s.scrollLeft; },
    set scrollLeft(v) { call('setScrollLeft', [v]); s.scrollLeft = v; },
    get scrollHeight() { call('getScrollHeight', []); return s.scrollHeight; },
    get renderHeight() { call('getRenderHeight', []); return s.renderHeight; },
    updateOptions(options) { call('updateOptions', [options]); },
    splice(start, deleteCount, elements) {
      call('splice', [start, deleteCount, elements]);
      s.elements.splice(start, deleteCount, ...elements);
    },
    rerender() { call('rerender', []); },
    element(index) { call('element', [index]); return s.elements[index]; },
    indexOf(element) { call('indexOf', [element]); return s.indexOf; },
    get length() { call('getLength', []); return s.elements.length; },
    getHTMLElement() { call('getHTMLElement', []); return el; },
    layout(height, width) { call('layout', [height, width]); },
    triggerTypeNavigation() { call('triggerTypeNavigation', []); },
    style(styles) { call('style', [styles]); },
    domFocus() { call('domFocus', []); },
    setAnchor(index) { call('setAnchor', [index]); s.anchor = index; },
    getAnchor() { call('getAnchor', []); return s.anchor; },
    getSelectedElements() { call('getSelectedElements', []); return s.selection.map((i) => s.elements[i]); },
    setSelection(indexes, browserEvent) { call('setSelection', [indexes, browserEvent]); s.selection = indexes.slice(); },
    getSelection() { call('getSelection', []); return s.selection.slice(); },
    setFocus(indexes, browserEvent) { call('setFocus', [indexes, browserEvent]); s.focus = indexes.slice(); },
    focusNext(n, loop, browserEvent) { call('focusNext', [n, loop, browserEvent]); },
    focusPrevious(n, loop, browserEvent) { call('focusPrevious', [n, loop, browserEvent]); },
    focusNextPage(browserEvent) { call('focusNextPage', [browserEvent]); return Promise.resolve(); },
    focusPreviousPage(browserEvent) { call('focusPreviousPage', [browserEvent]); return Promise.resolve(); },
    focusFirst(browserEvent) { call('focusFirst', [browserEvent]); },
    focusLast(browserEvent) { call('focusLast', [browserEvent]); },
    getFocus() { call('getFocus', []); return s.focus.slice(); },
    getFocusedElements() { call('getFocusedElements', []); return s.focusedElements.slice(); },
    getRelativeTop(index) { call('getRelativeTop', [index]); return s.relativeTop; },
    reveal(index, relativeTop) { call('reveal', [index, relativeTop]); },
    dispose() { env.disposals.push('list'); },
  };
  return list;
}

function makeCellRenderer(templateId, options = {}) {
  const r = {
    templateId,
    renderTemplate(container) {
      env.rendererCalls.push([templateId, 'renderTemplate', label(container)]);
      return 'data:' + templateId + ':' + container.id;
    },
    renderElement(cell, index, data, details) {
      env.rendererCalls.push([templateId, 'renderElement', label(cell),
        label(index), label(data), label(details)]);
    },
    disposeTemplate(data) {
      env.rendererCalls.push([templateId, 'disposeTemplate', label(data)]);
    },
  };
  if (options.withDisposeElement) {
    r.disposeElement = (cell, index, data, details) => {
      env.rendererCalls.push([templateId, 'disposeElement', label(cell),
        label(index), label(data), label(details)]);
    };
  }
  return r;
}

function makeColumn(text, options = {}) {
  return {
    label: text,
    tooltip: options.tooltip,
    weight: options.weight === undefined ? 1 : options.weight,
    minimumWidth: options.minimumWidth,
    maximumWidth: options.maximumWidth,
    onDidChangeWidthConstraints: options.onDidChangeWidthConstraints,
    templateId: options.templateId === undefined ? 'cell' : options.templateId,
    project(row) {
      env.projectCalls.push([text, row]);
      return 'cell:' + text + ':' + row;
    },
  };
}

function makeDelegate(headerRowHeight) {
  return {
    headerRowHeight,
    getHeight() { return 20; },
    getTemplateId() { return 'row'; },
  };
}

function setup(options = {}) {
  const columns = options.columns || [
    makeColumn('Name'),
    makeColumn('Value', { weight: 2, tooltip: 'Value tip' }),
  ];
  const renderers = options.renderers || [
    makeCellRenderer('cell', { withDisposeElement: true }),
  ];
  const container = makeElement('container', 'container');
  const Table = loadTable();
  const table = new Table(
    options.user || 'user',
    container,
    options.delegate || makeDelegate(options.headerRowHeight === undefined ? 32 : options.headerRowHeight),
    columns,
    renderers,
    options.listOptions,
  );
  env.table = table;
  return { table, container, columns, renderers };
}

let TableClass;
function loadTable() {
  if (!TableClass) TableClass = transpile(SRC).Table;
  return TableClass;
}

// ---------------------------------------------------------------------------
// Snapshot.
// ---------------------------------------------------------------------------
function envSnapshot() {
  return {
    dollar: env.dollar,
    appends: env.appends,
    clearNodes: env.clearNodes,
    contentSizes: env.contentSizes,
    styleSheetCreates: env.styleSheetCreates,
    elements: elementSnapshot(),
    splits: env.splits,
    splitCalls: env.splitCalls,
    lists: env.lists,
    listCalls: env.listCalls,
    listEvents: env.listEvents,
    emitterFires: env.emitterFires,
    eventRegistrations: env.eventRegistrations,
    registers: env.registers,
    disposals: env.disposals,
    hovers: env.hovers,
    rendererCalls: env.rendererCalls,
    projectCalls: env.projectCalls,
    sashListenerCount: env.sashListeners.length,
  };
}

function snapshot(table, extra = {}) {
  const state = {
    domId: table.domId,
    cachedWidth: table.cachedWidth,
    cachedHeight: table.cachedHeight,
    columnLabels: table.getColumnLabels(),
    length: table.length,
    domNodeId: table.domNode.id,
    htmlElementId: table.getHTMLElement().id,
    scrollTop: table.scrollTop,
    scrollLeft: table.scrollLeft,
    scrollHeight: table.scrollHeight,
    renderHeight: table.renderHeight,
    ...extra,
  };
  return { state, env: envSnapshot() };
}

const truth = { cases: [] };
function add(name, value) {
  truth.cases.push([name, { asserts: [['json', JSON.stringify(norm(value))]] }]);
}
async function run(name, fn) {
  reset();
  add(name, await fn());
}

(async () => {
  await run('constructMinimal', () => {
    const { table } = setup({
      columns: [makeColumn('A'), makeColumn('B')],
      renderers: [makeCellRenderer('cell')],
    });
    return snapshot(table);
  });

  await run('constructWithTooltipAndConstraints', () => {
    let constraintRegistrations = 0;
    const withConstraints = (label) => {
      const fn = () => ({ name: 'constraintDisposable:' + label, dispose() {} });
      Object.defineProperty(fn, 'name', { value: 'onDidChangeWidthConstraints:' + label });
      return fn;
    };
    const columns = [
      makeColumn('First', {
        weight: 3,
        tooltip: 'First tip',
        minimumWidth: 40,
        maximumWidth: 300,
        onDidChangeWidthConstraints: withConstraints('first'),
      }),
      makeColumn('Second', { weight: 1 }),
    ];
    const { table } = setup({ columns, listOptions: { name: 'opts' } });
    constraintRegistrations++;
    return snapshot(table, { constraintRegistrations });
  });

  await run('missingRendererThrows', () => {
    const columns = [makeColumn('A', { templateId: 'missing' })];
    let error = null;
    try {
      setup({ columns, renderers: [makeCellRenderer('cell')] });
    } catch (e) {
      error = e.message;
    }
    return { state: null, env: envSnapshot(), error };
  });

  await run('renderTemplateAndRenderElement', () => {
    const { table } = setup();
    const container = makeElement('renderContainer', 'container');
    const t1 = env.renderer.renderTemplate(container);
    const t2 = env.renderer.renderTemplate(container);
    env.renderer.renderElement('rowA', 0, t1);
    env.renderer.renderElement('rowB', 1, t2);
    return snapshot(table, {
      template1: {
        container: t1.container.id,
        cells: t1.cellContainers.map((c) => c.id),
        widths: t1.cellContainers.map((c) => c.style.width),
        data: t1.cellTemplateData,
      },
      template2: {
        container: t2.container.id,
        cells: t2.cellContainers.map((c) => c.id),
        widths: t2.cellContainers.map((c) => c.style.width),
      },
    });
  });

  await run('renderElementWithDetails', () => {
    const { table } = setup();
    const t = env.renderer.renderTemplate(makeElement('renderContainer', 'container'));
    const details = { height: 20, onScroll: true };
    env.renderer.renderElement('rowZ', 2, t, details);
    return snapshot(table, { detailsHeight: details.height, detailsOnScroll: details.onScroll });
  });

  await run('disposeElementPresent', () => {
    const { table } = setup();
    const t = env.renderer.renderTemplate(makeElement('renderContainer', 'container'));
    env.renderer.disposeElement('rowC', 1, t, { height: 21 });
    return snapshot(table, { templateCells: t.cellContainers.map((c) => c.id) });
  });

  await run('disposeElementAbsent', () => {
    const { table } = setup({
      renderers: [makeCellRenderer('cell', { withDisposeElement: false })],
    });
    const t = env.renderer.renderTemplate(makeElement('renderContainer', 'container'));
    env.renderer.disposeElement('rowD', 0, t);
    return snapshot(table, { templateCells: t.cellContainers.map((c) => c.id) });
  });

  await run('disposeTemplateAndLayoutColumn', () => {
    const { table } = setup();
    const container = makeElement('renderContainer', 'container');
    const t = env.renderer.renderTemplate(container);
    env.renderer.disposeTemplate(t);
    env.renderer.layoutColumn(0, 99);
    return snapshot(table, {
      containerChildren: container.children.slice(),
      templateContainer: t.container.id,
    });
  });

  await run('layoutColumnUpdatesRenderedTemplates', () => {
    const { table } = setup();
    const container = makeElement('renderContainer', 'container');
    const t1 = env.renderer.renderTemplate(container);
    const t2 = env.renderer.renderTemplate(container);
    env.renderer.layoutColumn(1, 88);
    return snapshot(table, {
      widths1: t1.cellContainers.map((c) => c.style.width),
      widths2: t2.cellContainers.map((c) => c.style.width),
    });
  });

  await run('layoutExplicit', () => {
    const { table } = setup();
    table.layout(300, 700);
    return snapshot(table, {
      listElementHeight: env.elements.find((e) => e.kind === 'listElement').style.height,
    });
  });

  await run('layoutFromDom', () => {
    const { table } = setup();
    table.layout();
    return snapshot(table, {
      listElementHeight: env.elements.find((e) => e.kind === 'listElement').style.height,
    });
  });

  await run('resizeColumn', () => {
    const { table } = setup();
    table.layout(300, 800);
    table.resizeColumn(1, 25);
    return snapshot(table);
  });

  await run('sashReset', () => {
    const { table } = setup();
    table.layout(300, 600);
    env.sashListeners[0](1);
    return snapshot(table);
  });

  await run('styleCustom', () => {
    const { table } = setup();
    table.style({ name: 'customStyles' });
    return snapshot(table, {
      styleText: env.elements.find((e) => e.kind === 'styleSheet').textContent,
    });
  });

  await run('listMutationAndNavigation', () => {
    const { table } = setup();
    table.splice(1, 1, ['x', 'y']);
    table.rerender();
    const row = table.row(0);
    const index = table.indexOf('r1');
    table.scrollTop = 11;
    table.scrollLeft = 13;
    table.updateOptions({ name: 'updated' });
    table.triggerTypeNavigation();
    table.domFocus();
    return snapshot(table, { row, index, scrollTop: table.scrollTop, scrollLeft: table.scrollLeft });
  });

  await run('selectionFocusAndAnchor', () => {
    const { table } = setup();
    table.setAnchor(2);
    const anchor = table.getAnchor();
    const selected = table.getSelectedElements();
    table.setSelection([1, 2]);
    const selection = table.getSelection();
    table.setFocus([0]);
    table.focusNext(2, false);
    table.focusPrevious(1, true);
    table.focusFirst();
    table.focusLast();
    const focus = table.getFocus();
    const focused = table.getFocusedElements();
    return snapshot(table, { anchor, selected, selection, focus, focused });
  });

  await run('pagesRevealAndEvents', async () => {
    const { table } = setup();
    const eventNames = [
      'onDidChangeFocus', 'onDidChangeSelection', 'onDidScroll', 'onMouseClick',
      'onMouseDblClick', 'onMouseMiddleClick', 'onPointer', 'onMouseUp',
      'onMouseDown', 'onMouseOver', 'onMouseMove', 'onMouseOut', 'onTouchStart',
      'onTap', 'onContextMenu', 'onDidFocus', 'onDidBlur', 'onDidDispose',
    ];
    const registrations = [];
    for (const name of eventNames) {
      registrations.push([name, typeof table[name]]);
      table[name](() => {});
    }
    const page1 = await table.focusNextPage();
    const page2 = await table.focusPreviousPage();
    const relativeTop = table.getRelativeTop(1);
    table.reveal(2, 0.5);
    return snapshot(table, {
      registrations,
      pages: [page1 === undefined, page2 === undefined],
      relativeTop,
    });
  });

  await run('disposeTable', () => {
    const { table } = setup();
    table.dispose();
    return snapshot(table);
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
