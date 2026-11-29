// Port of vscode/src/vs/base/browser/ui/button/button.ts @bfbf12b (755 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - DOM elements, Emitter/Event, hover delegates, gesture/focus trackers,
//     markdown rendering, theme icons, keyboard events and action services are
//     opaque objects routed through the injectable [ButtonEnvironment] so the
//     flow can be replayed headlessly.
//   - Erased TS interfaces (`IButtonOptions`, `IButtonStyles`, `IButton`,
//     `IContextMenuProvider`, `IActionProvider`) become local carriers.
//   - All classes extend a file-local [ButtonDisposable] carrier mirroring the
//     real `Disposable` base (`register`/`dispose`).
// ---------------------------------------------------------------------------

import '../../../common/color.dart' show Color;

/// 1:1: DOM seams.
typedef ButtonCreateElement = Object Function(String tag);
typedef ButtonClassListAdd = void Function(Object element, List<String> classes);
typedef ButtonClassListRemove = void Function(Object element, List<String> classes);
typedef ButtonClassListToggle = void Function(Object element, String cls, bool force);
typedef ButtonClassListContains = bool Function(Object element, String cls);
typedef ButtonClassListValues = List<String> Function(Object element);
typedef ButtonClassListClear = void Function(Object element);
typedef ButtonSetAttribute = void Function(Object element, String name, String value);
typedef ButtonGetAttribute = Object? Function(Object element, String name);
typedef ButtonSetStyle = void Function(Object element, String name, String? value);
typedef ButtonGetStyle = Object? Function(Object element, String name);
typedef ButtonSetTabIndex = void Function(Object element, int value);
typedef ButtonGetTabIndex = int Function(Object element);
typedef ButtonAppendChild = void Function(Object parent, Object child);
typedef ButtonAppend = void Function(Object parent, List<Object> children);
typedef ButtonRemove = void Function(Object element);
typedef ButtonFocus = void Function(Object element);
typedef ButtonBlur = void Function(Object element);
typedef ButtonIsActiveElement = bool Function(Object element);
typedef ButtonSetTextContent = void Function(Object element, String value);
typedef ButtonGetTextContent = String Function(Object element);
typedef ButtonReset = void Function(Object element, List<Object> children);
typedef ButtonSafeSetInnerHtml = void Function(Object element, String html);

/// 1:1: listener seams.
typedef ButtonAddListener = Object Function(
    Object element, String type, void Function(Object event) handler);
typedef ButtonEventStop = void Function(Object event, [bool? propagate]);

/// 1:1: Emitter seams.
typedef ButtonCreateEmitter = Object Function();
typedef ButtonEmitterFire = void Function(Object emitter, Object? value);
typedef ButtonEmitterSubscribe = Object Function(
    Object emitter, void Function(Object? value) handler);

/// 1:1: focus tracker seams.
typedef ButtonTrackFocus = Object Function(Object element);
typedef ButtonFocusOnDidFocus = Object Function(
    Object tracker, void Function() handler);
typedef ButtonFocusOnDidBlur = Object Function(
    Object tracker, void Function() handler);

/// 1:1: gesture seam.
typedef ButtonGestureAddTarget = Object Function(Object element);

/// 1:1: keyboard event seams.
typedef ButtonCreateKeyboardEvent = Object Function(Object event);
typedef ButtonKeyboardEquals = bool Function(Object keyboardEvent, Object keyCode);

/// 1:1: markdown / label seams.
typedef ButtonRenderAsPlaintext = String Function(Object value);
typedef ButtonRenderLabelWithIcons = List<Object> Function(String text);
typedef ButtonIsMarkdownString = bool Function(Object? value);
typedef ButtonMarkdownStringEqual = bool Function(Object a, Object b);
typedef ButtonRenderMarkdown = Object Function(Object value, Object element);
typedef ButtonRenderedQueryP = Object? Function(Object rendered);
typedef ButtonRenderedDispose = void Function(Object rendered);

/// 1:1: theme icon / codicon seams.
typedef ButtonThemeIconClasses = List<String> Function(Object icon);
typedef ButtonDropDownButton = Object Function();

