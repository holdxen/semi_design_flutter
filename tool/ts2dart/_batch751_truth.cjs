// Truth harness for batch751: dropdownActionViewItem.ts.
// Loads the REAL TypeScript source (transpiled by TypeScript) and supplies
// fake DOM / services / action / base-view-item / dropdown-menu modules.
// Every case starts from a fresh `env`, so no fake state leaks between cases.
const fs = require('fs');
const path = require('path');
const ts = require('/Users/zhouguiqing/Documents/Code/Html/monaco-editor/node_modules/typescript');

const SRC = '/Users/zhouguiqing/Documents/Code/Html/vscode/src/vs/base/browser/ui/dropdown/dropdownActionViewItem.ts';
const OUT = path.join(__dirname, 'batch751_truth.json');

// ---------------------------------------------------------------------------
// Resettable fake environment
// ---------------------------------------------------------------------------
let env;
function reset() {
  env = {
    nextId: 1,
    elements: Object.create(null),
    creates: [],
    appends: [],
    listeners: [],
    gestures: [],
    defaultDelegates: [],
    hovers: [],
    hoverUpdates: [],
    localizes: [],
    asClassNameArrays: [],
    actionCreates: [],
    actionSets: [],
    runnerCreates: 0,
    dropdownCreates: [],
    menuOptionSets: [],
    visibilityEvents: [],
    dropdownShows: [],
    dropdownHides: 0,
    getActionsCalls: [],
    keyEvents: [],
    anchorAlignments: [],
    dropdowns: [],
  };
}

function jsTruthy(v) {
  if (v === null || v === undefined || v === false || v === 0 || v === '') return false;
  return !(typeof v === 'number' && Number.isNaN(v));
}

function marker(o) {
  return o && typeof o === 'object' && typeof o.name === 'string' ? o.name : null;
}

function normContext(c) {
  if (typeof c === 'string') return c;
  if (c && c.__item) return '<item>';
  return marker(c);
}

function normDropdownOptions(o) {
  if (!o) return null;
  const out = {};
  out.contextMenuProvider = marker(o.contextMenuProvider);
  out.labelRenderer = typeof o.labelRenderer === 'function' ? 'fn' : null;
  out.isEnabled = typeof o.isEnabled === 'function' ? 'fn' : null;
  out.menuAsChild = o.menuAsChild === undefined ? null : o.menuAsChild;
  out.menuAsPopover = o.menuAsPopover === undefined ? null : o.menuAsPopover;
  out.actions = Array.isArray(o.actions) ? o.actions.map((a) => a.id) : null;
  out.actionProvider = o.actionProvider ? 'fn' : null;
  out.menuClassName = o.menuClassName === undefined ? null : o.menuClassName;
  out.closeAnimation = marker(o.closeAnimation);
  out.getAnchor = typeof o.getAnchor === 'function' ? 'fn' : null;
  out.skipTelemetry = o.skipTelemetry === undefined ? null : o.skipTelemetry;
  return out;
}

function normMenuOptions(o) {
  if (!o) return null;
  const out = {};
  out.actionViewItemProvider = o.actionViewItemProvider === undefined
    ? null
    : (typeof o.actionViewItemProvider === 'function' ? 'fn' : marker(o.actionViewItemProvider));
  out.actionRunner = o.actionRunner === undefined ? null : marker(o.actionRunner);
  out.getKeyBinding = typeof o.getKeyBinding === 'function' ? 'fn' : null;
  out.context = o.context === undefined ? null : normContext(o.context);
  if (Object.prototype.hasOwnProperty.call(o, 'anchorAlignment')) {
    out.anchorAlignment = o.anchorAlignment;
  }
  return out;
}

class DisposableStore {
  constructor() {
    this.items = [];
    this._isDisposed = false;
  }
  add(x) {
    if (!x) return x;
    if (Array.isArray(x)) {
      for (const item of x) this.items.push(item);
      return x;
    }
    this.items.push(x);
    return x;
  }
  dispose() {
    if (this._isDisposed) return;
    this._isDisposed = true;
    const items = this.items.slice();
    this.items.length = 0;
    for (const item of items) {
      if (item && typeof item.dispose === 'function') item.dispose();
    }
  }
}

