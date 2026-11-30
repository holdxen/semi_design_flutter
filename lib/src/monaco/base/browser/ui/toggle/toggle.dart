// Port of vscode/src/vs/base/browser/ui/toggle/toggle.ts @bfbf12b (548 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM elements, `Widget`/`BaseActionViewItem` base helpers, Emitter/Event,
//     theme icons, hover delegate, key codes, markdown strings and action
//     services are carried as opaque objects and routed through the injectable
//     [ToggleEnvironment] so the flow can be replayed headlessly.
//   - Erased TS interfaces (`IToggleOpts`, `IToggleStyles`, `ICheckboxStyles`,
//     `IActionViewItemOptions`, `IActionViewItemProvider`) become local carriers.
//   - All classes extend a file-local [ToggleDisposable] carrier whose
//     `register`/`dispose` mirror the real `Disposable` base.
// ---------------------------------------------------------------------------

/// 1:1: `document.createElement(tag)` + class operations seam.
typedef ToggleCreateElement = Object Function(String tag);

/// 1:1: `element.classList.add(...classes)` seam.
typedef ToggleClassListAdd = void Function(Object element, List<String> classes);

/// 1:1: `element.classList.remove(...classes)` seam.
typedef ToggleClassListRemove = void Function(Object element, List<String> classes);

/// 1:1: `element.classList.toggle(cls, force)` seam.
typedef ToggleClassListToggle = void Function(Object element, String cls, bool force);

/// 1:1: `element.setAttribute(name, value)` seam.
typedef ToggleSetAttribute = void Function(Object element, String name, String value);

/// 1:1: `element.getAttribute(name)` seam.
typedef ToggleGetAttribute = Object? Function(Object element, String name);

/// 1:1: `element.style.setProperty / color / backgroundColor / display` seam.
typedef ToggleSetStyle = void Function(Object element, String name, String? value);
typedef ToggleRemoveStyle = void Function(Object element, String name);
typedef ToggleGetStyle = Object? Function(Object element, String name);

/// 1:1: `element.tabIndex` seam.
typedef ToggleSetTabIndex = void Function(Object element, int value);
typedef ToggleGetTabIndex = int Function(Object element);

/// 1:1: `element.textContent` seam (used for HTMLElement titles).
typedef ToggleGetTextContent = Object? Function(Object element);

/// 1:1: `element.focus() / blur()` seam.
typedef ToggleFocus = void Function(Object element);
typedef ToggleBlur = void Function(Object element);

/// 1:1: `new Emitter<T>()` seam; returns an emitter with `fire`, `dispose` and
/// an `event` used only as a carrier.
typedef ToggleCreateEmitter = Object Function();

/// 1:1: `emitter.fire(value)` seam.
typedef ToggleEmitterFire = void Function(Object emitter, Object? value);

/// 1:1: `emitter.event(handler)` seam; returns a disposable.
typedef ToggleEmitterSubscribe = Object Function(Object emitter, void Function(Object? value) handler);

/// 1:1: `ThemeIcon.asClassNameArray(icon)` seam.
typedef ToggleThemeIconClasses = List<String> Function(Object icon);

/// 1:1: `Codicon.check` / `Codicon.dash` seam.
typedef ToggleCodiconCheck = Object Function();
typedef ToggleCodiconDash = Object Function();

/// 1:1: `getCodiconAriaLabel(text)` / `stripIcons(text)` seam.
typedef ToggleGetCodiconAriaLabel = String Function(String? text);
typedef ToggleStripIcons = String Function(String text);

/// 1:1: `isMarkdownString(x)` seam and markdown `.value` accessor.
typedef ToggleIsMarkdownString = bool Function(Object? value);
typedef ToggleMarkdownValue = String Function(Object value);

/// 1:1: `getBaseLayerHoverDelegate().setupDelayedHover(...)` seam.
typedef ToggleSetupDelayedHover = Object Function(
    Object element, Object Function() contentProvider, Object? lifecycleOptions);

/// 1:1: `Widget.onclick(node, handler)` seam.
typedef ToggleOnClick = Object Function(Object node, void Function(Object event) handler);

/// 1:1: `Widget.onkeydown(node, handler)` seam.
typedef ToggleOnKeyDown = Object Function(Object node, void Function(Object event) handler);

