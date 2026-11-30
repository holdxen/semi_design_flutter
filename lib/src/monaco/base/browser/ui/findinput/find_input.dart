// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/findinput/findInput.ts @bfbf12b
// (416 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * DOM (`document.createElement`, `classList`, `appendChild`,
//     `style.display`, keyboard/input/mouse listeners, `compositionstart`/
//     `compositionend`) goes through [FindInputHost] (default no-op), so the
//     toggle/validation/IMM state stays headless.
//   * `HistoryInputBox` is the already-ported class (batch925); toggles come
//     from `findInputToggles.dart`, `navigateToggles` from the same module.
//   * `IAction` / `IActionViewItemProvider` / `IToggleStyles` / `IInputBoxStyles`
//     are structural carriers (the source's interfaces are erased).
// ---------------------------------------------------------------------------

import '../../../common/actions.dart' show IAction;
import '../../../common/event.dart' show Emitter, Event;
import '../../../common/history.dart' show IHistory;
import '../../../common/lifecycle.dart'
    show DisposableStore, MutableDisposable;
import '../inputbox/input_box.dart'
    show
        HistoryInputBox,
        IHistoryInputOptions,
        IInputBoxStyles,
        IInputValidationOptions,
        InputBoxHost,
        InputBoxMessage;
import '../toggle/toggle.dart' show IToggleStyles, Toggle;
import '../widget.dart' show Widget;
import './find_input_toggles.dart'
    show
        CaseSensitiveToggle,
        IFindInputToggleOpts,
        RegexToggle,
        WholeWordsToggle;

/// 1:1: `IFindInputEvent`.
class IFindInputEvent {
  const IFindInputEvent({required this.fromCompositionEnd});

  final bool fromCompositionEnd;
}

/// 1:1: `IFindInputOptions`.
class IFindInputOptions {
  const IFindInputOptions({
    this.placeholder,
    this.width,
    this.validation,
    required this.label,
    this.flexibleHeight,
    this.flexibleWidth,
    this.flexibleMaxHeight,
    this.showCommonFindToggles,
    this.appendCaseSensitiveLabel,
    this.appendWholeWordsLabel,
    this.appendRegexLabel,
    this.additionalToggles,
    this.actions,
    this.actionViewItemProvider,
    this.showHistoryHint,
    this.toggleStyles,
    this.inputBoxStyles,
    this.history,
    this.hoverLifecycleOptions,
    this.hideHoverOnValueChange,
  });

  final String? placeholder;
  final num? width;
  final InputInputValidator? validation;
  final String label;
  final bool? flexibleHeight;
  final bool? flexibleWidth;
  final num? flexibleMaxHeight;
  final bool? showCommonFindToggles;
  final String? appendCaseSensitiveLabel;
  final String? appendWholeWordsLabel;
  final String? appendRegexLabel;
  final List<Toggle>? additionalToggles;
  final List<IAction>? actions;
  final Object? actionViewItemProvider;
  final bool Function()? showHistoryHint;
  final IToggleStyles? toggleStyles;
  final IInputBoxStyles? inputBoxStyles;
  final IHistory<String>? history;
  final Object? hoverLifecycleOptions;
  final bool? hideHoverOnValueChange;
}

/// The source's `IInputValidator` shape (`(value) => IMessage | null`).
typedef InputInputValidator = InputBoxMessage? Function(String value);

/// Host hooks for the DOM surface of [FindInput].
class FindInputHost {
  const FindInputHost({
    this.navigateTogglesImpl,
    this.createElement,
    this.classListAdd,
    this.classListRemove,
    this.append,
    this.setDisplay,
    this.addListener,
    this.addKeyboardListener,
    this.inputBoxHost = const InputBoxHost(),
    this.toggleWidth,
  });

  final Object? Function(String selector)? createElement;
  final void Function(Object? element, String className)? classListAdd;
  final void Function(Object? element, String className)? classListRemove;
  final void Function(Object? parent, Object? child)? append;
  final void Function(Object? element, String value)? setDisplay;
  final Object? Function(Object? element, String type, void Function(dynamic) handler)?
      addListener;

