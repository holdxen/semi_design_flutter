// Truth harness for batch771:
// base/browser/ui/tree/objectTree.ts (326 lines, @bfbf12b).
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake DOM / tree / model / renderer / service modules. Internal (non-exported)
// declarations are exposed through `exports.__test` for exercise only; no
// algorithm is changed. Every case starts from a fresh `env`, so no fake state
// leaks between cases. The recorded JSON is replayed verbatim by
// test/monaco_batch771_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'base/browser/ui/tree/objectTree.ts');
const OUT = path.join(__dirname, 'batch771_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020,
      experimentalDecorators: true,
    },
  }).outputText + '\n'
    + 'exports.__test = {\n'
    + '  CompressibleRenderer: typeof CompressibleRenderer !== "undefined" ? CompressibleRenderer : undefined,\n'
    + '  CompressibleStickyScrollDelegate: typeof CompressibleStickyScrollDelegate !== "undefined" ? CompressibleStickyScrollDelegate : undefined,\n'
    + '  asObjectTreeOptions: typeof asObjectTreeOptions !== "undefined" ? asObjectTreeOptions : undefined,\n'
    + '};\n';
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
    counter: 0,
    listIndex: {},
    renderCount: {},
    has: {},
    compressed: {},
    compressionEnabled: true,
    lastBase: null,
  };
}

function nextId(prefix) {
  env.counter++;
  return prefix + ':' + env.counter;
}

function keys(o) {
  return o ? Object.keys(o).sort() : null;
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
    for (const k of Object.keys(v).sort()) out[k] = norm(v[k]);
    return out;
  }
  return String(v);
}

function desc(x) {
  if (x === null || x === undefined) return null;
  if (typeof x === 'string' || typeof x === 'number' || typeof x === 'boolean') return x;
  if (Array.isArray(x)) return x.map(desc);
  if (typeof x === 'object') {
    if (typeof x.id === 'string') return x.id;
    const out = {};
    for (const k of Object.keys(x).sort()) out[k] = desc(x[k]);
    return out;
  }
  return String(x);
}

function descNode(node) {
  if (!node) return null;
  return typeof node.id === 'string' ? node.id : desc(node);
}

function descTemplate(t) {
  if (!t) return null;
  return {
    compressedTreeNode: t.compressedTreeNode ? descNode(t.compressedTreeNode) : null,
    data: desc(t.data),
  };
}

function descSticky(s, delegate) {
  if (!s) return null;
  const cn = delegate.getCompressedNode(s.node);
  return {
    node: descNode(s.node),
    startIndex: s.startIndex,
    endIndex: s.endIndex,
    position: s.position,
    height: s.height,
    sourceNodeEnd: s.sourceNodeEnd,
    sourceNodePartiallyVisible: s.sourceNodePartiallyVisible,
    hasExplicitHeight: s.hasExplicitHeight,
    compressed: cn ? {
      id: cn.id,
      elements: cn.element ? cn.element.elements.map(desc) : [],
      incompressible: cn.element ? cn.element.incompressible : null,
    } : null,
  };
}

// ---------------------------------------------------------------------------
// Fake modules.
// ---------------------------------------------------------------------------

/** Legacy @memoize decorator: caches the getter result (1:1 semantics). */
function memoize(target, key, descriptor) {
  const getter = descriptor.get;
  let cached = false;
  let value;
  descriptor.get = function () {
    if (!cached) {
      value = getter.call(this);
      cached = true;
    }
    return value;
  };
  return descriptor;
}

const Iterable = { empty: () => [] };

class FakeView {
  rerender() { env.journal.push(['viewRerender']); }
  updateElementHeight(index, height) {
    env.journal.push(['viewUpdateHeight', index, height]);
  }
}

class FakeAbstractTree {
  constructor(user, container, delegate, renderers, options) {
    env.lastBase = this;
    env.journal.push(['abstractCtor', user, desc(container), keys(options)]);
    this.user = user;
    this.container = container;
    this.delegate = delegate;
    this.renderers = renderers;
    this.options = options;
    // Real AbstractTree calls this.createModel(user, options) from its ctor;
    // `this` is the ObjectTree/CompressibleObjectTree subclass instance.
    this.model = this.createModel(user, options);
    this.view = new FakeView();
  }