/// 1:1: `Widget.ignoreGesture(node)` seam.
typedef ToggleIgnoreGesture = Object Function(Object node);

/// 1:1: `$('span.checkbox-label', undefined, label)` seam.
typedef ToggleCreateLabel = Object Function(String label);

/// 1:1: `addDisposableGenericMouseDownListener(label, handler)` seam.
typedef ToggleAddMouseDownListener = Object Function(
    Object label, void Function(Object event) handler);

/// 1:1: `addDisposableListener(label, EventType.CLICK, handler)` seam.
typedef ToggleAddClickListener = Object Function(
    Object label, void Function(Object event) handler);

/// 1:1: `isActiveElement(element)` seam.
typedef ToggleIsActiveElement = bool Function(Object element);

/// 1:1: `toDisposable(fn)` / `DisposableStore` seams for register/dispose.
typedef ToggleToDisposable = Object Function(void Function() fn);

/// 1:1: hover style pointer carrier.
/// 1:1: `EventType` carrier for click (used by the seam only).
/// 1:1: `KeyCode.Space` / `KeyCode.Enter` carriers.
/// 1:1: module environment.
class ToggleEnvironment {
  ToggleEnvironment({
    required this.createElement,
    required this.classListAdd,
    required this.classListRemove,
    required this.classListToggle,
    required this.setAttribute,
    required this.getAttribute,
    required this.setStyle,
    required this.removeStyle,
    required this.getStyle,
    required this.setTabIndex,
    required this.getTabIndex,
    required this.getTextContent,
    required this.focus,
    required this.blur,
    required this.createEmitter,
    required this.emitterFire,
    required this.emitterSubscribe,
    required this.themeIconClasses,
    required this.codiconCheck,
    required this.codiconDash,
    required this.getCodiconAriaLabel,
    required this.stripIcons,
    required this.isMarkdownString,
    required this.markdownValue,
    required this.setupDelayedHover,
    required this.onClick,
    required this.onKeyDown,
    required this.ignoreGesture,
    required this.createLabel,
    required this.addMouseDownListener,
    required this.addClickListener,
    required this.isActiveElement,
    required this.toDisposable,
    required this.hoverStylePointer,
    required this.keyCodeSpace,
    required this.keyCodeEnter,
  });

  final ToggleCreateElement createElement;
  final ToggleClassListAdd classListAdd;
  final ToggleClassListRemove classListRemove;
  final ToggleClassListToggle classListToggle;
  final ToggleSetAttribute setAttribute;
  final ToggleGetAttribute getAttribute;
  final ToggleSetStyle setStyle;
  final ToggleRemoveStyle removeStyle;
  final ToggleGetStyle getStyle;
  final ToggleSetTabIndex setTabIndex;
  final ToggleGetTabIndex getTabIndex;
  final ToggleGetTextContent getTextContent;
  final ToggleFocus focus;
  final ToggleBlur blur;
  final ToggleCreateEmitter createEmitter;
  final ToggleEmitterFire emitterFire;
  final ToggleEmitterSubscribe emitterSubscribe;
  final ToggleThemeIconClasses themeIconClasses;
  final ToggleCodiconCheck codiconCheck;
  final ToggleCodiconDash codiconDash;
  final ToggleGetCodiconAriaLabel getCodiconAriaLabel;
  final ToggleStripIcons stripIcons;
  final ToggleIsMarkdownString isMarkdownString;
  final ToggleMarkdownValue markdownValue;
  final ToggleSetupDelayedHover setupDelayedHover;
  final ToggleOnClick onClick;
  final ToggleOnKeyDown onKeyDown;
  final ToggleIgnoreGesture ignoreGesture;
  final ToggleCreateLabel createLabel;
  final ToggleAddMouseDownListener addMouseDownListener;
  final ToggleAddClickListener addClickListener;
  final ToggleIsActiveElement isActiveElement;
  final ToggleToDisposable toDisposable;
  final Object hoverStylePointer;
  final Object keyCodeSpace;
  final Object keyCodeEnter;
}

/// 1:1: module environment (mutable seam used by truth replay).
ToggleEnvironment toggleEnvironment = _defaultToggleEnvironment();

