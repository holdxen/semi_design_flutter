// Truth harness for batch759: editor/contrib/codelens/browser/codelensWidget.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake DOM / editor / view-zone / widget / decoration services. Every case
// starts from a fresh `env` and a reset id pool, so no fake state leaks.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'editor/contrib/codelens/browser/codelensWidget.ts');
const OUT = path.join(__dirname, 'batch759_truth.json');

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
// The real Range implementation (position.ts has no imports).
// ---------------------------------------------------------------------------
class Position {
  constructor(lineNumber, column) {
    this.lineNumber = lineNumber;
    this.column = column;
  }
}
const Range = transpile(path.join(VSCODE, 'editor/common/core/range.ts'), (id) => {
  if (id.includes('position.js')) return { Position };
  return {};
}).Range;

// ---------------------------------------------------------------------------
// Resettable fake environment.
// ---------------------------------------------------------------------------
let env;
let idPoolOwner = null;
function reset() {
  env = {
    nextId: 1,
    nextZoneId: 1,
    nextDecId: 1,
    elements: Object.create(null),
    elementCreates: [],
    dollarCreates: [],
    resets: [],
    classAdds: [],
    zoneEvents: [],
    editorEvents: [],
    deltaDecorations: [],
    heightCallbacks: 0,
    labelRenders: [],
    firstNonWhitespace: Object.create(null),
    decorationRanges: Object.create(null),
  };
  if (idPoolOwner) idPoolOwner._idPool = 0;
}

function normAttrs(attrs) {
  if (!attrs) return [];
  return Object.keys(attrs).sort()
    .map((k) => [k, attrs[k] === undefined ? 'null' : String(attrs[k])]);
}

function descRange(r) {
  if (!r) return null;
  return [r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn];
}

function descCommand(c) {
  if (!c) return null;
  return {
    id: c.id === undefined ? null : c.id,
    title: c.title,
    tooltip: c.tooltip === undefined ? null : c.tooltip,
  };
}

function descChild(c) {
  if (c === null || c === undefined) return null;
  if (typeof c === 'string') return ['text', c];
  if (typeof c === 'object' && c.icon !== undefined) return ['icon', c.icon];
  if (typeof c === 'object' && c.id !== undefined) return ['el', c.id];
  return ['?', String(c)];
}

function makeElement(tag, source) {
  const id = 'e' + env.nextId++;
  const el = {
    id,
    tag,
    attributes: Object.create(null),
    children: [],
    parentElement: null,
    classList: {
      values: [],
      add(name) {
        if (!this.values.includes(name)) this.values.push(name);
        env.classAdds.push([el.id, name]);
      },
      remove(name) {
        const i = this.values.indexOf(name);
        if (i >= 0) this.values.splice(i, 1);
      },
    },
    setAttribute(k, v) { this.attributes[k] = String(v); },
    getAttribute(k) {
      return Object.prototype.hasOwnProperty.call(this.attributes, k)
        ? this.attributes[k] : null;
    },
    hasAttribute(k) { return Object.prototype.hasOwnProperty.call(this.attributes, k); },
  };
  env.elements[id] = el;
  env.elementCreates.push([id, tag, source]);
  return el;
}

function attach(parent, child) {
  if (child && typeof child === 'object' && child.id !== undefined
      && child.setAttribute !== undefined) {
    child.parentElement = parent;
  }
  parent.children.push(child);
}

const hooks = {
  createElement(tag) {
    return makeElement(tag, 'createElement');
  },
  dollar(tag, attrs, ...children) {
    const el = makeElement(tag, 'dollar');
    if (attrs) {
      for (const k of Object.keys(attrs).sort()) {
        el.setAttribute(k, attrs[k] === undefined ? 'null' : String(attrs[k]));
      }
    }
    for (const child of children) attach(el, child);
    env.dollarCreates.push([el.id, tag, normAttrs(attrs), children.map(descChild)]);
    return el;
  },
  reset(node, ...children) {
    node.children.length = 0;
    for (const child of children) attach(node, child);
    env.resets.push([node.id, children.map(descChild)]);
  },
  renderLabelWithIcons(title) {
    env.labelRenders.push(title);
    const out = [];
    const re = /\$\(([\w-]+)\)/g;
    let last = 0;
    let m;
    while ((m = re.exec(title)) !== null) {
      if (m.index > last) out.push(title.slice(last, m.index));
      out.push({ icon: m[1] });
      last = m.index + m[0].length;
    }
    if (last < title.length) out.push(title.slice(last));
    return out;
  },
};