/// 1:1: hover seams.
typedef ButtonCreateInstantHoverDelegate = Object Function();
typedef ButtonGetDefaultHoverDelegate = Object Function();
typedef ButtonSetupManagedHover = Object Function(
    Object delegate, Object element, String title);
typedef ButtonHoverUpdate = void Function(Object hover, String title);

/// 1:1: action seams.
typedef ButtonToAction = Object Function(
    String id, String label, Object run);

/// 1:1: localize seam.
typedef ButtonLocalize = String Function(String key, String message);

/// 1:1: module environment.
class ButtonEnvironment {
  ButtonEnvironment({
    required this.createElement,
    required this.classListAdd,
    required this.classListRemove,
    required this.classListToggle,
    required this.classListContains,
    required this.classListValues,
    required this.classListClear,
    required this.setAttribute,
    required this.getAttribute,
    required this.setStyle,
    required this.getStyle,
    required this.setTabIndex,
    required this.getTabIndex,
    required this.appendChild,
    required this.append,
    required this.remove,
    required this.focus,
    required this.blur,
    required this.isActiveElement,
    required this.setTextContent,
    required this.getTextContent,
    required this.reset,
    required this.safeSetInnerHtml,
    required this.addListener,
    required this.eventStop,
    required this.createEmitter,
    required this.emitterFire,
    required this.emitterSubscribe,
    required this.trackFocus,
    required this.focusOnDidFocus,
    required this.focusOnDidBlur,
    required this.gestureAddTarget,
    required this.createKeyboardEvent,
    required this.keyboardEquals,
    required this.renderAsPlaintext,
    required this.renderLabelWithIcons,
    required this.isMarkdownString,
    required this.markdownStringEqual,
    required this.renderMarkdown,
    required this.renderedQueryP,
    required this.renderedDispose,
    required this.themeIconClasses,
    required this.dropDownButton,
    required this.createInstantHoverDelegate,
    required this.getDefaultHoverDelegate,
    required this.setupManagedHover,
    required this.hoverUpdate,
    required this.toAction,
    required this.localize,
    required this.clickType,
    required this.tapType,
    required this.keyDownType,
    required this.mouseOverType,
    required this.mouseOutType,
    required this.keyEnter,
    required this.keySpace,
    required this.keyEscape,
    required this.keyUpArrow,
    required this.keyDownArrow,
    required this.keyLeftArrow,
    required this.keyRightArrow,
  });

  final ButtonCreateElement createElement;
  final ButtonClassListAdd classListAdd;
  final ButtonClassListRemove classListRemove;
  final ButtonClassListToggle classListToggle;
  final ButtonClassListContains classListContains;
  final ButtonClassListValues classListValues;
  final ButtonClassListClear classListClear;
  final ButtonSetAttribute setAttribute;
  final ButtonGetAttribute getAttribute;
  final ButtonSetStyle setStyle;
  final ButtonGetStyle getStyle;
  final ButtonSetTabIndex setTabIndex;
  final ButtonGetTabIndex getTabIndex;
  final ButtonAppendChild appendChild;
  final ButtonAppend append;
  final ButtonRemove remove;
  final ButtonFocus focus;
  final ButtonBlur blur;
  final ButtonIsActiveElement isActiveElement;
  final ButtonSetTextContent setTextContent;
  final ButtonGetTextContent getTextContent;
  final ButtonReset reset;
  final ButtonSafeSetInnerHtml safeSetInnerHtml;
  final ButtonAddListener addListener;
  final ButtonEventStop eventStop;
  final ButtonCreateEmitter createEmitter;
  final ButtonEmitterFire emitterFire;
  final ButtonEmitterSubscribe emitterSubscribe;
  final ButtonTrackFocus trackFocus;
  final ButtonFocusOnDidFocus focusOnDidFocus;
  final ButtonFocusOnDidBlur focusOnDidBlur;
  final ButtonGestureAddTarget gestureAddTarget;
  final ButtonCreateKeyboardEvent createKeyboardEvent;
  final ButtonKeyboardEquals keyboardEquals;
  final ButtonRenderAsPlaintext renderAsPlaintext;
  final ButtonRenderLabelWithIcons renderLabelWithIcons;
  final ButtonIsMarkdownString isMarkdownString;
  final ButtonMarkdownStringEqual markdownStringEqual;
  final ButtonRenderMarkdown renderMarkdown;
  final ButtonRenderedQueryP renderedQueryP;
  final ButtonRenderedDispose renderedDispose;
  final ButtonThemeIconClasses themeIconClasses;
  final ButtonDropDownButton dropDownButton;
  final ButtonCreateInstantHoverDelegate createInstantHoverDelegate;
  final ButtonGetDefaultHoverDelegate getDefaultHoverDelegate;
  final ButtonSetupManagedHover setupManagedHover;
  final ButtonHoverUpdate hoverUpdate;
  final ButtonToAction toAction;
  final ButtonLocalize localize;