class Disposable {
  constructor() {
    this._store = new DisposableStore();
  }
  register(x) {
    return this._store.add(x);
  }
  _register(x) {
    return this.register(x);
  }
  dispose() {
    this._store.dispose();
  }
}

class Emitter {
  constructor() {
    this._listeners = [];
    this.event = (listener) => {
      this._listeners.push(listener);
      return { dispose: () => {
        const i = this._listeners.indexOf(listener);
        if (i >= 0) this._listeners.splice(i, 1);
      } };
    };
  }
  fire(v) {
    for (const listener of this._listeners.slice()) listener(v);
  }
  dispose() {
    this._listeners.length = 0;
  }
}

class FakeClassList {
  constructor() {
    this.values = [];
  }
  add(...names) {
    for (const name of names) {
      if (!this.values.includes(name)) this.values.push(name);
    }
  }
  remove(...names) {
    for (const name of names) {
      const i = this.values.indexOf(name);
      if (i >= 0) this.values.splice(i, 1);
    }
  }
  toggle(name, force) {
    const on = force === undefined ? !this.values.includes(name) : !!force;
    if (on) this.add(name);
    else this.remove(name);
    return on;
  }
  contains(name) {
    return this.values.includes(name);
  }
  find(fn) {
    return this.values.find(fn);
  }
}

function makeElement(kind, tag, classes) {
  const id = 'e' + env.nextId++;
  const el = {
    id,
    kind,
    tag,
    classList: new FakeClassList(),
    attributes: {},
    ariaLabel: '',
    tabIndex: -1,
    focusCalls: 0,
    blurCalls: 0,
    children: [],
    listeners: {},
    textContent: '',
    removed: false,
    parent: null,
    setAttribute(k, v) { this.attributes[k] = String(v); },
    removeAttribute(k) { delete this.attributes[k]; },
    getAttribute(k) { return Object.prototype.hasOwnProperty.call(this.attributes, k) ? this.attributes[k] : null; },
    appendChild(c) { this.children.push(c.id); c.parent = this.id; },
    addListener(type, handler) { (this.listeners[type] ||= []).push(handler); },
    fire(type, event) { for (const h of (this.listeners[type] || []).slice()) h(event); },
    focus() { this.focusCalls++; },
    blur() { this.blurCalls++; },
  };
  el.classList.add(...(classes || []));
  env.elements[id] = el;
  env.creates.push([id, kind, tag]);
  return el;
}

function describeElement(el) {
  if (!el) return null;
  const listeners = {};
  for (const key of Object.keys(el.listeners).sort()) {
    listeners[key] = el.listeners[key].length;
  }
  return {
    id: el.id,
    kind: el.kind,
    tag: el.tag,
    classes: el.classList.values.slice(),
    attrs: Object.assign({}, el.attributes),
    ariaLabel: el.ariaLabel,
    tabIndex: el.tabIndex,
    focusCalls: el.focusCalls,
    blurCalls: el.blurCalls,
    children: el.children.slice(),
    listeners,
    textContent: el.textContent,
    removed: el.removed,
  };
}

class FakeAction {
  constructor(id, label, cssClass, enabled, callback) {
    this.id = id;
    this.label = label;
    this.cssClass = cssClass === undefined ? null : cssClass;
    this._enabled = enabled === undefined ? true : enabled;
    this.callback = callback;
    this._onDidChange = new Emitter();
    this.onDidChange = this._onDidChange.event;
    env.actionCreates.push([id, label, this.cssClass, this._enabled]);
  }
  get enabled() { return this._enabled; }
  set enabled(v) {
    if (this._enabled !== v) {
      this._enabled = v;
      env.actionSets.push([this.id, v]);
      this._onDidChange.fire({ enabled: v });
    }
  }
  setLabel(v) {
    this.label = v;
    this._onDidChange.fire({ label: v });
  }
  dispose() { this._onDidChange.dispose(); }
}