global.document = { createElement: (tag) => hooks.createElement(tag) };

// ---------------------------------------------------------------------------
// Load the real module with fake dependencies.
// ---------------------------------------------------------------------------
const deps = [
  ['dom.js', { $: hooks.dollar, reset: hooks.reset }],
  ['iconLabels.js', { renderLabelWithIcons: hooks.renderLabelWithIcons }],
  ['uint.js', { Constants: { MAX_SAFE_SMALL_INTEGER: 1073741824 } }],
  ['codelensWidget.css', {}],
  ['editorBrowser.js', {
    ContentWidgetPositionPreference: { EXACT: 0, ABOVE: 1, BELOW: 2 },
  }],
  ['range.js', { Range }],
  ['model.js', {}],
  ['textModel.js', {
    ModelDecorationOptions: {
      register: (opts) => ({
        collapseOnReplaceEdit: opts.collapseOnReplaceEdit,
        description: opts.description,
        tag: 'ModelDecorationOptions',
      }),
    },
  }],
  ['languages.js', {}],
  ['codelens.js', {}],
];
const mod = transpile(SRC, (id) => {
  for (const [k, v] of deps) {
    if (id.includes(k)) return v;
  }
  return {};
});
const { CodeLensHelper, CodeLensWidget } = mod;
const CodeLensContentWidget = (() => {
  // The class is module-private; retrieve it from a throwaway widget instance.
  reset();
  const w = new CodeLensWidget(
    [{ symbol: {
      range: new Range(1, 1, 1, 2),
      command: { id: 'probe', title: 'probe', tooltip: null },
    }, provider: {} }],
    makeEditor(), new CodeLensHelper(), makeViewZoneAccessor(), 10, () => {},
  );
  const ctor = w._contentWidget ? w._contentWidget.constructor : { _idPool: 0 };
  idPoolOwner = ctor;
  return ctor;
})();

// ---------------------------------------------------------------------------
// Fake editor / model / view zone / decoration change accessor.
// ---------------------------------------------------------------------------
function makeEditor() {
  const model = {
    getLineFirstNonWhitespaceColumn(line) {
      const c = env.firstNonWhitespace[line];
      return c === undefined ? 1 : c;
    },
    getDecorationRange(id) {
      const rec = env.decorationRanges[id];
      if (rec === undefined || rec === null) return null;
      return new Range(rec[0], rec[1], rec[2], rec[3]);
    },
  };
  return {
    getModel: () => model,
    addContentWidget(w) { env.editorEvents.push(['addContentWidget', w.getId()]); },
    layoutContentWidget(w) { env.editorEvents.push(['layoutContentWidget', w.getId()]); },
    removeContentWidget(w) { env.editorEvents.push(['removeContentWidget', w.getId()]); },
  };
}

function describeZone(zone) {
  return {
    afterLineNumber: zone.afterLineNumber,
    afterColumn: zone.afterColumn,
    heightInPx: zone.heightInPx,
    suppressMouseDown: zone.suppressMouseDown,
    domNodeId: zone.domNode.id,
    domClasses: zone.domNode.classList.values.slice(),
    domAttrs: normAttrs(zone.domNode.attributes),
    lastHeight: zone._lastHeight === undefined ? null : zone._lastHeight,
  };
}

function makeViewZoneAccessor() {
  return {
    addZone(zone) {
      const id = 'zone' + (env.nextZoneId++);
      env.zoneEvents.push(['add', id, describeZone(zone)]);
      return id;
    },
    removeZone(id) { env.zoneEvents.push(['remove', id]); },
    layoutZone(id) { env.zoneEvents.push(['layout', id]); },
  };
}