  final String clickType;
  final String tapType;
  final String keyDownType;
  final String mouseOverType;
  final String mouseOutType;
  final Object keyEnter;
  final Object keySpace;
  final Object keyEscape;
  final Object keyUpArrow;
  final Object keyDownArrow;
  final Object keyLeftArrow;
  final Object keyRightArrow;
}

/// 1:1: module environment (mutable seam used by truth replay).
ButtonEnvironment buttonEnvironment = _defaultButtonEnvironment();

ButtonEnvironment _defaultButtonEnvironment() =>
    throw StateError('buttonEnvironment must be injected by the host');

/// 1:1: `export interface IButtonStyles`.
class IButtonStyles {
  const IButtonStyles({
    required this.buttonBackground,
    required this.buttonHoverBackground,
    required this.buttonForeground,
    required this.buttonSeparator,
    required this.buttonSecondaryBackground,
    required this.buttonSecondaryHoverBackground,
    required this.buttonSecondaryForeground,
    required this.buttonSecondaryBorder,
    required this.buttonBorder,
  });
  final String? buttonBackground;
  final String? buttonHoverBackground;
  final String? buttonForeground;
  final String? buttonSeparator;
  final String? buttonSecondaryBackground;
  final String? buttonSecondaryHoverBackground;
  final String? buttonSecondaryForeground;
  final String? buttonSecondaryBorder;
  final String? buttonBorder;
}

/// 1:1: `export const unthemedButtonStyles`.
final IButtonStyles unthemedButtonStyles = IButtonStyles(
  buttonBackground: '#0E639C',
  buttonHoverBackground: '#006BB3',
  buttonSeparator: Color.white.toString(),
  buttonForeground: Color.white.toString(),
  buttonBorder: null,
  buttonSecondaryBackground: null,
  buttonSecondaryForeground: null,
  buttonSecondaryHoverBackground: null,
  buttonSecondaryBorder: null,
);

/// 1:1: `export interface IButtonOptions`.
class IButtonOptions {
  IButtonOptions({
    this.title,
    this.ariaLabel,
    this.supportIcons,
    this.supportShortLabel,
    this.secondary,
    this.small,
    this.hoverDelegate,
    this.disabled,
    this.buttonBackground,
    this.buttonHoverBackground,
    this.buttonForeground,
    this.buttonSeparator,
    this.buttonSecondaryBackground,
    this.buttonSecondaryHoverBackground,
    this.buttonSecondaryForeground,
    this.buttonSecondaryBorder,
    this.buttonBorder,
  });
  Object? title;
  String? ariaLabel;
  bool? supportIcons;
  bool? supportShortLabel;
  bool? secondary;
  bool? small;
  Object? hoverDelegate;
  bool? disabled;
  String? buttonBackground;
  String? buttonHoverBackground;
  String? buttonForeground;
  String? buttonSeparator;
  String? buttonSecondaryBackground;
  String? buttonSecondaryHoverBackground;
  String? buttonSecondaryForeground;
  String? buttonSecondaryBorder;
  String? buttonBorder;

