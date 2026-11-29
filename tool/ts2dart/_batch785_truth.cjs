// Truth harness for batch785: base/browser/ui/tree/indexTreeModel.ts.
// Loads the REAL TypeScript source (transpiled) with fakes for the event /
// diff / async / arrays / iterate / tree helper modules, then replays the
// core scenarios from indexTreeModel.test.ts (both plain and smart splice).
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'base/browser/ui/tree/indexTreeModel.ts');
const OUT = path.join(__dirname, 'batch785_truth.json');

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

// toElements serializer, verbatim from the official test.
function toElements(node) {
  return node.children && node.children.length
    ? { e: node.element, children: node.children.map(toElements) }
    : node.element;
}
function visibleList(model) {
  const list = [];
  // Subscribe to rendered nodes and ask the model for its rendered list by
  // walking the tree of visible nodes in render order.
  function visit(node) {
    if (!node.visible) return;
    list.push({ element: node.element, collapsible: node.collapsible, collapsed: node.collapsed, renderNodeCount: node.renderNodeCount });
    if (!node.collapsed) node.children.forEach(visit);
  }
  model.getNode().children.forEach(visit);
  return list.map((n) => n.element);
}

// Standard LCS diff (returns Monaco-shaped change list). For the simple
// numeric sequences used by the official tests this matches Monaco's Myers.
function lcsDiff(original, modified) {
  const n = original.length, m = modified.length;
  const dp = Array.from({ length: n + 1 }, () => new Array(m + 1).fill(0));
  for (let i = n - 1; i >= 0; i--) {
    for (let j = m - 1; j >= 0; j--) {
      dp[i][j] = original[i] === modified[j]
        ? dp[i + 1][j + 1] + 1
        : Math.max(dp[i + 1][j], dp[i][j + 1]);
    }
  }
  const changes = [];
  let i = 0, j = 0, startO = 0, startM = 0, inChange = false;
  while (i < n && j < m) {
    if (original[i] === modified[j]) {
      if (inChange) {
        changes.push({ originalStart: startO, originalLength: i - startO, modifiedStart: startM, modifiedLength: j - startM });
        inChange = false;
      }
      i++; j++; startO = i; startM = j;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      if (!inChange) { startO = i; startM = j; inChange = true; }
      i++;
    } else {
      if (!inChange) { startO = i; startM = j; inChange = true; }
      j++;
    }
  }
  if (i < n || j < m) {
    changes.push({ originalStart: startO, originalLength: n - startO, modifiedStart: startM, modifiedLength: m - startM });
  } else if (inChange) {
    changes.push({ originalStart: startO, originalLength: i - startO, modifiedStart: startM, modifiedLength: j - startM });
  }
  return { quitEarly: false, changes };
}

function makeDeps(env) {
  class FakeEmitter {
    constructor() { this.listeners = []; }
    get event() {
      return (listener) => { this.listeners.push(listener); return { dispose() {} }; };
    }
    fire(v) { for (const l of this.listeners) l(v); }
    dispose() {}
  }
  class EventBufferer {
    constructor() { this.buffers = []; }
    wrapEvent(event) {
      return (listener, thisArgs, disposables) => event((...args) => {
        if (this.buffers.length) this.buffers[this.buffers.length - 1].push(() => listener(...args));
        else listener(...args);
      }, thisArgs, disposables);
    }
    bufferEvents(fn) {
      this.buffers.push([]);
      try { return fn(); } finally {
        const buffered = this.buffers.pop();
        for (const cb of buffered) cb();
      }
    }
  }
  class Delayer {
    constructor(delay) { this.delay = delay; }
    trigger(task) { this.task = task; return Promise.resolve(); }
    cancel() { this.task = null; }
  }
  function splice(array, start, deleteCount, newItems) {
    const idx = start < 0 ? Math.max(start + array.length, 0) : Math.min(start, array.length);
    const end = Math.min(idx + deleteCount, array.length);
    const result = array.slice(idx, end);
    array.splice(idx, end - idx, ...newItems);
    return result;
  }
  const Iterable = {
    empty: () => [],
    map: (iter, fn) => Array.from(iter, fn),
    slice: (arr, from, to) => arr.slice(from, to),
    from: (x) => x || [],
  };
  const TreeVisibility = { Hidden: 0, Visible: 1, Recurse: 2 };
  return {
    'common/event.js': { Emitter: FakeEmitter, EventBufferer, Event: { None: () => () => ({ dispose() {} }) } },
    'common/async.js': { Delayer, MicrotaskDelay: 0 },
    'common/arrays.js': { splice, tail: (a) => ({ last: a[a.length - 1], rest: a.slice(1) }) },
    'common/symbols.js': { MicrotaskDelay: 0 },
    'common/diff/diff.js': { LcsDiff: class { constructor(o, m) { this.o = o.getElements(); this.m = m.getElements(); } ComputeDiff() { const r = lcsDiff(this.o, this.m); return { quitEarly: r.quitEarly, changes: r.changes.map((c) => ({ originalStart: c.originalStart, originalLength: c.originalLength, modifiedStart: c.modifiedStart, modifiedLength: c.modifiedLength })) }; } } },
    'common/iterator.js': { Iterable },
    'ui/list/list.js': {},
    'tree.js': { TreeVisibility, TreeError: class extends Error {} },
  };
}

