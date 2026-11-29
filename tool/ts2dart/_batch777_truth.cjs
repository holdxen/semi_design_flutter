// Truth harness for batch777: base/browser/ui/toggle/toggle.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake DOM / Emitter / theme / hover / widget modules.
// Every case starts from a fresh `env`, so no fake state leaks between cases.
// The recorded JSON is replayed verbatim by test/monaco_batch777_test.dart.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const VSCODE = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs';
const SRC = path.join(VSCODE, 'base/browser/ui/toggle/toggle.ts');
const OUT = path.join(__dirname, 'batch777_truth.json');

function transpile(file, resolver) {
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
  }).outputText;
  const mod = { exports: {} };
  const document = { createElement: (tag) => new FakeElement(tag) };
  new Function('require', 'module', 'exports', 'document', code)(
    resolver, mod, mod.exports, document);
  return mod.exports;
}

let env;
function reset() {
  env = { journal: [] };
}

function norm(v) {
  if (v === undefined || v === null) return null;
  if (Array.isArray(v)) return v.map(norm);
  if (typeof v === 'number' || typeof v === 'string' || typeof v === 'boolean') return v;
  if (typeof v === 'function') return v.name || 'fn';
  if (typeof v === 'object') {
    const out = {};
    for (const k of Object.keys(v).sort()) {
      if (k === 'dispose' || k === 'event' || k === 'fire' || k === 'owner') continue;
      out[k] = norm(v[k]);
    }
    return out;
  }
  return String(v);
}

// ---------------------------------------------------------------------------
// Fake DOM element.
// ---------------------------------------------------------------------------
class FakeElement {
  constructor(tag) {
    this.tag = tag;
    this.classes = [];
    this.attributes = {};
    this.styles = {};
    this.listeners = [];
    this.tabIndex = 0;
  }
  get className() { return this.classes.join(' '); }
  get classList() {
    const el = this;
    return {
      add(...cs) { el.classes.push(...cs); },
      remove(...cs) { for (const c of cs) { const i = el.classes.indexOf(c); if (i >= 0) el.classes.splice(i, 1); } },
      toggle(c, force) {
        const has = el.classes.includes(c);
        if (force === undefined ? !has : force) { if (!has) el.classes.push(c); }
        else { const i = el.classes.indexOf(c); if (i >= 0) el.classes.splice(i, 1); }
      },
    };
  }
  get style() {
    const el = this;
    return {
      setProperty(n, v) { el.styles[n] = v; },
      removeProperty(n) { delete el.styles[n]; },
      get color() { return el.styles.color; },
      set color(v) { el.styles.color = v; },
      get backgroundColor() { return el.styles.backgroundColor; },
      set backgroundColor(v) { el.styles.backgroundColor = v; },
      get borderColor() { return el.styles.borderColor; },
      set borderColor(v) { el.styles.borderColor = v; },
      get width() { return el.styles.width; }, set width(v) { el.styles.width = v; },
      get height() { return el.styles.height; }, set height(v) { el.styles.height = v; },
      get fontSize() { return el.styles.fontSize; }, set fontSize(v) { el.styles.fontSize = v; },
      get display() { return el.styles.display; }, set display(v) { el.styles.display = v; },
    };
  }
  setAttribute(n, v) { this.attributes[n] = String(v); }
  getAttribute(n) { return Object.prototype.hasOwnProperty.call(this.attributes, n) ? this.attributes[n] : null; }
  appendChild(c) { this.children = this.children || []; this.children.push(c); return c; }
  focus() { env.journal.push(['focus']); }
  blur() { env.journal.push(['blur']); }
  get textContent() { return this._textContent; }
  set textContent(v) { this._textContent = v; }
}

function descEl(el) {
  if (!el) return null;
  return {
    tag: el.tag,
    className: el.className,
    attributes: norm(el.attributes),
    styles: norm(el.styles),
    tabIndex: el.tabIndex,
  };
}

// ---------------------------------------------------------------------------
// Fake Emitter/Event.
// ---------------------------------------------------------------------------
class FakeEmitter {
  constructor() { this.listeners = []; }
  get event() {
    const em = this;
    return (handler) => {
      em.listeners.push(handler);
      return { dispose() {} };
    };
  }
  fire(v) { for (const h of this.listeners) h(v); }
  dispose() {}
}