  IButtonOptions copyWith({
    Object? title,
    bool? supportIcons,
    Object? hoverDelegate,
  }) =>
      IButtonOptions(
        title: title ?? this.title,
        ariaLabel: ariaLabel,
        supportIcons: supportIcons ?? this.supportIcons,
        supportShortLabel: supportShortLabel,
        secondary: secondary,
        small: small,
        hoverDelegate: hoverDelegate ?? this.hoverDelegate,
        disabled: disabled,
        buttonBackground: buttonBackground,
        buttonHoverBackground: buttonHoverBackground,
        buttonForeground: buttonForeground,
        buttonSeparator: buttonSeparator,
        buttonSecondaryBackground: buttonSecondaryBackground,
        buttonSecondaryHoverBackground: buttonSecondaryHoverBackground,
        buttonSecondaryForeground: buttonSecondaryForeground,
        buttonSecondaryBorder: buttonSecondaryBorder,
        buttonBorder: buttonBorder,
      );
}

/// 1:1: file-local disposable carrier.
class ButtonDisposable {
  final List<Object> _disposables = <Object>[];

  T register<T>(T disposable) {
    _disposables.add(disposable as Object);
    return disposable;
  }

  void dispose() {
    for (final Object d in _disposables) {
      (d as dynamic).dispose();
    }
    _disposables.clear();
  }
}

/// 1:1: enum `ButtonBarAlignment`.
class ButtonBarAlignment {
  // ignore: constant_identifier_names
  static const int Horizontal = 0;
  // ignore: constant_identifier_names
  static const int Vertical = 1;
}

/// 1:1: `export class Button extends Disposable implements IButton`.
class Button extends ButtonDisposable {
  Button(this._container, IButtonOptions options) : options = options {
    final ButtonEnvironment env = buttonEnvironment;
    _element = env.createElement('a');
    env.classListAdd(_element, <String>['monaco-button']);
    env.setTabIndex(_element, 0);
    env.setAttribute(_element, 'role', 'button');

    env.classListToggle(_element, 'secondary', options.secondary == true);
    env.classListToggle(_element, 'small', options.small == true);
    final String? background = options.secondary == true
        ? options.buttonSecondaryBackground
        : options.buttonBackground;
    final String? foreground = options.secondary == true
        ? options.buttonSecondaryForeground
        : options.buttonForeground;
    final String? border = options.secondary == true
        ? options.buttonSecondaryBorder
        : options.buttonBorder;

    env.setStyle(_element, 'color', foreground ?? '');
    env.setStyle(_element, 'backgroundColor', background ?? '');
    if (border != null) {
      env.setStyle(_element, 'border', '1px solid $border');
    }

    if (options.supportShortLabel == true) {
      _labelShortElement = env.createElement('div');
      env.classListAdd(_labelShortElement!, <String>['monaco-button-label-short']);
      env.appendChild(_element, _labelShortElement!);
      _labelElement = env.createElement('div');
      env.classListAdd(_labelElement!, <String>['monaco-button-label']);
      env.appendChild(_element, _labelElement!);
      env.classListAdd(_element, <String>['monaco-text-button-with-short-label']);
    }

    if (options.title is String) {
      setTitle(options.title as String);
    }
    if (options.ariaLabel != null) {
      env.setAttribute(_element, 'aria-label', options.ariaLabel!);
    }
    env.appendChild(_container, _element);
    enabled = options.disabled != true;

    register(env.gestureAddTarget(_element));

    for (final String eventType in <String>[env.clickType, env.tapType]) {
      register(env.addListener(_element, eventType, (Object e) {
        if (!enabled) {
          env.eventStop(e);
          return;
        }
        env.emitterFire(_onDidClick, e);
      }));
    }

    register(env.addListener(_element, env.keyDownType, (Object e) {
      final Object event = env.createKeyboardEvent(e);
      bool eventHandled = false;
      if (enabled &&
          (env.keyboardEquals(event, env.keyEnter) ||
              env.keyboardEquals(event, env.keySpace))) {
        env.emitterFire(_onDidClick, e);
        eventHandled = true;
      } else if (env.keyboardEquals(event, env.keyEscape)) {
        env.emitterFire(_onDidEscape, e);
        env.blur(_element);
        eventHandled = true;
      }
      if (eventHandled) {
        env.eventStop(event, true);
      }
    }));

    register(env.addListener(_element, env.mouseOverType, (Object e) {
      if (!env.classListContains(_element, 'disabled')) {
        updateStyles(true);
      }
    }));

    register(env.addListener(_element, env.mouseOutType, (Object e) {
      updateStyles(false);
    }));

    _focusTracker = register(env.trackFocus(_element));
    register(env.focusOnDidFocus(_focusTracker, () {
      if (enabled) updateStyles(true);
    }));
    register(env.focusOnDidBlur(_focusTracker, () {
      if (enabled) updateStyles(false);
    }));
  }