  /// 1:1: `this.onkeydown(element, handler)` (the Widget keyboard helper).
  final Object? Function(Object? element, void Function(dynamic) handler)?
      addKeyboardListener;

  /// 1:1: `navigateToggles(event, container, getToggleDomNodes, focusInput)`.
  /// 1:1: `navigateToggles(event, domNode, getToggleDomNodes, focusInput)`
  /// (the ported helper additionally takes the module environment).
  final void Function(dynamic event, Object? container,
          List<Object?> Function() getToggleDomNodes, void Function() focusInput)?
      navigateTogglesImpl;

  final InputBoxHost inputBoxHost;

  /// 1:1: `toggle.width()` (the ported `Toggle` has no widget measurement).
  final num Function(Toggle toggle)? toggleWidth;
}

/// The toggle's `onChange`/`onKeyDown` handlers of the source. The ported
/// `Toggle` exposes emitters as `Object`, so the handlers are kept here and the
/// host binds them to the emitters.
class _FindToggleCallbacks {
  const _FindToggleCallbacks({required this.onChange, this.onKeyDown});

  final void Function(bool viaKeyboard) onChange;
  final void Function(dynamic e)? onKeyDown;
}

/// 1:1: `FindInput extends Widget`.
class FindInput extends Widget {
  FindInput(
    Object? parent,
    Object? contextViewProvider, {
    required IFindInputOptions options,
    FindInputHost host = const FindInputHost(),
  }) : super() {
    _host = host;
    _placeholder = options.placeholder ?? '';
    _validation = options.validation;
    _label = options.label;
    _showCommonFindToggles = options.showCommonFindToggles == true;

    final String appendCaseSensitiveLabel = options.appendCaseSensitiveLabel ?? '';
    final String appendWholeWordsLabel = options.appendWholeWordsLabel ?? '';
    final String appendRegexLabel = options.appendRegexLabel ?? '';
    final bool flexibleHeight = options.flexibleHeight == true;
    final bool flexibleWidth = options.flexibleWidth == true;
    final num? flexibleMaxHeight = options.flexibleMaxHeight;

    domNode = _host.createElement?.call('div');
    _host.classListAdd?.call(domNode, 'monaco-findInput');

    inputBox = HistoryInputBox(
      domNode,
      contextViewProvider,
      options: IHistoryInputOptions(
        placeholder: _placeholder,
        ariaLabel: _label,
        validationOptions: IInputValidationOptions(validation: _validation),
        showHistoryHint: options.showHistoryHint,
        flexibleHeight: flexibleHeight,
        flexibleWidth: flexibleWidth,
        flexibleMaxHeight: flexibleMaxHeight,
        inputBoxStyles: options.inputBoxStyles ?? const IInputBoxStyles(),
        history: options.history,
        actions: options.actions?.cast<Object?>(),
        actionViewItemProvider: options.actionViewItemProvider,
        hideHoverOnValueChange: options.hideHoverOnValueChange,
      ),
      host: _host.inputBoxHost,
    );

    if (_showCommonFindToggles) {
      final Object hoverLifecycleOptions =
          options.hoverLifecycleOptions ?? <String, Object?>{'groupId': 'find-input'};
      final IToggleStyles toggleStyles =
          options.toggleStyles ?? const IToggleStyles();

      _regex = RegexToggle(IFindInputToggleOpts(
        appendTitle: appendRegexLabel,
        isChecked: false,
        hoverLifecycleOptions: hoverLifecycleOptions,
        inputActiveOptionBorder: toggleStyles.inputActiveOptionBorder,
        inputActiveOptionForeground: toggleStyles.inputActiveOptionForeground,
        inputActiveOptionBackground: toggleStyles.inputActiveOptionBackground,
      ));
      _regexCallbacks = _FindToggleCallbacks(
        onChange: (bool viaKeyboard) {
          _onDidOptionChange.fire(viaKeyboard);
          if (!viaKeyboard && _fixFocusOnOptionClickEnabled) {
            inputBox.focus();
          }
          validate();
        },
        onKeyDown: (dynamic e) => _onRegexKeyDown.fire(e),
      );

      _wholeWords = WholeWordsToggle(IFindInputToggleOpts(
        appendTitle: appendWholeWordsLabel,
        isChecked: false,
        hoverLifecycleOptions: hoverLifecycleOptions,
        inputActiveOptionBorder: toggleStyles.inputActiveOptionBorder,
        inputActiveOptionForeground: toggleStyles.inputActiveOptionForeground,
        inputActiveOptionBackground: toggleStyles.inputActiveOptionBackground,
      ));
      _wholeWordsCallbacks = _FindToggleCallbacks(
        onChange: (bool viaKeyboard) {
          _onDidOptionChange.fire(viaKeyboard);
          if (!viaKeyboard && _fixFocusOnOptionClickEnabled) {
            inputBox.focus();
          }
          validate();
        },
      );

      _caseSensitive = CaseSensitiveToggle(IFindInputToggleOpts(
        appendTitle: appendCaseSensitiveLabel,
        isChecked: false,
        hoverLifecycleOptions: hoverLifecycleOptions,
        inputActiveOptionBorder: toggleStyles.inputActiveOptionBorder,
        inputActiveOptionForeground: toggleStyles.inputActiveOptionForeground,
        inputActiveOptionBackground: toggleStyles.inputActiveOptionBackground,
      ));
      _caseSensitiveCallbacks = _FindToggleCallbacks(
        onChange: (bool viaKeyboard) {
          _onDidOptionChange.fire(viaKeyboard);
          if (!viaKeyboard && _fixFocusOnOptionClickEnabled) {
            inputBox.focus();
          }
          validate();
        },
        onKeyDown: (dynamic e) => _onCaseSensitiveKeyDown.fire(e),
      );

      // Arrow-Key support to navigate between options
      _host.addKeyboardListener?.call(domNode, (dynamic event) {
        _host.navigateTogglesImpl
            ?.call(event, domNode, getToggleDomNodes, () => inputBox.focus());
      });
    }

    controls = _host.createElement?.call('div');
    _host.classListAdd?.call(controls, 'controls');
    _host.setDisplay?.call(controls, _showCommonFindToggles ? '' : 'none');
    if (_caseSensitive != null) {
      _host.append?.call(controls, _caseSensitive!.domNode);
    }
    if (_wholeWords != null) {
      _host.append?.call(controls, _wholeWords!.domNode);
    }
    if (_regex != null) {
      _host.append?.call(controls, _regex!.domNode);
    }

    setAdditionalToggles(options.additionalToggles);

    _host.append?.call(domNode, controls);

    if (parent != null) {
      _host.append?.call(parent, domNode);
    }

    _host.addListener?.call(inputBox.inputElement, 'compositionstart', (dynamic e) {
      _imeSessionInProgress = true;
    });
    _host.addListener?.call(inputBox.inputElement, 'compositionend', (dynamic e) {
      _imeSessionInProgress = false;
      _onInput.fire(const IFindInputEvent(fromCompositionEnd: true));
    });

    _host.addKeyboardListener?.call(
        inputBox.inputElement, (dynamic e) => keyDownEmitter.fire(e));
    _host.addKeyboardListener?.call(
        inputBox.inputElement, (dynamic e) => _onKeyUp.fire(e));
    _host.addListener?.call(inputBox.inputElement, 'input',
        (dynamic e) => _onInput.fire(const IFindInputEvent(fromCompositionEnd: false)));
    _host.addListener?.call(
        inputBox.inputElement, 'mousedown', (dynamic e) => _onMouseDown.fire(e));
  }

