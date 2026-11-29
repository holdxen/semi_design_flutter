// Truth harness for batch786: base/browser/ui/tree/compressedObjectTreeModel.ts.
// Loads the REAL TypeScript source (transpiled) with fakes for the tree /
// object-tree-model / arrays / iterate / event modules. Replays the compress &
// decompress pure functions and the CompressedObjectTreeModel scenarios from
// the official compressedObjectTreeModel.test.ts.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'base/browser/ui/tree/compressedObjectTreeModel.ts');
const OUT = path.join(__dirname, 'batch786_truth.json');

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

// Real-equivalent Iterable namespace.
const Iterable = {
  empty: () => [],
  from: (x) => x || [],
  map: (iter, fn) => Array.from(iter, (e, i) => fn(e, i)),
  concat: (...iterables) => [].concat(...iterables.map((x) => Array.from(x))),
  consume: (iter, atMost) => {
    const arr = Array.from(iter);
    if (atMost === undefined) return [arr, []];
    return [arr.slice(0, atMost), arr.slice(atMost)];
  },
  slice: (arr, from, to) => arr.slice(from, to),
};

function makeDeps(env) {
  const TreeVisibility = { Hidden: 0, Visible: 1, Recurse: 2 };
  class TreeError extends Error {}
  // Fake ObjectTreeModel: records getNode/setChildren calls, stores children.
  class ObjectTreeModel {
    constructor(user, options) {
      this.user = user;
      this.options = options;
      this.nodes = new Map();
      this.root = { element: null, children: [], depth: 0, visible: true, collapsed: false };
    }
    getNode(ref) {
      if (ref === null || ref === undefined) return this.root;
      env.journal.push(['getNode', norm(ref)]);
      const node = this.nodes.get(JSON.stringify(ref.elements || ref));
      return node || this.root;
    }
    getParentNodeLocation() { return null; }
    setChildren(nodeRef, children, options) {
      env.journal.push(['setChildren', nodeRef === null ? 'root' : norm(nodeRef), norm(children)]);
      const target = nodeRef === null ? this.root : this.nodes.get(JSON.stringify(nodeRef.elements || nodeRef)) || this.root;
      target.children = Array.from(children);
      for (const c of target.children) {
        if (c.element && c.element.elements) {
          this.nodes.set(JSON.stringify(c.element.elements), { element: c.element, children: c.children || [], depth: 1, visible: true, collapsed: !!c.collapsed });
          if (options && options.onDidCreateNode) {
            options.onDidCreateNode({ element: c.element, children: c.children || [] });
          }
        }
      }
    }
    getListIndex() { return -1; }
    getListRenderCount() { return 0; }
    isCollapsible() { return true; }
    setCollapsible() { return true; }
    isCollapsed() { return false; }
    setCollapsed() { return true; }
    expandTo() {}
    rerender() {}
    refilter() {}
    resort() {}
    getNodeLocation(node) { return node.element; }
    getFirstElementChild() { return null; }
    getLastElementAncestor() { return null; }
  }
  const Event = {
    None: () => () => ({ dispose() {} }),
    map: (event, fn) => event,
  };
  class WeakMapper {
    constructor(fn) { this.fn = fn; this.cache = new WeakMap(); }
    map(node) {
      if (!this.cache.has(node)) this.cache.set(node, this.fn(node));
      return this.cache.get(node);
    }
  }
  return {
    'list/list.js': { IIdentityProvider: {}, NotSelectableGroupIdType: {} },
    'indexTreeModel.js': {
      getVisibleState: (v) => typeof v === 'boolean' ? (v ? TreeVisibility.Visible : TreeVisibility.Hidden) : v,
      isFilterResult: (o) => !!o && o.visibility !== undefined,
    },
    'objectTreeModel.js': { ObjectTreeModel, IObjectTreeModel: {}, IObjectTreeModelOptions: {}, IObjectTreeModelSetChildrenOptions: {} },
    'tree.js': {
      TreeError, TreeVisibility, WeakMapper,
      ITreeNode: {}, ITreeModel: {}, ICollapseStateChangeEvent: {}, ITreeListSpliceData: {}, TreeFilterResult: {},
    },
    'common/arrays.js': { equals: (a, b) => Array.from(a).length === Array.from(b).length && Array.from(a).every((x, i) => x === Array.from(b)[i]) },
    'common/event.js': { Event },
    'common/iterator.js': { Iterable },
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

const truth = { source: 'compressedObjectTreeModel.ts', cases: [] };
function run(name, build) {
  const env = { journal: [] };
  const mod = loadModule(env);
  const value = build(mod, env);
  truth.cases.push([name, { journal: env.journal.slice(), result: JSON.parse(JSON.stringify(norm(value))) }]);
}

// Build a nested element spec from the official "deep compression" style.
function tree(elements, children) {
  return { element: elements, children };
}

// ---- Cases -----------------------------------------------------------------

// compress & decompress: small
run('compress_small', (mod) => {
  const input = { element: 1, children: [{ element: 2 }, { element: 3 }] };
  return mod.compress(input);
});
run('compress_no_compression', (mod) => {
  const input = { element: 1, children: [{ element: 2, children: [{ element: 4 }] }, { element: 3 }] };
  return mod.compress(input);
});
run('compress_deep', (mod) => {
  const input = { element: 1, children: [{ element: 2, children: [{ element: 3, children: [{ element: 4 }] }] }] };
  return mod.compress(input);
});
run('compress_incompressible', (mod) => {
  const input = { element: 1, children: [{ element: 2, incompressible: true, children: [{ element: 3 }] }] };
  return mod.compress(input);
});
run('decompress_deep', (mod) => {
  const input = { element: 1, children: [{ element: 2, children: [{ element: 3, children: [{ element: 4 }] }] }] };
  const compressed = mod.compress(input);
  return mod.decompress(compressed);
});

// CompressedObjectTreeModel: ctor / has / setChildren flat
run('model_ctor', (mod) => {
  const m = new mod.CompressedObjectTreeModel('test');
  return { size: m.size, enabled: m.isCompressionEnabled() };
});
run('model_flat', (mod) => {
  const m = new mod.CompressedObjectTreeModel('test');
  m.setChildren(null, [{ element: 1 }, { element: 2 }], {});
  return {
    has1: m.has(1),
    has2: m.has(2),
    has3: m.has(3),
    size: m.size,
  };
});
run('model_nested', (mod) => {
  const m = new mod.CompressedObjectTreeModel('test');
  m.setChildren(null, [{ element: 1, children: [{ element: 11 }, { element: 12 }] }], {});
  return {
    has1: m.has(1),
    has11: m.has(11),
    has12: m.has(12),
    size: m.size,
  };
});
run('model_disable_compression', (mod) => {
  const m = new mod.CompressedObjectTreeModel('test');
  m.setChildren(null, [{ element: 1, children: [{ element: 2 }] }], {});
  m.setCompressionEnabled(false);
  return { enabled: m.isCompressionEnabled(), size: m.size, has2: m.has(2) };
});

// CompressibleObjectTreeModel: wrapper delegations + elementMapper.
run('compressible_basic', (mod) => {
  const m = new mod.CompressibleObjectTreeModel('test');
  m.setChildren(null, [{ element: 1, children: [{ element: 2 }] }], {});
  return {
    has1: m.has(1),
    has2: m.has(2),
    enabled: m.isCompressionEnabled(),
  };
});
run('compressible_custom_mapper', (mod) => {
  const m = new mod.CompressibleObjectTreeModel('test', {
    elementMapper: (elements) => elements[0],
  });
  m.setChildren(null, [{ element: 'a', children: [{ element: 'b' }] }], {});
  return { hasA: m.has('a'), hasB: m.has('b') };
});

fs.writeFileSync(OUT, JSON.stringify(truth, null, 2) + '\n');
console.log('wrote', OUT, truth.cases.length, 'cases');