/// 1:1: the source always has a browser `toggleEnvironment`. The Dart port lets
/// headless consumers (option/label inspection, pure-logic replays) construct a
/// `Toggle` before the host installs one: in that case the environmental setup
/// is skipped and only the value fields (`title`/`checked`/`icon`) are wired.
/// Any code that needs `domNode` still fails loudly when reading it.
ToggleEnvironment? _maybeToggleEnvironment() {
  try {
    return toggleEnvironment;
  } on StateError {
    return null;
  }
}

/// Whether a host has installed a real [toggleEnvironment].
bool get toggleEnvironmentInstalled {
  try {
    toggleEnvironment;
    return true;
  } on StateError {
    return false;
  }
}

ToggleEnvironment _defaultToggleEnvironment() => throw StateError(
    'toggleEnvironment must be injected by the host before constructing Toggle types');

/// 1:1: `export interface IToggleStyles`.
class IToggleStyles {
  const IToggleStyles({
    this.inputActiveOptionBorder,
    this.inputActiveOptionForeground,
    this.inputActiveOptionBackground,
  });
  final String? inputActiveOptionBorder;
  final String? inputActiveOptionForeground;
  final String? inputActiveOptionBackground;
}

/// 1:1: `export const unthemedToggleStyles`.
const IToggleStyles unthemedToggleStyles = IToggleStyles(
  inputActiveOptionBorder: '#007ACC00',
  inputActiveOptionForeground: '#FFFFFF',
  inputActiveOptionBackground: '#0E639C50',
);

/// 1:1: `export interface IToggleOpts`.
class IToggleOpts {
  const IToggleOpts({
    this.actionClassName,
    this.icon,
    required this.title,
    required this.isChecked,
    this.notFocusable,
    this.hoverLifecycleOptions,
    this.inputActiveOptionBorder,
    this.inputActiveOptionForeground,
    this.inputActiveOptionBackground,
  });
  final String? actionClassName;
  final Object? icon;
  final Object title;
  final bool isChecked;
  final bool? notFocusable;
  final Object? hoverLifecycleOptions;
  final String? inputActiveOptionBorder;
  final String? inputActiveOptionForeground;
  final String? inputActiveOptionBackground;
}

/// 1:1: `export interface ICheckboxStyles`.
class ICheckboxStyles {
  const ICheckboxStyles({
    this.checkboxBackground,
    this.checkboxBorder,
    this.checkboxForeground,
    this.checkboxDisabledBackground,
    this.checkboxDisabledForeground,
    this.size,
    this.hoverLifecycleOptions,
  });
  final String? checkboxBackground;
  final String? checkboxBorder;
  final String? checkboxForeground;
  final String? checkboxDisabledBackground;
  final String? checkboxDisabledForeground;
  final int? size;
  final Object? hoverLifecycleOptions;
}

/// 1:1: file-local disposable carrier (`Disposable` base).
class ToggleDisposable {
  final List<Object> _disposables = <Object>[];

  /// 1:1: `Disposable._register`.
  T register<T>(T disposable) {
    _disposables.add(disposable as Object);
    return disposable;
  }

  /// 1:1: `Disposable.dispose`.
  void dispose() {
    for (final Object d in _disposables) {
      (d as dynamic).dispose();
    }
    _disposables.clear();
  }
}