// ---------------------------------------------------------------------------
// Fake DOM/service hooks, used by both the target class and the fake bases.
// ---------------------------------------------------------------------------
const hooks = {
  createElement(selector) {
    const match = /^([a-zA-Z0-9]+)?((?:\.[\w~-]+)*)$/.exec(selector || '');
    const tag = (match && match[1]) || 'div';
    const classes = match && match[2]
      ? match[2].split('.').filter((s) => s.length > 0)
      : [];
    return makeElement('dollar', tag, classes);
  },
  append(parent, child) {
    parent.appendChild(child);
    env.appends.push([parent.id, child.id]);
    return child;
  },
  addDisposableListener(node, type, handler) {
    node.addListener(type, handler);
    env.listeners.push([node.id, type]);
    return { dispose() {} };
  },
  gestureAddTarget(node) {
    env.gestures.push(node.id);
    return { dispose() {} };
  },
  stopPropagation() {},
  isMacintosh() { return false; },
  isFirefox() { return false; },
  getDefaultHoverDelegate(placement) {
    env.defaultDelegates.push(placement);
    return { name: 'default:' + placement };
  },
  getBaseLayerHoverDelegate() {
    return {
      name: 'base',
      setupManagedHover(delegate, element, content) {
        return hooks.setupManagedHover({ name: 'base' }, element, content);
      },
    };
  },
  setupManagedHover(delegate, element, content) {
    const rec = [marker(delegate), element.id, content];
    env.hovers.push(rec);
    return {
      update(c) { env.hoverUpdates.push(c); },
      hide() {},
      dispose() {},
    };
  },
  createActionRunner() {
    env.runnerCreates++;
    return { name: 'runner', dispose() {} };
  },
  localize(key, message, args) {
    env.localizes.push([key, message, args || []]);
    return message + '!';
  },
  asClassNameArray(icon) {
    env.asClassNameArrays.push(marker(icon));
    return ['codicon', 'codicon-' + marker(icon)];
  },
  newStandardKeyboardEvent(event) {
    const rec = { key: event && event.keybinding, equalsCalls: [], preventedDefault: false, stoppedPropagation: false };
    env.keyEvents.push(rec);
    return {
      equals(k) { rec.equalsCalls.push(k); return k === rec.key; },
      preventDefault() { rec.preventedDefault = true; },
      stopPropagation() { rec.stoppedPropagation = true; },
    };
  },
};