  /// 1:1: `static readonly OPTION_CHANGE`.
  static const String OPTION_CHANGE = 'optionChange';

  late final FindInputHost _host;
  late String _placeholder;
  InputInputValidator? _validation;
  late String _label;
  late final bool _showCommonFindToggles;
  bool _fixFocusOnOptionClickEnabled = true;
  bool _imeSessionInProgress = false;
  final MutableDisposable _additionalTogglesDisposables = MutableDisposable();

  Object? controls;
  RegexToggle? _regex;
  _FindToggleCallbacks? _regexCallbacks;
  _FindToggleCallbacks? _wholeWordsCallbacks;
  _FindToggleCallbacks? _caseSensitiveCallbacks;
  WholeWordsToggle? _wholeWords;
  CaseSensitiveToggle? _caseSensitive;
  List<Toggle> additionalToggles = <Toggle>[];
  Object? domNode;
  late final HistoryInputBox inputBox;

  final Emitter<bool> _onDidOptionChange = Emitter<bool>();
  Event<bool> get onDidOptionChange => _onDidOptionChange.event;

  final Emitter<dynamic> _onKeyDown = Emitter<dynamic>();
  Event<dynamic> get onKeyDown => _onKeyDown.event;

  final Emitter<dynamic> _onMouseDown = Emitter<dynamic>();
  Event<dynamic> get onMouseDown => _onMouseDown.event;