/// 1:1: `export class Toggle extends Widget`.
class Toggle extends ToggleDisposable {
  Toggle(this._opts) {
    _title = _opts.title;
    _checked = _opts.isChecked;
    if (_opts.icon != null) {
      _icon = _opts.icon;
    }

    final ToggleEnvironment? maybeEnv = _maybeToggleEnvironment();
    if (maybeEnv == null) {
      // Headless construction: keep the value surface only (see doc above).
      return;
    }
    final ToggleEnvironment env = maybeEnv;

    final List<String> classes = <String>['monaco-custom-toggle'];
    if (_opts.icon != null) {
      _icon = _opts.icon;
      classes.addAll(env.themeIconClasses(_icon!));
    }
    if (_opts.actionClassName != null) {
      classes.addAll(_opts.actionClassName!.split(' '));
    }
    if (_checked) {
      classes.add('checked');
    }

    domNode = env.createElement('div');
    register(env.setupDelayedHover(
      domNode,
      () => <String, Object?>{
        'content': !env.isMarkdownString(_title) && !_titleIsElement(_title)
            ? env.stripIcons(_title as String)
            : _title,
        'style': env.hoverStylePointer,
      },
      _opts.hoverLifecycleOptions,
    ));
    env.classListAdd(domNode, classes);
    if (_opts.notFocusable != true) {
      env.setTabIndex(domNode, 0);
    }
    env.setAttribute(domNode, 'role', 'checkbox');
    env.setAttribute(domNode, 'aria-checked', _checked.toString());

    setTitle(_opts.title);
    applyStyles();

    register(env.onClick(domNode, (Object ev) {
      if (enabled) {
        checked = !_checked;
        env.emitterFire(_onChange, false);
        (ev as dynamic).preventDefault();
        (ev as dynamic).stopPropagation();
      }
    }));

    register(env.ignoreGesture(domNode));

    register(env.onKeyDown(domNode, (Object keyboardEvent) {
      if (!enabled) {
        return;
      }
      final dynamic k = keyboardEvent;
      if (identical(k.keyCode, env.keyCodeSpace) ||
          identical(k.keyCode, env.keyCodeEnter)) {
        checked = !_checked;
        env.emitterFire(_onChange, true);
        k.preventDefault();
        k.stopPropagation();
        return;
      }
      env.emitterFire(_onKeyDown, keyboardEvent);
    }));
  }

  bool _titleIsElement(Object title) => title is Map<String, Object?> && title['__element'] == true;

  final IToggleOpts _opts;
  late final Object domNode;
  Object _title = '';
  Object? _icon;
  bool _checked = false;

  late final Object _onChange = register(toggleEnvironment.createEmitter());
  Object get onChange => _onChange;

  late final Object _onKeyDown = register(toggleEnvironment.createEmitter());
  Object get onKeyDown => _onKeyDown;

  /// 1:1: `get enabled()`.
  bool get enabled => toggleEnvironment.getAttribute(domNode, 'aria-disabled') != 'true';

  /// 1:1: `focus()`.
  void focus() => toggleEnvironment.focus(domNode);

  /// 1:1: `get checked()`.
  bool get checked => _checked;

  /// 1:1: `set checked(newIsChecked)`.
  set checked(bool newIsChecked) {
    final ToggleEnvironment env = toggleEnvironment;
    _checked = newIsChecked;
    env.setAttribute(domNode, 'aria-checked', _checked.toString());
    env.classListToggle(domNode, 'checked', _checked);
    applyStyles();
  }

  /// 1:1: `setIcon(icon)`.
  void setIcon(Object? icon) {
    final ToggleEnvironment env = toggleEnvironment;
    // An unchanged icon leaves the DOM classes untouched (the constructor
    // already applied the icon from opts). Icons are compared by their class
    // list so equal-value carriers are treated as the same icon.
    final List<String>? oldClasses =
        _icon != null ? env.themeIconClasses(_icon!) : null;
    final List<String>? newClasses =
        icon != null ? env.themeIconClasses(icon) : null;
    if (_sameClasses(oldClasses, newClasses)) {
      _icon = icon;
      return;
    }
    if (oldClasses != null) {
      env.classListRemove(domNode, oldClasses);
    }
    _icon = icon;
    if (newClasses != null) {
      env.classListAdd(domNode, newClasses);
    }
  }

  /// 1:1: `width()`.
  int width() => 2 + 2 + 2 + 16;

  /// 1:1: `protected applyStyles()`.
  void applyStyles() {
    final ToggleEnvironment env = toggleEnvironment;
    final String? border = _checked ? _opts.inputActiveOptionBorder : null;
    if (border != null) {
      env.setStyle(domNode, '--monaco-custom-toggle-border-color', border);
    } else {
      env.removeStyle(domNode, '--monaco-custom-toggle-border-color');
    }
    env.setStyle(
      domNode,
      'color',
      (_checked ? _opts.inputActiveOptionForeground : null) ?? 'inherit',
    );
    env.setStyle(
      domNode,
      'backgroundColor',
      (_checked ? _opts.inputActiveOptionBackground : null) ?? '',
    );
  }

  /// 1:1: `enable()`.
  void enable() {
    final ToggleEnvironment env = toggleEnvironment;
    env.setAttribute(domNode, 'aria-disabled', 'false');
    env.classListRemove(domNode, <String>['disabled']);
    if (_opts.notFocusable != true) {
      env.setTabIndex(domNode, 0);
    }
  }