// ---------------------------------------------------------------------------
// Fake modules.
// ---------------------------------------------------------------------------
const domDeps = {
  $: (selector, attrs, ...children) => {
    const el = new FakeElement(selector);
    for (const c of children) if (typeof c === 'string') el._textContent = c;
    return el;
  },
  addDisposableListener: (el, type, handler) => ({ dispose() {} }),
  addDisposableGenericMouseDownListener: (el, handler) => ({ dispose() {} }),
  EventType: { CLICK: 'click', MOUSE_DOWN: 'mousedown' },
  isActiveElement: (el) => false,
  isHTMLElement: (o) => o instanceof FakeElement,
};

const Theming = {
  ThemeIcon: {
    asClassNameArray: (icon) => icon ? ['codicon', 'codicon-' + (icon.id || 'check')] : [],
  },
  Codicon: { check: { id: 'check' }, dash: { id: 'dash' } },
};

const deps = [
  ['common/actions.js', {}],
  ['common/codicons.js', Theming],
  ['common/event.js', { Emitter: FakeEmitter, Event: { None: () => ({ dispose() {} }) } }],
  ['common/htmlContent.js', { isMarkdownString: (o) => !!(o && o.__markdown) }],
  ['common/iconLabels.js', {
    getCodiconAriaLabel: (t) => String(t || '').replace(/\$\([^)]*\)/g, '').trim(),
    stripIcons: (t) => String(t).replace(/\$\([^)]*\)/g, '').trim(),
  }],
  ['common/keyCodes.js', { KeyCode: { Space: 10, Enter: 3 } }],
  ['common/themables.js', Theming],
  ['dom.js', domDeps],
  ['keyboardEvent.js', {}],
  ['actionbar/actionViewItems.js', { BaseActionViewItem: class BaseActionViewItem {} }],
  ['actionbar/actionbar.js', {}],
  ['hover/hover.js', { HoverStyle: { Pointer: 'pointer' } }],
  ['hover/hoverDelegate2.js', {
    getBaseLayerHoverDelegate: () => ({
      setupDelayedHover: (el) => ({ dispose() {} }),
    }),
  }],
  ['widget.js', {
    Widget: class Widget {
      onclick(node, h) { return { dispose() {} }; }
      onkeydown(node, h) { return { dispose() {} }; }
      ignoreGesture(node) { return { dispose() {} }; }
      _register(o) { return o; }
      register(o) { return o; }
      dispose() {}
    },
  }],
];

function loadModule() {
  return transpile(SRC, (id) => {
    for (const [k, v] of deps) if (id.endsWith(k) || id === k) return v;
    return {};
  });
}

const truth = { cases: [] };
async function run(name, fn) {
  reset();
  const mod = loadModule();
  const value = await fn(mod);
  truth.cases.push([name, { journal: env.journal, result: norm(value) }]);
}

function makeToggle(mod, opts) {
  return new mod.Toggle(opts);
}
function styles() {
  return {
    inputActiveOptionBorder: '#007ACC00',
    inputActiveOptionForeground: '#FFFFFF',
    inputActiveOptionBackground: '#0E639C50',
  };
}