  final Object _container;
  IButtonOptions options;
  late final Object _element;
  Object _label = '';
  Object? _labelElement;
  Object? _labelShortElement;
  Object? _hover;
  bool _hoverStyleApplied = false;
  late final Object _focusTracker;

  late final Object _onDidClick = register(buttonEnvironment.createEmitter());
  Object get onDidClick => _onDidClick;

  late final Object _onDidEscape = register(buttonEnvironment.createEmitter());
  Object get onDidEscape => _onDidEscape;

  @override
  void dispose() {
    super.dispose();
    buttonEnvironment.remove(_element);
  }

  List<Object> getContentElements(String content) {
    final List<Object> elements = <Object>[];
    for (final Object segment in buttonEnvironment.renderLabelWithIcons(content)) {
      if (segment is String) {
        final String s = segment.trim();
        if (s.isEmpty) continue;
        final Object node = buttonEnvironment.createElement('span');
        buttonEnvironment.setTextContent(node, s);
        elements.add(node);
      } else {
        elements.add(segment);
      }
    }
    return elements;
  }

  void updateStyles(bool hover) {
    final ButtonEnvironment env = buttonEnvironment;
    String? background;
    String? foreground;
    String? border;
    if (options.secondary == true) {
      background = hover
          ? options.buttonSecondaryHoverBackground
          : options.buttonSecondaryBackground;
      foreground = options.buttonSecondaryForeground;
      border = options.buttonSecondaryBorder;
    } else {
      background = hover ? options.buttonHoverBackground : options.buttonBackground;
      foreground = options.buttonForeground;
      border = options.buttonBorder;
    }
    env.setStyle(_element, 'backgroundColor', background ?? '');
    env.setStyle(_element, 'color', foreground ?? '');
    env.setStyle(_element, 'border', border != null ? '1px solid $border' : '');
    _hoverStyleApplied = hover;
  }

  Object get element => _element;

  set label(Object value) {
    final ButtonEnvironment env = buttonEnvironment;
    if (_label == value) return;
    if (env.isMarkdownString(_label) &&
        env.isMarkdownString(value) &&
        env.markdownStringEqual(_label, value)) {
      return;
    }
    env.classListAdd(_element, <String>['monaco-text-button']);
    final Object labelElement =
        options.supportShortLabel == true ? _labelElement! : _element;
    if (env.isMarkdownString(value)) {
      final Object rendered = env.renderMarkdown(value, env.createElement('span'));
      Object? root = env.renderedQueryP(rendered);
      env.renderedDispose(rendered);
      if (root != null) {
        env.safeSetInnerHtml(labelElement, root as String);
      } else {
        env.reset(labelElement, <Object>[]);
      }
    } else {
      if (options.supportIcons == true) {
        env.reset(labelElement, getContentElements(value as String));
      } else {
        env.setTextContent(labelElement, value as String);
      }
    }
    String title = '';
    if (options.title is String) {
      title = options.title as String;
    } else if (options.title != null) {
      title = env.renderAsPlaintext(value);
    }
    setTitle(title);
    _setAriaLabel();
    _label = value;
  }

  Object get label => _label;

  set labelShort(String value) {
    if (options.supportShortLabel != true || _labelShortElement == null) return;
    if (options.supportIcons == true) {
      buttonEnvironment.reset(_labelShortElement!, getContentElements(value));
    } else {
      buttonEnvironment.setTextContent(_labelShortElement!, value);
    }
  }