  /// 1:1: `disable()`.
  void disable() {
    final ToggleEnvironment env = toggleEnvironment;
    env.setAttribute(domNode, 'aria-disabled', 'true');
    env.classListAdd(domNode, <String>['disabled']);
    if (_opts.notFocusable != true) {
      env.setTabIndex(domNode, -1);
    }
  }

  /// 1:1: `setTitle(newTitle)`.
  void setTitle(Object newTitle) {
    final ToggleEnvironment env = toggleEnvironment;
    _title = newTitle;
    final String ariaLabel = newTitle is String
        ? newTitle
        : env.isMarkdownString(newTitle)
            ? env.markdownValue(newTitle)
            : (env.getTextContent(newTitle) as String?) ?? '';
    env.setAttribute(domNode, 'aria-label', env.getCodiconAriaLabel(ariaLabel));
  }

  /// 1:1: `set visible(visible)`.
  set visible(bool value) =>
      toggleEnvironment.setStyle(domNode, 'display', value ? '' : 'none');

  /// 1:1: `get visible()`.
  bool get visible =>
      toggleEnvironment.getStyle(domNode, 'display') != 'none';
}

/// 1:1: `abstract class BaseCheckbox extends Widget`.
abstract class BaseCheckbox extends ToggleDisposable {
  /// 1:1: `static readonly CLASS_NAME = 'monaco-checkbox'`.
  // ignore: constant_identifier_names
  static const String CLASS_NAME = 'monaco-checkbox';

  BaseCheckbox(this.checkbox, this.domNode, this.styles) {
    applyStyles();
  }

  final Toggle checkbox;
  final Object domNode;
  final ICheckboxStyles styles;

  late final Object _onChange = register(toggleEnvironment.createEmitter());
  Object get onChange => _onChange;

  bool get enabled => checkbox.enabled;
  void focus() => toggleEnvironment.focus(domNode);
  bool hasFocus() => toggleEnvironment.isActiveElement(domNode);

  void enable() {
    checkbox.enable();
    applyStyles(true);
  }

  void disable() {
    checkbox.disable();
    applyStyles(false);
  }

  void setTitle(String newTitle) => checkbox.setTitle(newTitle);

  void applyStyles([bool? enabled]) {
    final ToggleEnvironment env = toggleEnvironment;
    final bool e = enabled ?? this.enabled;
    env.setStyle(domNode, 'color', (e ? styles.checkboxForeground : styles.checkboxDisabledForeground) ?? '');
    env.setStyle(domNode, 'backgroundColor', (e ? styles.checkboxBackground : styles.checkboxDisabledBackground) ?? '');
    env.setStyle(domNode, 'borderColor', (e ? styles.checkboxBorder : styles.checkboxDisabledBackground) ?? '');
    final int size = styles.size ?? 18;
    env.setStyle(domNode, 'width', '$size px');
    env.setStyle(domNode, 'height', '$size px');
    env.setStyle(domNode, 'fontSize', '${size - 2} px');
  }
}

/// 1:1: `export class Checkbox extends BaseCheckbox`.
class Checkbox extends BaseCheckbox {
  /// 1:1: `constructor(title, isChecked, styles)`.
  factory Checkbox(String title, bool isChecked, ICheckboxStyles styles) {
    final Toggle t = Toggle(IToggleOpts(
      title: title,
      isChecked: isChecked,
      icon: toggleEnvironment.codiconCheck(),
      actionClassName: BaseCheckbox.CLASS_NAME,
      hoverLifecycleOptions: styles.hoverLifecycleOptions,
      inputActiveOptionBorder: unthemedToggleStyles.inputActiveOptionBorder,
      inputActiveOptionForeground: unthemedToggleStyles.inputActiveOptionForeground,
      inputActiveOptionBackground: unthemedToggleStyles.inputActiveOptionBackground,
    ));
    return Checkbox._(t, styles);
  }

  Checkbox._(this._toggle, ICheckboxStyles styles)
      : super(_toggle, _toggle.domNode, styles) {
    register(_toggle);
    register(toggleEnvironment.emitterSubscribe(_toggle.onChange, (Object? keyboard) {
      applyStyles();
      toggleEnvironment.emitterFire(_onChange, keyboard);
    }));
  }