function makeDecorationAccessor() {
  return {
    deltaDecorations(remove, add) {
      const ids = add.map(() => 'dec' + (env.nextDecId++));
      env.deltaDecorations.push([
        remove.slice(),
        add.map((a) => ({
          range: descRange(a.range),
          options: a.options ? {
            collapseOnReplaceEdit: a.options.collapseOnReplaceEdit,
            description: a.options.description,
            tag: a.options.tag,
          } : null,
        })),
        ids,
      ]);
      return ids;
    },
  };
}

// ---------------------------------------------------------------------------
// Fixtures and snapshots.
// ---------------------------------------------------------------------------
function lens(line, column, id, title, tooltip) {
  const command = id === undefined && title === undefined
    ? undefined
    : { id, title, tooltip };
  return {
    symbol: { range: new Range(line, column, line, column + 4), command },
    provider: {},
  };
}

function describeData(d) {
  return {
    range: descRange(d.symbol.range),
    command: descCommand(d.symbol.command),
    label: d.symbol.label === undefined ? null : d.symbol.label,
  };
}

function describeWidget(w) {
  return {
    id: w._id,
    allowEditorOverflow: w.allowEditorOverflow,
    suppressMouseDown: w.suppressMouseDown,
    domNodeId: w._domNode.id,
    classes: w._domNode.classList.values.slice(),
    domChildren: w._domNode.children.map(descChild),
    position: w._widgetPosition ? {
      lineNumber: w._widgetPosition.position.lineNumber,
      column: w._widgetPosition.position.column,
      preference: w._widgetPosition.preference.slice(),
    } : null,
    isEmpty: w._isEmpty,
    commands: Array.from(w._commands.entries())
      .map(([k, v]) => [k, descCommand(v)]),
  };
}

function snapshot(widget, helper, extra = {}) {
  const content = widget._contentWidget;
  return {
    env: {
      elementCreates: env.elementCreates,
      dollarCreates: env.dollarCreates,
      resets: env.resets,
      classAdds: env.classAdds,
      zoneEvents: env.zoneEvents,
      editorEvents: env.editorEvents,
      deltaDecorations: env.deltaDecorations,
      heightCallbacks: env.heightCallbacks,
      labelRenders: env.labelRenders,
    },
    state: {
      zone: describeZone(widget._viewZone),
      zoneId: widget._viewZoneId,
      widget: content ? describeWidget(content) : null,
      helper: {
        addDecorations: helper._addDecorations.map((a) => descRange(a.range)),
        addCallbackCount: helper._addDecorationsCallbacks.length,
        removeDecorations: helper._removeDecorations.slice(),
      },
      data: widget._data.map(describeData),
      disposed: widget._isDisposed,
      ...extra,
    },
  };
}

const truth = { cases: [] };
function add(name, value) {
  truth.cases.push([name, { asserts: [['json', JSON.stringify(value)]] }]);
}
async function run(name, fn) {
  reset();
  add(name, await fn());
}