  void _setAriaLabel() {
    final ButtonEnvironment env = buttonEnvironment;
    if (options.ariaLabel != null) {
      env.setAttribute(_element, 'aria-label', options.ariaLabel!);
    } else if (options.title is String) {
      env.setAttribute(_element, 'aria-label', options.title as String);
    }
  }

  set icon(Object value) {
    final ButtonEnvironment env = buttonEnvironment;
    _setAriaLabel();
    final List<String> oldIcons = env
        .classListValues(_element)
        .where((String item) => item.startsWith('codicon-'))
        .toList();
    env.classListRemove(_element, oldIcons);
    env.classListAdd(_element, env.themeIconClasses(value));
  }

  set enabled(bool value) {
    final ButtonEnvironment env = buttonEnvironment;
    if (value) {
      env.classListRemove(_element, <String>['disabled']);
      env.setAttribute(_element, 'aria-disabled', 'false');
      env.setTabIndex(_element, 0);
    } else {
      env.classListAdd(_element, <String>['disabled']);
      env.setAttribute(_element, 'aria-disabled', 'true');
      if (_hoverStyleApplied) {
        updateStyles(false);
      }
    }
  }

  bool get enabled => !buttonEnvironment.classListContains(_element, 'disabled');

  set secondary(bool value) {
    final ButtonEnvironment env = buttonEnvironment;
    env.classListToggle(_element, 'secondary', value);
    options.secondary = value;
    updateStyles(false);
  }

  set checked(bool value) {
    final ButtonEnvironment env = buttonEnvironment;
    if (value) {
      env.classListAdd(_element, <String>['checked']);
      env.setAttribute(_element, 'aria-pressed', 'true');
    } else {
      env.classListRemove(_element, <String>['checked']);
      env.setAttribute(_element, 'aria-pressed', 'false');
    }
  }

  bool get checked => buttonEnvironment.classListContains(_element, 'checked');

  void setTitle(String title) {
    final ButtonEnvironment env = buttonEnvironment;
    if (_hover == null && title.isNotEmpty) {
      _hover = register(env.setupManagedHover(
        options.hoverDelegate ?? env.getDefaultHoverDelegate(),
        _element,
        title,
      ));
    } else if (_hover != null) {
      env.hoverUpdate(_hover!, title);
    }
  }

  void setAriaLabel(String ariaLabel) =>
      buttonEnvironment.setAttribute(_element, 'aria-label', ariaLabel);

  void focus() => buttonEnvironment.focus(_element);
  bool hasFocus() => buttonEnvironment.isActiveElement(_element);
}

/// 1:1: `export class ButtonWithDropdown extends Disposable implements IButton`.
class ButtonWithDropdown extends ButtonDisposable {
  ButtonWithDropdown(this._container, this._options) {
    final ButtonEnvironment env = buttonEnvironment;
    element = env.createElement('div');
    env.classListAdd(element, <String>['monaco-button-dropdown']);
    env.appendChild(_container, element);

    if (_options.hoverDelegate == null) {
      _options = _options.copyWith(
        hoverDelegate: register(env.createInstantHoverDelegate()) as Object?,
      );
    }

    primaryButton = register(Button(element, _options));
    register(env.emitterSubscribe(primaryButton.onDidClick, (Object? e) {
      env.emitterFire(_onDidClick, e);
    }));
    action = env.toAction(
      'primaryAction',
      env.renderAsPlaintext(primaryButton.label),
      () => env.emitterFire(_onDidClick, null),
    );

    separatorContainer = env.createElement('div');
    env.classListAdd(separatorContainer, <String>['monaco-button-dropdown-separator']);
    separator = env.createElement('div');
    env.appendChild(separatorContainer, separator);
    env.appendChild(element, separatorContainer);

    final String? border = _options.secondary == true
        ? _options.buttonSecondaryBorder
        : _options.buttonBorder;
    if (border != null) {
      env.setStyle(separatorContainer, 'borderTop', '1px solid $border');
      env.setStyle(separatorContainer, 'borderBottom', '1px solid $border');
    }
    final String? buttonBackground = _options.secondary == true
        ? _options.buttonSecondaryBackground
        : _options.buttonBackground;
    env.setStyle(separatorContainer, 'backgroundColor', buttonBackground ?? '');
    env.setStyle(separator, 'backgroundColor', _options.buttonSeparator ?? '');

    dropdownButton = register(Button(element, _options.copyWith(
      title: env.localize('button dropdown more actions', 'More Actions...'),
      supportIcons: true,
    )));
    env.setAttribute(dropdownButton.element, 'aria-haspopup', 'true');
    env.setAttribute(dropdownButton.element, 'aria-expanded', 'false');
    env.classListAdd(dropdownButton.element, <String>['monaco-dropdown-button']);
    dropdownButton.icon = env.dropDownButton();
    register(env.emitterSubscribe(dropdownButton.onDidClick, (Object? e) {
      env.setAttribute(dropdownButton.element, 'aria-expanded', 'true');
    }));
  }