  final Emitter<IFindInputEvent> _onInput = Emitter<IFindInputEvent>();
  Event<IFindInputEvent> get onInput => _onInput.event;

  /// 1:1: `onKeyDown` (Widget already declares an `onKeyDown` helper, so the
  /// event is exposed as `onKeyDownEvent`).
  final Emitter<dynamic> keyDownEmitter = Emitter<dynamic>();
  Event<dynamic> get onKeyDownEvent => keyDownEmitter.event;

  final Emitter<dynamic> _onKeyUp = Emitter<dynamic>();
  Event<dynamic> get onKeyUp => _onKeyUp.event;

  final Emitter<dynamic> _onCaseSensitiveKeyDown = Emitter<dynamic>();
  Event<dynamic> get onCaseSensitiveKeyDown => _onCaseSensitiveKeyDown.event;

  final Emitter<dynamic> _onRegexKeyDown = Emitter<dynamic>();
  Event<dynamic> get onRegexKeyDown => _onRegexKeyDown.event;

  /// 1:1: `isImeSessionInProgress`.
  bool get isImeSessionInProgress => _imeSessionInProgress;

  /// 1:1: `onDidChange`.
  Event<String> get onDidChange => inputBox.onDidChange;

  /// 1:1: `layout(style)`.
  void layout(Map<String, bool> style) {
    inputBox.layout();
    updateInputBoxPadding(_collapsedFindWidget(style));
  }

  static bool _collapsedFindWidget(Map<String, bool> style) =>
      style['collapsedFindWidget'] == true;

  /// 1:1: `enable()`.
  void enable() {
    _host.classListRemove?.call(domNode, 'disabled');
    inputBox.enable();
    _regex?.enable();
    _wholeWords?.enable();
    _caseSensitive?.enable();

    for (final Toggle toggle in additionalToggles) {
      toggle.enable();
    }
  }

  /// 1:1: `disable()`.
  void disable() {
    _host.classListAdd?.call(domNode, 'disabled');
    inputBox.disable();
    _regex?.disable();
    _wholeWords?.disable();
    _caseSensitive?.disable();

    for (final Toggle toggle in additionalToggles) {
      toggle.disable();
    }
  }

  /// 1:1: `setFocusInputOnOptionClick(value)`.
  void setFocusInputOnOptionClick(bool value) {
    _fixFocusOnOptionClickEnabled = value;
  }

  /// 1:1: `setEnabled(enabled)`.
  void setEnabled(bool enabled) {
    if (enabled) {
      enable();
    } else {
      disable();
    }
  }

  /// 1:1: `setAdditionalToggles(toggles)`.
  void setAdditionalToggles(List<Toggle>? toggles) {
    for (final Toggle currentToggle in additionalToggles) {
      (currentToggle.domNode as dynamic)?.remove?.call();
    }
    additionalToggles = <Toggle>[];
    _additionalTogglesDisposables.value = DisposableStore();

    for (final Toggle toggle in toggles ?? <Toggle>[]) {
      _host.append?.call(controls, toggle.domNode);



      additionalToggles.add(toggle);
    }

    if (additionalToggles.isNotEmpty) {
      _host.setDisplay?.call(controls, '');
    }

    updateInputBoxPadding();
  }

  /// Test/replay seam: the source's `regex.onChange`/`onKeyDown` handlers.
  _FindToggleCallbacks? get regexCallbacks => _regexCallbacks;
  _FindToggleCallbacks? get wholeWordsCallbacks => _wholeWordsCallbacks;
  _FindToggleCallbacks? get caseSensitiveCallbacks => _caseSensitiveCallbacks;