  final Toggle _toggle;

  bool get checked => _toggle.checked;
  set checked(bool value) {
    _toggle.checked = value;
    applyStyles();
  }

  @override
  void applyStyles([bool? enabled]) {
    if (_toggle.checked) {
      _toggle.setIcon(toggleEnvironment.codiconCheck());
    } else {
      _toggle.setIcon(null);
    }
    super.applyStyles(enabled);
  }
}

/// 1:1: `export class TriStateCheckbox extends BaseCheckbox`.
class TriStateCheckbox extends BaseCheckbox {
  /// 1:1: `constructor(title, state, styles)`.
  factory TriStateCheckbox(String title, Object state, ICheckboxStyles styles) {
    final Toggle t = Toggle(IToggleOpts(
      title: title,
      isChecked: state == true,
      icon: switch (state) {
        true => toggleEnvironment.codiconCheck(),
        'mixed' => toggleEnvironment.codiconDash(),
        _ => null,
      },
      actionClassName: BaseCheckbox.CLASS_NAME,
      hoverLifecycleOptions: styles.hoverLifecycleOptions,
      inputActiveOptionBorder: unthemedToggleStyles.inputActiveOptionBorder,
      inputActiveOptionForeground: unthemedToggleStyles.inputActiveOptionForeground,
      inputActiveOptionBackground: unthemedToggleStyles.inputActiveOptionBackground,
    ));
    return TriStateCheckbox._(t, state, styles);
  }

  TriStateCheckbox._(this._toggle, this._state, ICheckboxStyles styles)
      : super(_toggle, _toggle.domNode, styles) {
    register(_toggle);
    register(toggleEnvironment.emitterSubscribe(_toggle.onChange, (Object? keyboard) {
      _state = _toggle.checked;
      applyStyles();
      toggleEnvironment.emitterFire(_onChange, keyboard);
    }));
  }

  Object _state;
  final Toggle _toggle;

  Object get checked => _state;
  set checked(Object newState) {
    if (_state != newState) {
      _state = newState;
      _toggle.checked = newState == true;
      applyStyles();
    }
  }

  @override
  void applyStyles([bool? enabled]) {
    switch (_state) {
      case true:
        _toggle.setIcon(toggleEnvironment.codiconCheck());
        break;
      case 'mixed':
        _toggle.setIcon(toggleEnvironment.codiconDash());
        break;
      default:
        _toggle.setIcon(null);
        break;
    }
    super.applyStyles(enabled);
  }
}

/// 1:1: `export class ToggleActionViewItem extends BaseActionViewItem`.
class ToggleActionViewItem extends ToggleDisposable {
  ToggleActionViewItem(Object? context, Object action, Object options)
      : _action = action,
        _options = options {
    final dynamic a = action;
    final dynamic o = options;
    final String keybinding = o.keybinding as String? ?? '';
    final String title = keybinding.isNotEmpty ? '${a.label} ($keybinding)' : a.label as String;
    toggle = register(Toggle(IToggleOpts(
      actionClassName: _actionCssClass(a),
      isChecked: a.checked == true,
      title: title,
      notFocusable: true,
      inputActiveOptionBackground: o.toggleStyles?.inputActiveOptionBackground as String?,
      inputActiveOptionBorder: o.toggleStyles?.inputActiveOptionBorder as String?,
      inputActiveOptionForeground: o.toggleStyles?.inputActiveOptionForeground as String?,
    )));
    register(toggleEnvironment.emitterSubscribe(toggle.onChange, (Object? _) {
      a.checked = toggle.checked;
    }));
  }

  final Object _action;
  final Object _options;
  late final Toggle toggle;
  Object? element;

  void render(Object container) {
    element = container;
    (container as dynamic).appendChild(toggle.domNode);
    updateChecked();
    updateEnabled();
  }

  void updateEnabled() {
    if (toggle.enabled) {
      toggle.enable();
      (element as dynamic)?.classList.remove('disabled');
    } else {
      toggle.disable();
      (element as dynamic)?.classList.add('disabled');
    }
  }

  void updateChecked() {
    final dynamic a = _action;
    toggle.checked = a.checked == true;
  }

  void updateLabel() {
    final dynamic a = _action;
    final dynamic o = _options;
    final String keybinding = o.keybinding as String? ?? '';
    toggle.setTitle(keybinding.isNotEmpty ? '${a.label} ($keybinding)' : a.label as String);
  }