  final Object _container;
  IButtonOptions _options;
  late final Button primaryButton;
  late final Object action;
  late final Button dropdownButton;
  late final Object separatorContainer;
  late final Object separator;
  late final Object element;

  late final Object _onDidClick = register(buttonEnvironment.createEmitter());
  Object get onDidClick => _onDidClick;

  @override
  void dispose() {
    super.dispose();
    buttonEnvironment.remove(element);
  }

  set label(String value) {
    primaryButton.label = value;
    (action as dynamic).label = value;
  }

  set icon(Object value) => primaryButton.icon = value;

  set enabled(bool value) {
    primaryButton.enabled = value;
    dropdownButton.enabled = value;
    buttonEnvironment.classListToggle(element, 'disabled', !value);
  }

  bool get enabled => primaryButton.enabled;
  set checked(bool value) => primaryButton.checked = value;
  bool get checked => primaryButton.checked;
  void setTitle(String title) => primaryButton.setTitle(title);
  void setAriaLabel(String ariaLabel) => primaryButton.setAriaLabel(ariaLabel);
  void focus() => primaryButton.focus();
  bool hasFocus() =>
      primaryButton.hasFocus() || dropdownButton.hasFocus();
}

/// 1:1: `export class ButtonWithDescription implements IButtonWithDescription`.
class ButtonWithDescription {
  ButtonWithDescription(this._container, this.options) {
    final ButtonEnvironment env = buttonEnvironment;
    _element = env.createElement('div');
    env.classListAdd(_element, <String>['monaco-description-button']);
    _button = Button(_element, options);
    _descriptionElement = env.createElement('div');
    env.classListAdd(_descriptionElement, <String>['monaco-button-description']);
    env.appendChild(_element, _descriptionElement);
    env.appendChild(_container, _element);
  }

  final Object _container;
  final IButtonOptions options;
  late final Button _button;
  late final Object _element;
  late final Object _descriptionElement;

  Object get onDidClick => _button.onDidClick;
  Object get element => _element;
  set label(Object value) => _button.label = value;
  set icon(Object value) => _button.icon = value;
  bool get enabled => _button.enabled;
  set enabled(bool value) => _button.enabled = value;
  bool get checked => _button.checked;
  set checked(bool value) => _button.checked = value;
  void setTitle(String title) => _button.setTitle(title);
  void setAriaLabel(String ariaLabel) => _button.setAriaLabel(ariaLabel);
  void focus() => _button.focus();
  bool hasFocus() => _button.hasFocus();
  void dispose() => _button.dispose();

  set description(String value) {
    if (options.supportIcons == true) {
      buttonEnvironment.reset(
          _descriptionElement, buttonEnvironment.renderLabelWithIcons(value));
    } else {
      buttonEnvironment.setTextContent(_descriptionElement, value);
    }
  }
}

/// 1:1: `export class ButtonBar`.
class ButtonBar {
  ButtonBar(this._container, [this.options]);

  final Object _container;
  final Map<String, Object?>? options;
  final List<Object> _buttons = <Object>[];
  final List<Object> _buttonStore = <Object>[];

  void dispose() {
    for (final Object d in _buttonStore) {
      (d as dynamic).dispose();
    }
    _buttonStore.clear();
  }