  updateOptions(optionsUpdate) {
    env.journal.push(['abstractUpdateOptions', keys(optionsUpdate)]);
  }
}

class FakeObjectTreeModel {
  constructor(user, options) {
    this.id = nextId('objModel');
    env.journal.push(['objectModelCtor', user, keys(options)]);
    this.onDidChangeCollapseState = { id: 'collapseEvent' };
  }

  setChildren(element, children, options) {
    env.journal.push([
      'modelSetChildren', desc(element), Array.from(children || []).map(desc), keys(options),
    ]);
  }

  rerender(element) { env.journal.push(['modelRerender', desc(element)]); }

  getListIndex(element) {
    const key = String(desc(element));
    env.journal.push(['modelGetListIndex', key]);
    return Object.prototype.hasOwnProperty.call(env.listIndex, key) ? env.listIndex[key] : -1;
  }

  getListRenderCount(element) {
    const key = String(desc(element));
    env.journal.push(['modelGetListRenderCount', key]);
    return Object.prototype.hasOwnProperty.call(env.renderCount, key) ? env.renderCount[key] : 0;
  }

  resort(element, recursive) {
    env.journal.push(['modelResort', desc(element), recursive]);
  }

  has(element) {
    const key = String(desc(element));
    const result = env.has[key] === true;
    env.journal.push(['modelHas', key, result]);
    return result;
  }
}

class FakeCompressibleObjectTreeModel extends FakeObjectTreeModel {
  constructor(user, options) {
    super(user, options);
    env.journal.push(['compressibleModelCtor', user]);
  }

  setCompressionEnabled(value) {
    env.journal.push(['setCompressionEnabled', value]);
  }

  isCompressionEnabled() {
    env.journal.push(['isCompressionEnabled', env.compressionEnabled]);
    return env.compressionEnabled;
  }

  getCompressedTreeNode(element = null) {
    const key = String(desc(element));
    env.journal.push(['getCompressedTreeNode', key]);
    return Object.prototype.hasOwnProperty.call(env.compressed, key)
      ? env.compressed[key] : null;
  }
}