function loadModule(env) {
  const deps = makeDeps(env);
  const resolver = (id) => {
    if (id.endsWith('/tree.js') || id === './tree.js') return deps['tree.js'];
    for (const [k, v] of Object.entries(deps)) {
      if (id.endsWith(k)) return v;
    }
    return new Proxy({}, { get: () => () => {} });
  };
  const mod = { exports: {} };
  new Function('require', 'module', 'exports', transpile())(resolver, mod, mod.exports);
  return mod.exports;
}

const truth = { source: 'indexTreeModel.ts', cases: [] };
function run(name, build) {
  const env = {};
  const mod = loadModule(env);
  const value = build(mod, env);
  truth.cases.push([name, { journal: [], result: JSON.parse(JSON.stringify(norm(value))) }]);
}

// ---- Cases -----------------------------------------------------------------

run('ctor', (mod) => {
  const model = new mod.IndexTreeModel('test', -1);
  return { list: visibleList(model), tree: toElements(model.getNode()) };
});

run('insert', (mod) => {
  const model = new mod.IndexTreeModel('test', -1);
  model.splice([0], 0, [
    { element: 0 }, { element: 1 }, { element: 2 },
  ]);
  return { list: visibleList(model), tree: toElements(model.getNode()) };
});

run('insert_smart', (mod) => {
  const model = new mod.IndexTreeModel('test', -1);
  const opts = { getId: (n) => String(n) };
  model.splice([0], 0, [{ element: 0 }, { element: 1 }, { element: 2 }], opts);
  return { list: visibleList(model), tree: toElements(model.getNode()) };
});

run('deep_insert', (mod) => {
  const model = new mod.IndexTreeModel('test', -1);
  model.splice([0], 0, [{
    element: 0,
    children: [{ element: 1 }, { element: 2, children: [{ element: 3 }] }],
  }]);
  return { list: visibleList(model), tree: toElements(model.getNode()) };
});

run('delete', (mod) => {
  const model = new mod.IndexTreeModel('test', -1);
  model.splice([0], 0, [{ element: 0 }, { element: 1 }, { element: 2 }, { element: 3 }]);
  model.splice([1], 2);
  return { list: visibleList(model), tree: toElements(model.getNode()) };
});

run('collapse', (mod) => {
  const model = new mod.IndexTreeModel('test', -1);
  model.splice([0], 0, [{
    element: 0,
    children: [{ element: 1 }, { element: 2, children: [{ element: 3 }] }],
  }]);
  const before = visibleList(model);
  model.setCollapsed([0], true);
  const after = visibleList(model);
  return { before, after, tree: toElements(model.getNode()) };
});

run('expand', (mod) => {
  const model = new mod.IndexTreeModel('test', -1);
  model.splice([0], 0, [{
    element: 0,
    children: [{ element: 1, collapsed: true, children: [{ element: 2 }] }],
  }]);
  const before = visibleList(model);
  model.setCollapsed([0, 0], false);
  const after = visibleList(model);
  return { before, after, tree: toElements(model.getNode()) };
});

run('simple_filter', (mod) => {
  const model = new mod.IndexTreeModel('test', -1, {
    filter: { filter: (el) => el % 2 === 0 },
  });
  model.splice([0], 0, [
    { element: 0 }, { element: 1 }, { element: 2 }, { element: 3 }, { element: 4 },
  ]);
  return { list: visibleList(model), tree: toElements(model.getNode()) };
});

fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