  /// 1:1: `getToggleDomNodes()`.
  List<Object?> getToggleDomNodes() {
    final List<Object?> nodes = <Object?>[];
    if (_caseSensitive != null) {
      nodes.add(_caseSensitive!.domNode);
    }
    if (_wholeWords != null) {
      nodes.add(_wholeWords!.domNode);
    }
    if (_regex != null) {
      nodes.add(_regex!.domNode);
    }
    for (final Toggle toggle in additionalToggles) {
      nodes.add(toggle.domNode);
    }
    return nodes;
  }

  /// 1:1: `setActions(actions, provider)`.
  void setActions(List<IAction>? actions, [Object? actionViewItemProvider]) {
    inputBox.setActions(actions, actionViewItemProvider);
    updateInputBoxPadding();
  }

  /// 1:1: `updateInputBoxPadding(controlsHidden = false)`.
  void updateInputBoxPadding([bool controlsHidden = false]) {
    final FindInputHost host = _host;
    final num togglesWidth = controlsHidden
        ? 0
        : ((_caseSensitive != null ? host.toggleWidth?.call(_caseSensitive!) ?? 0 : 0) +
            (_wholeWords != null ? host.toggleWidth?.call(_wholeWords!) ?? 0 : 0) +
            (_regex != null ? host.toggleWidth?.call(_regex!) ?? 0 : 0)) +
            additionalToggles.fold<num>(
                0, (num r, Toggle t) => r + (host.toggleWidth?.call(t) ?? 0));
    inputBox.paddingRight = togglesWidth + tilesActionsWidth();
  }

  num tilesActionsWidth() => inputBox.actionsWidth;

  /// 1:1: `clear()`.
  void clear() {
    _clearValidation();
    setValue('');
    focus();
  }

  /// 1:1: `getValue()` / `setValue(value)`.
  String getValue() => inputBox.value;

  void setValue(String value) {
    if (inputBox.value != value) {
      inputBox.value = value;
    }
  }

  /// 1:1: `onSearchSubmit()`.
  void onSearchSubmit() {
    inputBox.addToHistory();
  }

  /// 1:1: `select()` / `focus()`.
  void select() => inputBox.select$();

  void focus() => inputBox.focus();

  /// 1:1: `get/setCaseSensitive`.
  bool getCaseSensitive() => _caseSensitive?.checked ?? false;

  void setCaseSensitive(bool value) {
    _caseSensitive?.checked = value;
  }

  /// 1:1: `get/setWholeWords`.
  bool getWholeWords() => _wholeWords?.checked ?? false;

  void setWholeWords(bool value) {
    _wholeWords?.checked = value;
  }

  /// 1:1: `get/setRegex`.
  bool getRegex() => _regex?.checked ?? false;

  void setRegex(bool value) {
    _regex?.checked = value;
    validate();
  }

  /// 1:1: `focusOnCaseSensitive()` / `focusOnRegex()`.
  void focusOnCaseSensitive() => _caseSensitive?.focus();

  void focusOnRegex() => _regex?.focus();

  int _lastHighlightFindOptions = 0;

  /// 1:1: `highlightFindOptions()`.
  void highlightFindOptions() {
    _host.classListRemove
        ?.call(domNode, 'highlight-$_lastHighlightFindOptions');
    _lastHighlightFindOptions = 1 - _lastHighlightFindOptions;
    _host.classListAdd?.call(domNode, 'highlight-$_lastHighlightFindOptions');
  }

  /// 1:1: `validate()`.
  void validate() => inputBox.validate();

  /// 1:1: `showMessage(message)` / `clearMessage()`.
  void showMessage(InputBoxMessage message) => inputBox.showMessage(message);

  void clearMessage() => inputBox.hideMessage();

  void _clearValidation() => inputBox.hideMessage();

  @override
  void dispose() {
    _onDidOptionChange.dispose();
    keyDownEmitter.dispose();
    _onMouseDown.dispose();
    _onInput.dispose();
    _onKeyUp.dispose();
    _onCaseSensitiveKeyDown.dispose();
    _onRegexKeyDown.dispose();
    super.dispose();
  }
}