function h(tag, args) {
  const match = /^([\w-]+)?(#([\w-]+))?((?:\.[\w-]+)*)$/.exec(tag || '');
  const el = makeElement('h', (match && match[1]) || 'div', []);
  if (match && match[4]) {
    for (const c of match[4].split('.')) if (c) el.classList.add(c);
  }
  const array = Array.isArray(args) ? args : null;
  for (const child of array || []) {
    if (child && child.root) el.appendChild(child.root);
  }
  return { root: el };
}

class FakeDropdownMenu {
  constructor(container, options) {
    this.container = container;
    this.options = options;
    this.visible = undefined;
    this._menuOptions = undefined;
    this._emitter = new Emitter();
    this.onDidChangeVisibility = this._emitter.event;
    env.dropdowns.push(this);
  }
  get menuOptions() { return this._menuOptions; }
  set menuOptions(v) {
    this._menuOptions = v;
    env.menuOptionSets.push(normMenuOptions(v));
  }
  show() {
    const enabled = this.options.isEnabled ? this.options.isEnabled() : true;
    env.dropdownShows.push(enabled);
    if (enabled && this.visible !== true) {
      this.visible = true;
      this._emitter.fire(true);
    }
  }
  hide() {
    if (this.visible === true) {
      this.visible = false;
      env.dropdownHides++;
      this._emitter.fire(false);
    }
  }
  dispose() {}
}

function createDropdownMenu(container, options) {
  env.dropdownCreates.push([container.id, normDropdownOptions(options)]);
  const menu = new FakeDropdownMenu(container, options);
  const cleanup = options.labelRenderer ? options.labelRenderer(container) : null;
  if (cleanup && typeof cleanup.dispose === 'function') cleanup.dispose();
  return menu;
}

// ---------------------------------------------------------------------------
// Fake base view items. They mirror the headless behaviour of the Dart ports
// `actionViewItems.dart` / `dropdown.dart`, which the 1:1 port extends.
// ---------------------------------------------------------------------------
class FakeBaseActionViewItem extends Disposable {
  constructor(context, action, options) {
    super();
    this.__item = true;
    this._context = jsTruthy(context) ? context : this;
    this._action = action;
    this.options = options || {};
    this.element = null;
    this._customHover = null;
    this._actionRunner = null;
    if (action && action.onDidChange) {
      this.register(action.onDidChange((e) => {
        if (this.element) this.handleActionChangeEvent(e);
      }));
    }
  }
  get action() { return this._action; }
  get actionRunner() {
    if (!this._actionRunner) {
      this._actionRunner = hooks.createActionRunner();
      this.register(this._actionRunner);
    }
    return this._actionRunner;
  }
  set actionRunner(v) { this._actionRunner = v; }
  setActionContext(c) { this._context = c; }
  handleActionChangeEvent(e) {
    if (e.enabled !== undefined) this.updateEnabled();
    if (e.checked !== undefined) this.updateChecked();
    if (e.cssClass !== undefined) this.updateClass();
    if (e.label !== undefined) { this.updateLabel(); this.updateTooltip(); }
    if (e.tooltip !== undefined) this.updateTooltip();
  }
  getTooltip() { return this._action.tooltip || undefined; }
  getHoverContents() { return this.getTooltip(); }
  getHoverOptions() { return null; }
  updateTooltip() {
    const el = this.element;
    if (!el) return;
    const title = this.getHoverContents() || '';
    this.updateAriaLabel();
    if (!this._customHover && title !== '') {
      const delegate = hooks.getDefaultHoverDelegate('element');
      this._customHover = this.register(hooks.setupManagedHover(delegate, el, title, this.getHoverOptions()));
    } else if (this._customHover) {
      this._customHover.update(title, this.getHoverOptions());
    }
  }
  updateAriaLabel() {
    if (this.element) this.element.setAttribute('aria-label', this.getTooltip() || '');
  }
  updateEnabled() {}
  updateLabel() {}
  updateClass() {}
  updateChecked() {}
  render(container) {
    this.element = container;
    this.register(hooks.gestureAddTarget(container));
    const enableDragging = !!this.options.draggable;
    if (enableDragging) hooks.addDisposableListener(container, 'dragstart', () => {});
    hooks.addDisposableListener(container, '-monaco-gesturetap', (e) => this.onClick(e, true));
    hooks.addDisposableListener(container, 'mousedown', (e) => {
      if (!enableDragging) hooks.stopPropagation(e, true);
      if (this._action.enabled && e.button === 0) container.classList.add('active');
    });
    if (hooks.isMacintosh()) {
      hooks.addDisposableListener(container, 'contextmenu', (e) => {
        if (e.button === 0 && e.ctrlKey) this.onClick(e);
      });
    }
    hooks.addDisposableListener(container, 'click', (e) => {
      hooks.stopPropagation(e, true);
      if (!(this.options.isMenu || false)) this.onClick(e);
    });
    hooks.addDisposableListener(container, 'dblclick', (e) => hooks.stopPropagation(e, true));
    for (const type of ['mouseup', 'mouseout']) {
      hooks.addDisposableListener(container, type, (e) => {
        hooks.stopPropagation(e);
        container.classList.remove('active');
      });
    }
  }
  onClick() {}
  focus() {
    const el = this.element;
    if (el) {
      el.tabIndex = 0;
      el.focus();
      el.classList.add('focused');
    }
  }
  isFocused() { return !!this.element && this.element.classList.contains('focused'); }
  blur() {
    const el = this.element;
    if (el) {
      el.blur();
      el.tabIndex = -1;
      el.classList.remove('focused');
    }
  }
  setFocusable(focusable) {
    if (this.element) this.element.tabIndex = focusable ? 0 : -1;
  }
  dispose() {
    super.dispose();
    if (this.element) {
      this.element.removed = true;
      this.element = null;
    }
  }
}

const SeparatorID = 'separator';
class FakeActionViewItem extends FakeBaseActionViewItem {
  constructor(context, action, options) {
    const source = options || {};
    const o = Object.assign({}, source, {
      draggable: source.draggable,
      isMenu: source.isMenu,
      isTabList: source.isTabList,
      useEventAsContext: source.useEventAsContext,
      hoverDelegate: source.hoverDelegate,
      icon: source.icon === undefined ? false : source.icon,
      label: source.label === undefined ? true : source.label,
      keybinding: source.keybinding,
      keybindingNotRenderedWithLabel: source.keybindingNotRenderedWithLabel,
      toggleStyles: source.toggleStyles,
    });
    super(context, action, o);
    this.itemOptions = o;
    this.cssClass = '';
    this.label = null;
  }
  getDefaultAriaRole() {
    if (this.action.id === SeparatorID) return 'presentation';
    if (this.itemOptions.isMenu) return 'menuitem';
    if (this.itemOptions.isTabList) return 'tab';
    return 'button';
  }
  render(container) {
    super.render(container);
    const label = hooks.createElement('a');
    label.classList.add('action-label');
    label.setAttribute('role', this.getDefaultAriaRole());
    this.label = label;
    container.appendChild(label);
    this.updateClass();
    this.updateLabel();
    this.updateTooltip();
    this.updateEnabled();
    this.updateChecked();
  }
  getTooltip() {
    if (this.action.id === SeparatorID) return undefined;
    let title;
    if (this.action.tooltip) title = this.action.tooltip;
    else if (this.action.label) {
      title = this.action.label;
      if (this.itemOptions.keybinding) {
        title = hooks.localize(
          { key: 'titleLabel', comment: ['action title', 'action keybinding'] },
          '{0} ({1})',
          [title, this.itemOptions.keybinding],
        );
      }
    }
    return title;
  }
  updateAriaLabel() {
    if (this.label) this.label.setAttribute('aria-label', this.getTooltip() || '');
  }
  updateLabel() {
    if ((this.itemOptions.label || false) && this.label && this.action.id !== SeparatorID) {
      this.label.textContent = this.action.label;
    }
  }
  updateClass() {
    if (this.cssClass && this.label) {
      for (const name of this.cssClass.split(' ')) this.label.classList.remove(name);
    }
    if (this.action.id === SeparatorID && this.action.cssClass != null) {
      if (this.label) this.label.classList.add(this.action.cssClass);
    } else if (this.itemOptions.icon) {
      this.cssClass = this.action.cssClass;
      if (this.label) {
        this.label.classList.add('codicon');
        if (this.cssClass) {
          for (const name of this.cssClass.split(' ')) this.label.classList.add(name);
        }
      }
      this.updateEnabled();
    } else if (this.label) {
      this.label.classList.remove('codicon');
    }
  }
  updateEnabled() {
    if (this.action.enabled) {
      if (this.label) {
        this.label.removeAttribute('aria-disabled');
        this.label.classList.remove('disabled');
      }
      if (this.element) this.element.classList.remove('disabled');
    } else {
      if (this.label) {
        this.label.setAttribute('aria-disabled', 'true');
        this.label.classList.add('disabled');
      }
      if (this.element) this.element.classList.add('disabled');
    }
  }
  updateChecked() {
    if (!this.label) return;
    if (this.action.checked != null) {
      this.label.classList.toggle('checked', this.action.checked);
      if (this.itemOptions.isTabList) this.label.setAttribute('aria-selected', String(!!this.action.checked));
      else {
        this.label.setAttribute('aria-pressed', String(!!this.action.checked));
        this.label.setAttribute('role', 'button');
      }
    } else {
      this.label.classList.remove('checked');
      this.label.removeAttribute(this.itemOptions.isTabList ? 'aria-selected' : 'aria-pressed');
      this.label.setAttribute('role', this.getDefaultAriaRole());
    }
  }
  focus() {
    if (this.label) {
      this.label.tabIndex = 0;
      this.label.focus();
    }
  }
  isFocused() { return this.label != null && this.label.tabIndex === 0; }
  blur() { if (this.label) this.label.tabIndex = -1; }
  setFocusable(f) { if (this.label) this.label.tabIndex = f ? 0 : -1; }
}

// ---------------------------------------------------------------------------
// Load the real TS module with fake dependencies.
// ---------------------------------------------------------------------------
const code = ts.transpileModule(fs.readFileSync(SRC, 'utf8'), {
  compilerOptions: {
    module: ts.ModuleKind.CommonJS,
    target: ts.ScriptTarget.ES2020,
  },
}).outputText;
const mod = { exports: {} };
new Function('require', 'module', 'exports', code)((id) => {
  const deps = [
    ['nls.js', { localize: hooks.localize }],
    ['actions.js', { Action: FakeAction }],
    ['codicons.js', { Codicon: { dropDownButton: { name: 'drop-down-button' } } }],
    ['event.js', { Emitter }],
    ['keybindings.js', {}],
    ['keyCodes.js', { KeyCode: { LeftArrow: 15, RightArrow: 17 } }],
    ['lifecycle.js', { Disposable, IDisposable: class {} }],
    ['themables.js', { ThemeIcon: { asClassNameArray: hooks.asClassNameArray } }],
    ['contextmenu.js', {}],
    ['dom.js', {
      $: hooks.createElement,
      append: hooks.append,
      addDisposableListener: hooks.addDisposableListener,
      h,
      EventType: { KEY_DOWN: 'keydown' },
    }],
    ['keyboardEvent.js', { StandardKeyboardEvent: function (e) { return hooks.newStandardKeyboardEvent(e); } }],
    ['actionbar.js', {}],
    ['actionViewItems.js', { ActionViewItem: FakeActionViewItem, BaseActionViewItem: FakeBaseActionViewItem }],
    ['contextview.js', { AnchorAlignment: { LEFT: 0 }, contextViewMenuCloseAnimation: { name: 'closeAnim' } }],
    ['hoverDelegate2.js', { getBaseLayerHoverDelegate: hooks.getBaseLayerHoverDelegate }],
    ['hoverDelegateFactory.js', { getDefaultHoverDelegate: hooks.getDefaultHoverDelegate }],
    ['dropdown.css', {}],
    ['dropdown.js', { DropdownMenu: function DropdownMenu(container, options) { return createDropdownMenu(container, options); } }],
  ];
  if (id.includes('dropdown.css')) return {};
  for (const [k, v] of deps) {
    if (id.includes(k)) return v;
  }
  return {};
}, mod, mod.exports);
const { DropdownMenuActionViewItem, ActionWithDropdownActionViewItem } = mod.exports;

// ---------------------------------------------------------------------------
// Per-case fixtures (all close over the freshly reset `env`)
// ---------------------------------------------------------------------------
function makeAction(id, opts = {}) {
  const action = new FakeAction(id, opts.label === undefined ? id : opts.label, opts.cssClass, opts.enabled === undefined ? true : opts.enabled);
  if (opts.tooltip !== undefined) action.tooltip = opts.tooltip;
  if (opts.checked !== undefined) action.checked = opts.checked;
  return action;
}

function makeProvider(ids) {
  return {
    name: 'provider',
    getActions() {
      const result = ids.map((id) => makeAction(id));
      env.getActionsCalls.push(result.map((a) => a.id));
      return result;
    },
  };
}

function makeItem(opts = {}) {
  const action = opts.action || makeAction('a', opts.actionOpts || {});
  const actions = opts.actions === undefined ? [makeAction('x'), makeAction('y')] : opts.actions;
  return new DropdownMenuActionViewItem(
    action,
    opts.provider || actions,
    { name: 'ctxMenu' },
    Object.assign({}, opts.options),
  );
}

function container() {
  return makeElement('container', 'div', []);
}

function snap(item, extra = {}) {
  const dm = item.dropdownMenu;
  const inner = item.dropdownMenuActionViewItem;
  const state = {
    actionItemId: item.actionItem ? item.actionItem.id : null,
    elementId: item.element ? item.element.id : null,
    outerEnabled: item.action.enabled,
    innerEnabled: inner ? inner.action.enabled : null,
    runnerCreates: env.runnerCreates,
    dropdownMenuOptions: dm ? normMenuOptions(dm.menuOptions) : null,
    dropdownVisible: dm ? (dm.visible === undefined ? null : dm.visible) : null,
    innerDropdownVisible: inner && inner.dropdownMenu
      ? (inner.dropdownMenu.visible === undefined ? null : inner.dropdownMenu.visible)
      : null,
    innerFocused: inner ? inner.isFocused() : null,
    outerFocused: item.isFocused(),
    separatorId: null,
    ...extra,
  };
  for (const el of Object.values(env.elements)) {
    if (el.kind === 'h' && el.classList.contains('action-dropdown-item-separator')) {
      state.separatorId = el.id;
      state.separatorProminent = el.classList.contains('prominent');
    }
  }
  return {
    elements: Object.values(env.elements).map(describeElement),
    creates: env.creates,
    appends: env.appends,
    listeners: env.listeners,
    gestures: env.gestures,
    defaultDelegates: env.defaultDelegates,
    hovers: env.hovers,
    hoverUpdates: env.hoverUpdates,
    localizes: env.localizes,
    asClassNameArrays: env.asClassNameArrays,
    actionCreates: env.actionCreates,
    actionSets: env.actionSets,
    dropdownCreates: env.dropdownCreates,
    menuOptionSets: env.menuOptionSets,
    visibilityEvents: env.visibilityEvents,
    dropdownShows: env.dropdownShows,
    dropdownHides: env.dropdownHides,
    getActionsCalls: env.getActionsCalls,
    keyEvents: env.keyEvents,
    anchorAlignments: env.anchorAlignments,
    state,
  };
}

function observeVisibility(item) {
  item.onDidChangeVisibility((v) => env.visibilityEvents.push(v));
}

function fireKey(element, key) {
  const event = { keybinding: key, button: 0, ctrlKey: false };
  element.fire('keydown', event);
  return env.keyEvents[env.keyEvents.length - 1];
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
  await run('renderDefaults', () => {
    const item = makeItem({ actionOpts: { label: 'Open' } });
    const c = container();
    item.render(c);
    observeVisibility(item);
    return snap(item);
  });

  await run('classNamesString', () => {
    const item = makeItem({
      actionOpts: { label: 'Seed' },
      options: { classNames: 'my-action  icon extra' },
    });
    item.render(container());
    return snap(item);
  });

  await run('classNamesArray', () => {
    const item = makeItem({
      actionOpts: { label: '' },
      options: { classNames: ['first', 'second'] },
    });
    item.render(container());
    return snap(item);
  });

  await run('tooltipFromAction', () => {
    const item = makeItem({ actionOpts: { label: 'Label', tooltip: 'Tip' } });
    item.render(container());
    return snap(item);
  });

  await run('tooltipFallbackToLabel', () => {
    const item = makeItem({ actionOpts: { label: 'Fallback' } });
    item.render(container());
    return snap(item);
  });

  await run('visibilityEvents', () => {
    const item = makeItem();
    item.render(container());
    observeVisibility(item);
    item.dropdownMenu._emitter.fire(true);
    item.dropdownMenu._emitter.fire(false);
    return snap(item);
  });

  await run('showEnabled', () => {
    const item = makeItem();
    item.render(container());
    observeVisibility(item);
    item.show();
    return snap(item);
  });

  await run('showDisabled', () => {
    const item = makeItem({ actionOpts: { enabled: false } });
    item.render(container());
    observeVisibility(item);
    item.show();
    return snap(item);
  });

  await run('anchorAlignmentProvider', () => {
    const item = makeItem({
      options: {
        anchorAlignmentProvider: () => {
          env.anchorAlignments.push(3);
          return 3;
        },
      },
    });
    item.render(container());
    // reading the getter is what invokes the provider (as in the real menu)
    void item.dropdownMenu.menuOptions.anchorAlignment;
    return snap(item);
  });

  await run('setActionContextBeforeRender', () => {
    const item = makeItem();
    item.setActionContext('ctx-before');
    item.render(container());
    return snap(item);
  });

  await run('setActionContextAfterRender', () => {
    const item = makeItem();
    item.render(container());
    item.setActionContext('ctx-after');
    return snap(item);
  });

  await run('customActionRunner', () => {
    const runner = { name: 'customRunner', dispose() {} };
    const item = makeItem({ options: { actionRunner: runner } });
    item.render(container());
    return snap(item);
  });

  await run('updateEnabledFromAction', () => {
    const item = makeItem({ actionOpts: { label: 'Toggle' } });
    item.render(container());
    item.action.enabled = false;
    return snap(item);
  });

  await run('keybindingProviderInMenuOptions', () => {
    const item = makeItem({ options: { keybindingProvider: () => null } });
    item.render(container());
    return snap(item);
  });

  await run('actionWithDropdownRender', () => {
    const item = new ActionWithDropdownActionViewItem(
      'outerCtx',
      makeAction('outer', { label: 'Outer' }),
      {
        menuActionsOrProvider: [makeAction('m1'), makeAction('m2')],
        menuActionClassNames: ['prominent'],
      },
      { name: 'ctxMenu' },
    );
    const c = container();
    item.render(c);
    return snap(item);
  });

  await run('actionWithDropdownProviderActions', () => {
    const item = new ActionWithDropdownActionViewItem(
      'outerCtx',
      makeAction('outer', { label: 'Outer' }),
      { menuActionsOrProvider: makeProvider(['p1', 'p2']) },
      { name: 'ctxMenu' },
    );
    const c = container();
    item.render(c);
    item.dropdownMenuActionViewItem.focus();
    fireKey(c, 15); // KeyCode.LeftArrow
    return snap(item);
  });

  await run('actionWithDropdownRightArrow', () => {
    const item = new ActionWithDropdownActionViewItem(
      'outerCtx',
      makeAction('outer', { label: 'Outer' }),
      { menuActionsOrProvider: makeProvider(['p1']) },
      { name: 'ctxMenu' },
    );
    const c = container();
    item.render(c);
    item.focus();
    fireKey(c, 17); // KeyCode.RightArrow
    return snap(item);
  });

  await run('actionWithDropdownNoActions', () => {
    const item = new ActionWithDropdownActionViewItem(
      'outerCtx',
      makeAction('outer', { label: 'Outer' }),
      { menuActionsOrProvider: makeProvider([]) },
      { name: 'ctxMenu' },
    );
    const c = container();
    item.render(c);
    fireKey(c, 15);
    return snap(item);
  });

  await run('actionWithDropdownUpdateEnabled', () => {
    const item = new ActionWithDropdownActionViewItem(
      'outerCtx',
      makeAction('outer', { label: 'Outer' }),
      { menuActionsOrProvider: [makeAction('m1')] },
      { name: 'ctxMenu' },
    );
    item.render(container());
    item.action.enabled = false;
    return snap(item);
  });

  await run('blurAndSetFocusable', () => {
    const item = new ActionWithDropdownActionViewItem(
      'outerCtx',
      makeAction('outer', { label: 'Outer' }),
      { menuActionsOrProvider: [makeAction('m1')] },
      { name: 'ctxMenu' },
    );
    item.render(container());
    item.dropdownMenuActionViewItem.focus();
    item.focus();
    item.blur();
    item.setFocusable(false);
    return snap(item);
  });

  fs.writeFileSync(OUT, JSON.stringify(truth, null, 2));
  console.log('cases:', truth.cases.length);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