  List<Object> get buttons => _buttons;

  void clear() {
    _buttonStore.clear();
    _buttons.clear();
  }

  Object addButton(IButtonOptions opts) {
    final Button b = Button(_container, opts);
    _buttonStore.add(b);
    _pushButton(b);
    return b;
  }

  Object addButtonWithDescription(IButtonOptions opts) {
    final ButtonWithDescription b = ButtonWithDescription(_container, opts);
    _buttonStore.add(b);
    _pushButton(b);
    return b;
  }

  Object addButtonWithDropdown(IButtonOptions opts) {
    final ButtonWithDropdown b = ButtonWithDropdown(_container, opts);
    _buttonStore.add(b);
    _pushButton(b);
    return b;
  }

  void _pushButton(Object button) {
    final ButtonEnvironment env = buttonEnvironment;
    _buttons.add(button);
    final int index = _buttons.length - 1;
    _buttonStore.add(env.addListener((button as dynamic).element, env.keyDownType, (Object e) {
      final Object event = env.createKeyboardEvent(e);
      bool eventHandled = true;
      final bool vertical =
          options?['alignment'] == ButtonBarAlignment.Vertical;
      int? buttonIndexToFocus;
      if (env.keyboardEquals(
          event, vertical ? env.keyUpArrow : env.keyLeftArrow)) {
        buttonIndexToFocus = index > 0 ? index - 1 : _buttons.length - 1;
      } else if (env.keyboardEquals(
          event, vertical ? env.keyDownArrow : env.keyRightArrow)) {
        buttonIndexToFocus = index == _buttons.length - 1 ? 0 : index + 1;
      } else {
        eventHandled = false;
      }
      if (eventHandled && buttonIndexToFocus is int) {
        (_buttons[buttonIndexToFocus] as dynamic).focus();
        env.eventStop(e, true);
      }
    }));
  }
}

/// 1:1: `export class ButtonWithIcon extends Button`.
class ButtonWithIcon extends Button {
  ButtonWithIcon(Object container, IButtonOptions options)
      : super(container, options) {
    final ButtonEnvironment env = buttonEnvironment;
    if (options.supportShortLabel == true) {
      throw StateError('ButtonWithIcon does not support short labels');
    }
    env.classListAdd(element, <String>['monaco-icon-button']);
    _iconElement = env.createElement('');
    _mdlabelElement = env.createElement('.monaco-button-mdlabel');
    env.append(element, <Object>[_iconElement, _mdlabelElement]);
  }

  late final Object _iconElement;
  late final Object _mdlabelElement;

  Object get labelElement => _mdlabelElement;
  Object get iconElement => _iconElement;

  @override
  set label(Object value) {
    final ButtonEnvironment env = buttonEnvironment;
    if (identical(label, value)) return;
    if (env.isMarkdownString(label) &&
        env.isMarkdownString(value) &&
        env.markdownStringEqual(label, value)) {
      return;
    }
    env.classListAdd(element, <String>['monaco-text-button']);
    if (env.isMarkdownString(value)) {
      final Object rendered = env.renderMarkdown(value, env.createElement('span'));
      Object? root = env.renderedQueryP(rendered);
      env.renderedDispose(rendered);
      if (root != null) {
        env.safeSetInnerHtml(_mdlabelElement, root as String);
      } else {
        env.reset(_mdlabelElement, <Object>[]);
      }
    } else {
      if (options.supportIcons == true) {
        env.reset(_mdlabelElement, getContentElements(value as String));
      } else {
        env.setTextContent(_mdlabelElement, value as String);
      }
    }
    String title = '';
    if (options.title is String) {
      title = options.title as String;
    } else if (options.title != null) {
      title = env.renderAsPlaintext(value);
    }
    setTitle(title);
    _setAriaLabel();
    // Store the label through the base field.
    super.label = value;
  }

  @override
  set icon(Object value) {
    final ButtonEnvironment env = buttonEnvironment;
    env.classListClear(_iconElement);
    env.classListAdd(_iconElement, env.themeIconClasses(value));
    _setAriaLabel();
  }
}