(async () => {
  // --- Official case 1: focusable toggle removed from tab order when disabled.
  await run('focusable_tabindex', async (mod) => {
    const t = makeToggle(mod, { title: 'toggle', isChecked: false, ...styles() });
    const result = { initial: t.domNode.tabIndex };
    t.disable();
    result.afterDisable = t.domNode.tabIndex;
    result.ariaDisabled = t.domNode.getAttribute('aria-disabled');
    t.enable();
    result.afterEnable = t.domNode.tabIndex;
    result.ariaDisabledAfter = t.domNode.getAttribute('aria-disabled');
    t.dispose();
    return result;
  });

  // --- Official case 2: notFocusable toggle keeps externally managed tabIndex.
  await run('notFocusable_tabindex', async (mod) => {
    const t = makeToggle(mod, { title: 'toggle', isChecked: false, notFocusable: true, ...styles() });
    const result = { initial: t.domNode.tabIndex };
    t.domNode.tabIndex = 0;
    t.disable();
    result.afterDisable = t.domNode.tabIndex;
    t.enable();
    result.afterEnable = t.domNode.tabIndex;
    result.ariaDisabled = t.domNode.getAttribute('aria-disabled');
    t.dispose();
    return result;
  });

  // --- checked toggling + aria + classes + styles.
  await run('checked_toggle', async (mod) => {
    const t = makeToggle(mod, { title: 'toggle', isChecked: false, ...styles() });
    const result = {
      initialChecked: t.checked,
      initialAria: t.domNode.getAttribute('aria-checked'),
      initialClasses: t.domNode.className,
      initialStyles: norm(t.domNode.style),
    };
    t.checked = true;
    result.checked = t.checked;
    result.aria = t.domNode.getAttribute('aria-checked');
    result.classes = t.domNode.className;
    result.styles = norm(t.domNode.style);
    t.checked = false;
    result.unchecked = t.checked;
    result.uncheckedAria = t.domNode.getAttribute('aria-checked');
    result.uncheckedClasses = t.domNode.className;
    t.dispose();
    return result;
  });

  // --- checked initial = true.
  await run('checked_initial_true', async (mod) => {
    const t = makeToggle(mod, { title: 'toggle', isChecked: true, ...styles() });
    const result = {
      checked: t.checked,
      aria: t.domNode.getAttribute('aria-checked'),
      classes: t.domNode.className,
      styles: norm(t.domNode.style),
      width: t.width(),
    };
    t.dispose();
    return result;
  });

  // --- icon + actionClassName in constructor.
  await run('ctor_icon_actionclass', async (mod) => {
    const t = makeToggle(mod, {
      title: 'toggle', isChecked: false, icon: { id: 'sparkle' },
      actionClassName: 'extra-one extra-two', ...styles(),
    });
    const result = { classes: t.domNode.className, ariaLabel: t.domNode.getAttribute('aria-label') };
    t.dispose();
    return result;
  });

  // --- setTitle (string + markdown).
  await run('set_title', async (mod) => {
    const t = makeToggle(mod, { title: 'toggle', isChecked: false, ...styles() });
    const result = { initial: t.domNode.getAttribute('aria-label') };
    t.setTitle('new title $(codicon)');
    result.afterString = t.domNode.getAttribute('aria-label');
    t.setTitle({ __markdown: true, value: 'markdown title' });
    result.afterMarkdown = t.domNode.getAttribute('aria-label');
    t.dispose();
    return result;
  });

  // --- setIcon.
  await run('set_icon', async (mod) => {
    const t = makeToggle(mod, { title: 'toggle', isChecked: false, icon: { id: 'check' }, ...styles() });
    const result = { initial: t.domNode.className };
    t.setIcon({ id: 'dash' });
    result.afterDash = t.domNode.className;
    t.setIcon(undefined);
    result.afterUndef = t.domNode.className;
    t.dispose();
    return result;
  });

  // --- visible + enabled.
  await run('visible_enabled', async (mod) => {
    const t = makeToggle(mod, { title: 'toggle', isChecked: false, ...styles() });
    const result = { initialVisible: t.visible, initialEnabled: t.enabled };
    t.visible = false;
    result.hidden = t.visible;
    result.display = t.domNode.style.display;
    t.visible = true;
    result.shown = t.visible;
    t.disable();
    result.disabled = t.enabled;
    t.enable();
    result.enabled = t.enabled;
    t.dispose();
    return result;
  });

  // --- unthemedToggleStyles constant.
  await run('unthemed_styles', async (mod) => {
    return { styles: norm(mod.unthemedToggleStyles) };
  });

  // --- Checkbox checked/icon flow.
  await run('checkbox_checked', async (mod) => {
    const c = new mod.Checkbox('check', false, {
      checkboxBackground: '#fff', checkboxBorder: '#000', checkboxForeground: '#111',
      checkboxDisabledBackground: '#ddd', checkboxDisabledForeground: '#999',
    });
    const result = { checked: c.checked, classes: c.checkbox.domNode.className };
    c.checked = true;
    result.after = c.checked;
    result.afterClasses = c.checkbox.domNode.className;
    c.disable();
    result.disabled = c.enabled;
    c.enable();
    result.enabled = c.enabled;
    c.dispose();
    return result;
  });

  // --- TriStateCheckbox states.
  await run('tristate_states', async (mod) => {
    const st = {
      checkboxBackground: '#fff', checkboxBorder: '#000', checkboxForeground: '#111',
      checkboxDisabledBackground: '#ddd', checkboxDisabledForeground: '#999',
    };
    const c = new mod.TriStateCheckbox('tri', 'mixed', st);
    const result = { initial: c.checked, classes: c.checkbox.domNode.className };
    c.checked = true;
    result.afterTrue = c.checked;
    result.afterTrueClasses = c.checkbox.domNode.className;
    c.checked = false;
    result.afterFalse = c.checked;
    result.afterFalseClasses = c.checkbox.domNode.className;
    c.dispose();
    return result;
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