function loadModule() {
  const deps = [
    ['./abstractTree.js', { AbstractTree: FakeAbstractTree }],
    ['./compressedObjectTreeModel.js', {
      CompressibleObjectTreeModel: FakeCompressibleObjectTreeModel,
    }],
    ['./objectTreeModel.js', { ObjectTreeModel: FakeObjectTreeModel }],
    ['../../../common/decorators.js', { memoize }],
    ['../../../common/iterator.js', { Iterable }],
  ];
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
function makeWrappedRenderer(opts = {}) {
  const id = nextId('renderer');
  const r = {
    id,
    templateId: opts.templateId || ('tpl:' + id),
    renderTemplate(container) {
      env.journal.push(['wrappedRenderTemplate', desc(container)]);
      return 'data:' + nextId('data');
    },
    renderElement(node, index, data, details) {
      env.journal.push(['wrappedRenderElement', descNode(node), index, desc(data)]);
    },
    disposeElement(node, index, data, details) {
      env.journal.push(['wrappedDisposeElement', descNode(node), index, desc(data)]);
    },
    disposeTemplate(data) {
      env.journal.push(['wrappedDisposeTemplate', desc(data)]);
    },
  };
  if (opts.twistie !== undefined) {
    r.renderTwistie = (element, domNode) => {
      env.journal.push(['wrappedRenderTwistie', desc(element), desc(domNode)]);
      return opts.twistie;
    };
  }
  if (opts.compressed) {
    r.renderCompressedElements = (node, index, data, details) => {
      env.journal.push(['wrappedRenderCompressed', descNode(node), index, desc(data)]);
    };
  }
  if (opts.disposeCompressed) {
    r.disposeCompressedElements = (node, index, data, details) => {
      env.journal.push(['wrappedDisposeCompressed', descNode(node), index, desc(data)]);
    };
  }
  if (opts.twistieEvent) {
    r.onDidChangeTwistieState = { id: 'twistieEvent' };
  }
  return r;
}

function makeRenderer(mod, wrapped, opts = {}) {
  const providerFactory = () => {
    env.journal.push(['providerFn']);
    return {
      getCompressedTreeNode(location) {
        env.journal.push(['providerGetCompressedTreeNode', desc(location)]);
        const key = String(desc(location));
        return Object.prototype.hasOwnProperty.call(env.compressed, key)
          ? env.compressed[key]
          : { id: 'cnode:none', element: { elements: [] } };
      },
    };
  };
  const sticky = {
    getCompressedNode(node) {
      env.journal.push(['stickyGetCompressedNode', descNode(node)]);
      return opts.sticky || undefined;
    },
  };
  return new mod.__test.CompressibleRenderer(providerFactory, sticky, wrapped);
}

function makeCompressedNode(id, elements, incompressible = false) {
  return { id, element: { elements, incompressible } };
}

function makeStickyNode(id, opts = {}) {
  return {
    id,
    node: {
      id: 'node:' + id,
      element: opts.element === undefined ? id : opts.element,
    },
    startIndex: opts.startIndex === undefined ? 0 : opts.startIndex,
    endIndex: opts.endIndex === undefined ? 1 : opts.endIndex,
    position: opts.position === undefined ? 0 : opts.position,
    height: opts.height === undefined ? 10 : opts.height,
    sourceNodeEnd: opts.sourceNodeEnd === true,
    sourceNodePartiallyVisible: opts.sourceNodePartiallyVisible === true,
    hasExplicitHeight: opts.hasExplicitHeight === undefined ? true : opts.hasExplicitHeight,
  };
}

function makeSticky(mod, model) {
  return new mod.__test.CompressibleStickyScrollDelegate(() => model);
}

function makeKeyboardProvider() {
  return {
    getKeyboardNavigationLabel(e) {
      env.journal.push(['wrappedGetLabel', desc(e)]);
      return { id: 'label:' + desc(e), toString: () => 'label:' + desc(e) };
    },
    getCompressedNodeKeyboardNavigationLabel(elements) {
      env.journal.push(['wrappedGetCompressedLabel', elements.map(desc)]);
      return {
        id: 'clabel',
        toString: () => 'clabel:' + elements.map(desc).join('/'),
      };
    },
  };
}

function makeObjectTree(mod, options) {
  const container = 'container:' + nextId('c');
  const delegate = { id: 'delegate:' + nextId('d') };
  const renderers = [makeWrappedRenderer()];
  const tree = new mod.ObjectTree('user:1', container, delegate, renderers, options);
  return { tree, container, delegate, renderers };
}

function makeCompressibleTree(mod, options) {
  const container = 'container:' + nextId('c');
  const delegate = { id: 'delegate:' + nextId('d') };
  const wrapped = makeWrappedRenderer();
  const tree = new mod.CompressibleObjectTree(
    'user:2', container, delegate, [wrapped], options,
  );
  return { tree, container, delegate, wrapped };
}

const truth = { cases: [] };
async function run(name, fn) {
  reset();
  const mod = loadModule();
  const value = await fn(mod);
  truth.cases.push([name, norm({ journal: env.journal, result: value })]);
}

(async () => {
  // ---- ObjectTree ---------------------------------------------------------
  await run('objectTree_ctor', async (mod) => {
    const { tree } = makeObjectTree(mod, { sorter: { id: 'sorter:1' } });
    return {
      user: tree.user,
      model: desc(tree.model),
      collapse: desc(tree.onDidChangeCollapseState),
      options: keys(env.lastBase.options),
    };
  });

  await run('objectTree_setChildren_default', async (mod) => {
    const { tree } = makeObjectTree(mod);
    tree.setChildren(null);
    return {};
  });

  await run('objectTree_setChildren_explicit', async (mod) => {
    const { tree } = makeObjectTree(mod);
    tree.setChildren('root', ['a', 'b'], { diffDepth: 2 });
    return {};
  });

  await run('objectTree_rerender_all', async (mod) => {
    const { tree } = makeObjectTree(mod);
    tree.rerender();
    return {};
  });

  await run('objectTree_rerender_element', async (mod) => {
    const { tree } = makeObjectTree(mod);
    tree.rerender('el:1');
    return {};
  });

  await run('objectTree_updateElementHeight_missing', async (mod) => {
    const { tree } = makeObjectTree(mod);
    tree.updateElementHeight('el:1', 42);
    return {};
  });

  await run('objectTree_updateElementHeight_found', async (mod) => {
    const { tree } = makeObjectTree(mod);
    env.listIndex['el:1'] = 3;
    tree.updateElementHeight('el:1', 42);
    return {};
  });

  await run('objectTree_getListRenderCount', async (mod) => {
    const { tree } = makeObjectTree(mod);
    env.renderCount['el:1'] = 7;
    return { count: tree.getListRenderCount('el:1') };
  });

  await run('objectTree_resort_default', async (mod) => {
    const { tree } = makeObjectTree(mod);
    tree.resort(null);
    return {};
  });

  await run('objectTree_resort_nonrecursive', async (mod) => {
    const { tree } = makeObjectTree(mod);
    tree.resort('root', false);
    return {};
  });

  await run('objectTree_hasElement_true', async (mod) => {
    const { tree } = makeObjectTree(mod);
    env.has['a'] = true;
    return { has: tree.hasElement('a') };
  });

  await run('objectTree_hasElement_false', async (mod) => {
    const { tree } = makeObjectTree(mod);
    return { has: tree.hasElement('missing') };
  });

  // ---- CompressibleRenderer ----------------------------------------------
  await run('renderer_templateId_and_twistie_event', async (mod) => {
    const wrapped = makeWrappedRenderer({ twistieEvent: true });
    const r = makeRenderer(mod, wrapped);
    return {
      templateId: r.templateId,
      event: desc(r.onDidChangeTwistieState),
      hasEvent: !!r.onDidChangeTwistieState,
    };
  });

  await run('renderer_renderTemplate', async (mod) => {
    const r = makeRenderer(mod, makeWrappedRenderer());
    const td = r.renderTemplate('container:r');
    return { td: descTemplate(td) };
  });

  await run('renderer_renderElement_single', async (mod) => {
    env.compressed['a'] = makeCompressedNode('cnode:a', ['a']);
    const wrapped = makeWrappedRenderer();
    const r = makeRenderer(mod, wrapped);
    const td = r.renderTemplate('container:r');
    r.renderElement({ id: 'node:a', element: 'a' }, 2, td, { detail: 1 });
    return { td: descTemplate(td) };
  });

  await run('renderer_renderElement_compressed', async (mod) => {
    env.compressed['a'] = makeCompressedNode('cnode:ab', ['a', 'b']);
    const wrapped = makeWrappedRenderer({ compressed: true, disposeCompressed: true });
    const r = makeRenderer(mod, wrapped);
    const td = r.renderTemplate('container:r');
    r.renderElement({ id: 'node:a', element: 'a' }, 4, td, undefined);
    return { td: descTemplate(td) };
  });

  await run('renderer_renderElement_sticky', async (mod) => {
    const wrapped = makeWrappedRenderer({ compressed: true });
    const sticky = makeCompressedNode('cnode:sticky', ['s1', 's2']);
    const r = makeRenderer(mod, wrapped, { sticky });
    const td = r.renderTemplate('container:r');
    r.renderElement({ id: 'node:s', element: 's' }, 1, td, undefined);
    return { td: descTemplate(td) };
  });

  await run('renderer_disposeElement_plain', async (mod) => {
    const r = makeRenderer(mod, makeWrappedRenderer(), {});
    const td = r.renderTemplate('container:r');
    r.disposeElement({ id: 'node:a', element: 'a' }, 2, td, undefined);
    return {};
  });

  await run('renderer_disposeElement_compressed', async (mod) => {
    const r = makeRenderer(mod, makeWrappedRenderer({ disposeCompressed: true }));
    const td = r.renderTemplate('container:r');
    td.compressedTreeNode = makeCompressedNode('cnode:x', ['x', 'y']);
    r.disposeElement({ id: 'node:a', element: 'a' }, 3, td, undefined);
    return {};
  });

  await run('renderer_disposeTemplate', async (mod) => {
    const r = makeRenderer(mod, makeWrappedRenderer());
    const td = r.renderTemplate('container:r');
    r.disposeTemplate(td);
    return {};
  });

  await run('renderer_renderTwistie_true', async (mod) => {
    const r = makeRenderer(mod, makeWrappedRenderer({ twistie: true }));
    return { value: r.renderTwistie('a', 'twistie:dom') };
  });

  await run('renderer_renderTwistie_default_false', async (mod) => {
    const r = makeRenderer(mod, makeWrappedRenderer());
    return { value: r.renderTwistie('a', 'twistie:dom') };
  });

  await run('renderer_memoized_provider', async (mod) => {
    const r = makeRenderer(mod, makeWrappedRenderer());
    const p1 = r.compressedTreeNodeProvider;
    const p2 = r.compressedTreeNodeProvider;
    return { same: p1 === p2 };
  });

  // ---- CompressibleStickyScrollDelegate ----------------------------------
  await run('sticky_constrain_empty', async (mod) => {
    const model = new FakeCompressibleObjectTreeModel('user:s', undefined);
    const delegate = makeSticky(mod, model);
    return { nodes: delegate.constrainStickyScrollNodes([], 3, 100).map(desc) };
  });

  await run('sticky_constrain_no_overflow', async (mod) => {
    const model = new FakeCompressibleObjectTreeModel('user:s', undefined);
    const delegate = makeSticky(mod, model);
    const nodes = [makeStickyNode('s1', { position: 0, height: 10 }),
      makeStickyNode('s2', { position: 10, height: 10 })];
    const result = delegate.constrainStickyScrollNodes(nodes, 3, 100);
    return { nodes: result.map((s) => descSticky(s, delegate)) };
  });

  await run('sticky_constrain_overflow', async (mod) => {
    const model = new FakeCompressibleObjectTreeModel('user:s', undefined);
    const delegate = makeSticky(mod, model);
    env.compressed['b'] = makeCompressedNode('cnode:b', ['b'], false);
    env.compressed['c'] = makeCompressedNode('cnode:c', ['c', 'd'], false);
    const nodes = [
      makeStickyNode('s1', { position: 0, height: 40 }),
      makeStickyNode('s2', { position: 40, height: 40, element: 'b' }),
      makeStickyNode('s3', { position: 80, height: 40, element: 'c' }),
    ];
    const result = delegate.constrainStickyScrollNodes(nodes, 3, 100);
    return { nodes: result.map((s) => descSticky(s, delegate)) };
  });

  await run('sticky_constrain_overflow_disabled', async (mod) => {
    env.compressionEnabled = false;
    const model = new FakeCompressibleObjectTreeModel('user:s', undefined);
    const delegate = makeSticky(mod, model);
    const nodes = [
      makeStickyNode('s1', { position: 0, height: 40 }),
      makeStickyNode('s2', { position: 40, height: 40 }),
      makeStickyNode('s3', { position: 80, height: 40 }),
    ];
    const result = delegate.constrainStickyScrollNodes(nodes, 3, 100);
    return { nodes: result.map((s) => descSticky(s, delegate)) };
  });

  await run('sticky_compress_incompressible_break', async (mod) => {
    const model = new FakeCompressibleObjectTreeModel('user:s', undefined);
    const delegate = makeSticky(mod, model);
    env.compressed['a'] = makeCompressedNode('cnode:a', ['a'], false);
    env.compressed['b'] = makeCompressedNode('cnode:b', ['b'], true);
    const result = delegate.compressStickyNodes([
      makeStickyNode('s1', { element: 'a' }),
      makeStickyNode('s2', { element: 'b' }),
    ]);
    return { node: descSticky(result, delegate) };
  });

  await run('sticky_compress_elements', async (mod) => {
    const model = new FakeCompressibleObjectTreeModel('user:s', undefined);
    const delegate = makeSticky(mod, model);
    env.compressed['a'] = makeCompressedNode('cnode:a', ['a', 'b'], false);
    env.compressed['c'] = makeCompressedNode('cnode:c', ['c', 'd'], false);
    const result = delegate.compressStickyNodes([
      makeStickyNode('s1', { position: 0, height: 10, element: 'a' }),
      makeStickyNode('s2', {
        position: 10, height: 10, element: 'c', sourceNodePartiallyVisible: true,
      }),
    ]);
    return { node: descSticky(result, delegate) };
  });

  await run('sticky_getCompressedNode_missing', async (mod) => {
    const model = new FakeCompressibleObjectTreeModel('user:s', undefined);
    const delegate = makeSticky(mod, model);
    return { found: !!delegate.getCompressedNode({ id: 'node:missing' }) };
  });

  // ---- CompressibleObjectTree --------------------------------------------
  await run('compressibleTree_ctor', async (mod) => {
    const kp = makeKeyboardProvider();
    const { tree } = makeCompressibleTree(mod, {
      compressionEnabled: true,
      keyboardNavigationLabelProvider: kp,
    });
    return {
      user: tree.user,
      model: desc(tree.model),
      baseOptions: keys(env.lastBase.options),
      rendererCount: env.lastBase.renderers.length,
      templateId: env.lastBase.renderers[0].templateId,
      hasSticky: !!env.lastBase.options.stickyScrollDelegate,
      hasKeyboard: !!env.lastBase.options.keyboardNavigationLabelProvider,
    };
  });

  await run('compressibleTree_setChildren', async (mod) => {
    const { tree } = makeCompressibleTree(mod, {});
    tree.setChildren('root', [{ id: 'e1' }, { id: 'e2' }]);
    return {};
  });

  await run('compressibleTree_updateOptions_enabled', async (mod) => {
    const { tree } = makeCompressibleTree(mod, {});
    tree.updateOptions({ compressionEnabled: false });
    return {};
  });

  await run('compressibleTree_updateOptions_default', async (mod) => {
    const { tree } = makeCompressibleTree(mod, {});
    tree.updateOptions();
    return {};
  });

  await run('compressibleTree_isCompressionEnabled', async (mod) => {
    env.compressionEnabled = false;
    const { tree } = makeCompressibleTree(mod, {});
    return { enabled: tree.isCompressionEnabled() };
  });

  await run('compressibleTree_getCompressedTreeNode_default', async (mod) => {
    const { tree } = makeCompressibleTree(mod, {});
    env.compressed['null'] = makeCompressedNode('cnode:default', ['root']);
    return { node: descNode(tree.getCompressedTreeNode()) };
  });

  await run('compressibleTree_getCompressedTreeNode_explicit', async (mod) => {
    const { tree } = makeCompressibleTree(mod, {});
    env.compressed['el:9'] = makeCompressedNode('cnode:explicit', ['a', 'b']);
    return { node: descNode(tree.getCompressedTreeNode('el:9')) };
  });

  // ---- asObjectTreeOptions / keyboard label provider ---------------------
  await run('keyboardNav_single', async (mod) => {
    const kp = makeKeyboardProvider();
    const compressed = makeCompressedNode('cnode:one', ['a']);
    const opts = mod.__test.asObjectTreeOptions(
      () => ({ getCompressedTreeNode: () => compressed }),
      { keyboardNavigationLabelProvider: kp },
    );
    const label = opts.keyboardNavigationLabelProvider.getKeyboardNavigationLabel('a');
    return { label: label.toString() };
  });

  await run('keyboardNav_compressed', async (mod) => {
    const kp = makeKeyboardProvider();
    const compressed = makeCompressedNode('cnode:two', ['a', 'b']);
    const opts = mod.__test.asObjectTreeOptions(
      () => ({ getCompressedTreeNode: () => compressed }),
      { keyboardNavigationLabelProvider: kp },
    );
    const label = opts.keyboardNavigationLabelProvider.getKeyboardNavigationLabel('a');
    return { label: label.toString() };
  });

  await run('keyboardNav_throws', async (mod) => {
    const kp = makeKeyboardProvider();
    const opts = mod.__test.asObjectTreeOptions(
      () => { throw new Error('boom'); },
      { keyboardNavigationLabelProvider: kp },
    );
    const label = opts.keyboardNavigationLabelProvider.getKeyboardNavigationLabel('a');
    return { label: label.toString() };
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