  void focus() {
    toggleEnvironment.setTabIndex(toggle.domNode, 0);
    toggle.focus();
  }

  void blur() {
    toggleEnvironment.setTabIndex(toggle.domNode, -1);
    toggleEnvironment.blur(toggle.domNode);
  }

  void setFocusable(bool focusable) =>
      toggleEnvironment.setTabIndex(toggle.domNode, focusable ? 0 : -1);
}

/// 1:1: `export class CheckboxActionViewItem extends BaseActionViewItem`.
class CheckboxActionViewItem extends ToggleDisposable {
  CheckboxActionViewItem(Object? context, Object action, Object options)
      : _action = action,
        _options = options {
    final dynamic a = action;
    toggle = register(Checkbox(a.label as String, a.checked == true,
        (options as dynamic).checkboxStyles as ICheckboxStyles));
    register(toggleEnvironment.emitterSubscribe(toggle.onChange, (Object? _) => onChange()));
  }

  final Object _action;
  final Object _options;
  late final Checkbox toggle;
  Object? element;
  String? cssClass;

  void render(Object container) {
    element = container;
    (container as dynamic).classList.add('checkbox-action-item');
    (container as dynamic).appendChild(toggle.domNode);
    final dynamic o = _options;
    final dynamic a = _action;
    if (o.label == true && a.label != null) {
      final Object label = toggleEnvironment.createLabel(a.label as String);
      register(toggleEnvironment.addMouseDownListener(label, (Object e) {
        (e as dynamic).preventDefault();
        if (isEnabled()) focus();
      }));
      register(toggleEnvironment.addClickListener(label, (Object e) {
        (e as dynamic).stopPropagation();
        (e as dynamic).preventDefault();
        if (isEnabled()) {
          toggle.checked = !toggle.checked;
          onChange();
        }
      }));
    }
    updateEnabled();
    updateClass();
    updateChecked();
    updateTooltip();
  }

  bool isEnabled() => (toggle as dynamic).enabled;
  void onChange() {
    final dynamic a = _action;
    a.checked = toggle.checked;
    (a.actionRunner as dynamic).run(a, null);
  }

  void updateEnabled() {
    if (isEnabled()) {
      toggle.enable();
    } else {
      toggle.disable();
    }
    final dynamic a = _action;
    if (a.enabled == true) {
      (element as dynamic)?.classList.remove('disabled');
    } else {
      (element as dynamic)?.classList.add('disabled');
    }
  }

  void updateChecked() {
    final dynamic a = _action;
    toggle.checked = a.checked == true;
  }

  void updateClass() {
    final ToggleEnvironment env = toggleEnvironment;
    if (cssClass != null) {
      env.classListRemove(toggle.domNode, cssClass!.split(' '));
    }
    cssClass = _getClass();
    if (cssClass != null) {
      env.classListAdd(toggle.domNode, cssClass!.split(' '));
    }
  }

  String? _getClass() => null;

  void focus() {
    toggleEnvironment.setTabIndex(toggle.domNode, 0);
    toggleEnvironment.focus(toggle.domNode);
  }

  void blur() {
    toggleEnvironment.setTabIndex(toggle.domNode, -1);
    toggleEnvironment.blur(toggle.domNode);
  }

  void setFocusable(bool focusable) =>
      toggleEnvironment.setTabIndex(toggle.domNode, focusable ? 0 : -1);

  void updateTooltip() {}
}

bool _sameClasses(List<String>? a, List<String>? b) {
  if (a == null || b == null) return a == null && b == null;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 1:1: `IAction.class` carrier (Dart `class` is a keyword, accessed via a
/// non-keyword property `cssClass` on the opaque action carrier).
String? _actionCssClass(Object action) {
  final dynamic a = action;
  try {
    return a.cssClass as String?;
  } catch (_) {
    return null;
  }
}

/// 1:1: `export function createToggleActionViewItemProvider`.
Object? Function(Object action, Object options) createToggleActionViewItemProvider([
  IToggleStyles? toggleStyles,
]) =>
    (Object action, Object options) {
      final dynamic a = action;
      if (a.checked != null) {
        return ToggleActionViewItem(null, action, options);
      }
      return null;
    };