(async () => {
  await run('constructorWithCommands', () => {
    env.firstNonWhitespace[5] = 3;
    const data = [
      lens(5, 3, 'a1', 'Run All', 'Run all tests'),
      lens(5, 12, undefined, 'Debug'),
      lens(6, 1, undefined, undefined),
    ];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 22, () => { env.heightCallbacks += 100; });
    helper.commit(makeDecorationAccessor());
    return snapshot(widget, helper, {
      visible: widget._viewZone.isVisible(),
      position: widget._contentWidget.getPosition() === null
        ? null : describeWidget(widget._contentWidget).position,
    });
  });

  await run('constructorNoCommands', () => {
    const data = [lens(3, 1, undefined, undefined)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 18, () => { env.heightCallbacks += 100; });
    helper.commit(makeDecorationAccessor());
    return snapshot(widget, helper, { visible: widget._viewZone.isVisible() });
  });

  await run('updateCommandsAnimated', () => {
    env.firstNonWhitespace[8] = 5;
    const data = [lens(8, 1, undefined, undefined)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 20, () => {});
    helper.commit(makeDecorationAccessor());
    widget.updateCommands([{
      command: { id: 'cmd1', title: ' $(gear)  Fix  ', tooltip: 'Fix it' },
    }]);
    return snapshot(widget, helper, {
      isEmptyAfter: widget._contentWidget._isEmpty,
      classes: widget._contentWidget._domNode.classList.values.slice(),
    });
  });

  await run('getCommandParentCheck', () => {
    const data = [lens(2, 1, 'k1', 'Key', 'tip')];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 15, () => {});
    helper.commit(makeDecorationAccessor());
    const domNode = widget._contentWidget._domNode;
    const good = hooks.createElement('a');
    good.id = 'k1';
    good.parentElement = domNode;
    const wrongParent = hooks.createElement('a');
    wrongParent.id = 'k1';
    const unknown = hooks.createElement('a');
    unknown.id = 'zzz';
    unknown.parentElement = domNode;
    const results = [widget.getCommand(good), widget.getCommand(wrongParent),
      widget.getCommand(unknown)];
    return snapshot(widget, helper, {
      getCommands: results.map(descCommand),
    });
  });

  await run('viewZoneHeights', () => {
    const data = [lens(4, 1, 'z', 'Z', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 16, () => { env.heightCallbacks++; });
    helper.commit(makeDecorationAccessor());
    const zone = widget._viewZone;
    zone.onComputedHeight(20);
    zone.onComputedHeight(20);
    zone.onComputedHeight(24);
    const visibleBefore = zone.isVisible();
    zone.domNode.setAttribute('monaco-visible-view-zone', '1');
    const visibleWithAttr = zone.isVisible();
    zone.onComputedHeight(0);
    const visibleAfterZero = zone.isVisible();
    return snapshot(widget, helper, {
      visibleBefore, visibleWithAttr, visibleAfterZero,
    });
  });

  await run('disposeWithAccessor', () => {
    const data = [lens(7, 3, 'd', 'Dispose', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 19, () => {});
    helper.commit(makeDecorationAccessor());
    widget.dispose(helper, makeViewZoneAccessor());
    return snapshot(widget, helper, {
      isDisposed: widget.isDisposed(),
      dataAfter: widget._data.map(describeData),
    });
  });

  await run('disposeWithoutAccessor', () => {
    const data = [lens(7, 3, 'd', 'Dispose', null), lens(8, 1, undefined, undefined)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 19, () => {});
    helper.commit(makeDecorationAccessor());
    widget.dispose(helper);
    return snapshot(widget, helper, { isDisposed: widget.isDisposed() });
  });

  await run('isValidMatching', () => {
    const data = [lens(5, 3, 'a', 'A', null), lens(6, 1, undefined, undefined)];
    data[1].symbol.range = new Range(6, 1, 6, 1);
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 21, () => {});
    helper.commit(makeDecorationAccessor());
    env.decorationRanges.dec1 = [5, 3, 5, 7];
    env.decorationRanges.dec2 = [6, 1, 6, 1];
    const valid = widget.isValid();
    env.decorationRanges.dec1 = [5, 3, 5, 3];
    const validAfterMismatch = widget.isValid();
    env.decorationRanges.dec1 = null;
    const validAfterMissing = widget.isValid();
    env.decorationRanges.dec2 = [6, 1, 6, 5];
    const validAfterAllMismatch = widget.isValid();
    return snapshot(widget, helper, {
      valid, validAfterMismatch, validAfterMissing, validAfterAllMismatch,
    });
  });

  await run('updateCodeLensSymbols', () => {
    const data = [lens(2, 1, 'a', 'A', null), lens(3, 1, 'b', 'B', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 17, () => {});
    helper.commit(makeDecorationAccessor());
    widget._contentWidget.withCommands([data[0].symbol], false);
    const next = [lens(9, 2, 'c', 'C', 'new tip'), lens(10, 1, undefined, undefined)];
    widget.updateCodeLensSymbols(next, helper);
    const beforeCommit = snapshot(widget, helper);
    helper.commit(makeDecorationAccessor());
    return snapshot(widget, helper, { beforeCommit });
  });

  await run('updateHeightWithWidget', () => {
    const data = [lens(4, 1, 'h', 'H', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 12, () => {});
    helper.commit(makeDecorationAccessor());
    widget.updateHeight(33, makeViewZoneAccessor());
    return snapshot(widget, helper);
  });

  await run('updateHeightNoWidget', () => {
    const data = [lens(4, 1, undefined, undefined)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 12, () => {});
    helper.commit(makeDecorationAccessor());
    widget.updateHeight(27, makeViewZoneAccessor());
    return snapshot(widget, helper);
  });

  await run('computeIfNecessaryInvisible', () => {
    const data = [lens(4, 1, 'c', 'C', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 14, () => {});
    helper.commit(makeDecorationAccessor());
    const computed = widget.computeIfNecessary(makeEditor().getModel());
    return snapshot(widget, helper, { computed: computed === null ? null : computed.length });
  });

  await run('computeIfNecessaryVisible', () => {
    const data = [lens(4, 1, 'c1', 'C1', null), lens(5, 3, 'c2', 'C2', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 14, () => {});
    helper.commit(makeDecorationAccessor());
    widget._viewZone.domNode.setAttribute('monaco-visible-view-zone', '1');
    env.decorationRanges.dec1 = [11, 2, 11, 9];
    env.decorationRanges.dec2 = null;
    const computed = widget.computeIfNecessary(makeEditor().getModel());
    return snapshot(widget, helper, {
      computed: computed === null ? null : computed.map(describeData),
    });
  });

  await run('getLineNumber', () => {
    const data = [lens(4, 1, 'g', 'G', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 14, () => {});
    helper.commit(makeDecorationAccessor());
    env.decorationRanges.dec1 = [7, 1, 7, 5];
    const lineNumber = widget.getLineNumber();
    env.decorationRanges.dec1 = null;
    const lineNumberMissing = widget.getLineNumber();
    return snapshot(widget, helper, { lineNumber, lineNumberMissing });
  });

  await run('updateValid', () => {
    env.firstNonWhitespace[10] = 4;
    const data = [lens(3, 1, 'u', 'U', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 20, () => {});
    helper.commit(makeDecorationAccessor());
    env.decorationRanges.dec1 = [10, 1, 10, 6];
    widget.update(makeViewZoneAccessor());
    return snapshot(widget, helper, { valid: widget.isValid() });
  });

  await run('updateInvalid', () => {
    const data = [lens(3, 1, 'u', 'U', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 20, () => {});
    helper.commit(makeDecorationAccessor());
    env.decorationRanges.dec1 = [10, 1, 10, 1];
    widget.update(makeViewZoneAccessor());
    return snapshot(widget, helper, { valid: widget.isValid() });
  });

  await run('codeLensHelperCommit', () => {
    const data = [lens(4, 1, 'x', 'X', null)];
    const helper = new CodeLensHelper();
    const widget = new CodeLensWidget(data, makeEditor(), helper,
      makeViewZoneAccessor(), 14, () => {});
    const extra = new CodeLensHelper();
    const ids = [];
    extra.addDecoration({ range: new Range(1, 1, 1, 5), options: { tag: 'extra' } },
      (id) => ids.push(['first', id]));
    extra.removeDecoration('old1');
    extra.addDecoration({ range: new Range(2, 1, 2, 2), options: { tag: 'extra2' } },
      (id) => ids.push(['second', id]));
    extra.commit(makeDecorationAccessor());
    return snapshot(widget, helper, {
      callbackIds: ids,
      helperAdds: extra._addDecorations.map((a) => descRange(a.range)),
      helperRemoves: extra._removeDecorations.slice(),
    });
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
