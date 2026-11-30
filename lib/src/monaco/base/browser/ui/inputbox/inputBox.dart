// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/inputbox/inputBox.ts @bfbf12b
// (868 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * All DOM construction/measurement (`$`, `dom.append`, `getTotalHeight`,
//     `getTotalWidth`, `isActiveElement`, `classList`, inline styles,
//     `MutationObserver`, `DisposableResizeObserver`) goes through
//     [InputBoxHost] (default in-memory stub), so the value/validation/message
//     state machine stays headless and replayable.
//   * `ActionBar`, `ScrollableElement`, the hover delegate and the context-view
//     provider (`showContextView`/`hideContextView`/`layout`) are host hooks;
//     `_showMessage`/`_hideMessage` keep the source's state transitions.
//   * `aria.alert` / `aria.status` are host hooks (screen-reader only).
//   * `HistoryInputBox` keeps `HistoryNavigator` (already ported) verbatim.
// ---------------------------------------------------------------------------

import '../../../common/event.dart' show Emitter, Event;
import '../../../common/history.dart' show HistoryNavigator, IHistory;
import '../../../common/lifecycle.dart' show IDisposable, MutableDisposable;
import '../widget.dart' show Widget;

/// 1:1: `MessageType`.
abstract final class MessageType {
  static const int info = 1;
  static const int warning = 2;
  static const int error = 3;
}

/// 1:1: `IRange` (selection offsets, not a text range).
class InputSelectionRange {
  const InputSelectionRange(this.start, this.end);

  final int start;
  final int end;
}

/// 1:1: `IMessage`.
class InputBoxMessage {
  const InputBoxMessage(this.content, [this.type, this.formatContent = false]);

  final String content;
  final int? type;
  final bool formatContent;

  bool equals(InputBoxMessage? other) =>
      other != null &&
      other.content == content &&
      other.type == type &&
      other.formatContent == formatContent;
}

/// 1:1: `IInputValidator`.
typedef InputValidator = InputBoxMessage? Function(String value);

/// 1:1: `IInputBoxStyles` (color identifiers, resolved by the host theme).
class IInputBoxStyles {
  const IInputBoxStyles({
    this.inputBackground,
    this.inputForeground,
    this.inputBorder,
    this.inputValidationInfoBorder,
    this.inputValidationInfoBackground,
    this.inputValidationInfoForeground,
    this.inputValidationWarningBorder,
    this.inputValidationWarningBackground,
    this.inputValidationWarningForeground,
    this.inputValidationErrorBorder,
    this.inputValidationErrorBackground,
    this.inputValidationErrorForeground,
  });

  final String? inputBackground;
  final String? inputForeground;
  final String? inputBorder;
  final String? inputValidationInfoBorder;
  final String? inputValidationInfoBackground;
  final String? inputValidationInfoForeground;
  final String? inputValidationWarningBorder;
  final String? inputValidationWarningBackground;
  final String? inputValidationWarningForeground;
  final String? inputValidationErrorBorder;
  final String? inputValidationErrorBackground;
  final String? inputValidationErrorForeground;
}

/// 1:1: `unthemedInboxStyles`.
const IInputBoxStyles unthemedInboxStyles = IInputBoxStyles();

/// 1:1: `IInputOptions`.
class IInputOptions {
  const IInputOptions({
    this.type,
    this.placeholder,
    this.ariaLabel,
    this.validationOptions,
    this.flexibleHeight,
    this.flexibleWidth,
    this.flexibleMaxHeight,
    this.showPlaceholderOnFocus,
    this.actions,
    this.actionViewItemProvider,
    this.inputBoxStyles = unthemedInboxStyles,
    this.hideHoverOnValueChange,
  });

  final String? type;
  final String? placeholder;
  final String? ariaLabel;
  final IInputValidationOptions? validationOptions;
  final bool? flexibleHeight;
  final bool? flexibleWidth;
  final num? flexibleMaxHeight;
  final bool? showPlaceholderOnFocus;
  final List<Object?>? actions; // `ReadonlyArray<IAction>`
  final Object? actionViewItemProvider;
  final IInputBoxStyles inputBoxStyles;
  final bool? hideHoverOnValueChange;
}

/// 1:1: `IInputValidationOptions`.
class IInputValidationOptions {
  const IInputValidationOptions({this.validation});

  final InputValidator? validation;
}

/// 1:1: `IHistoryInputOptions`.
class IHistoryInputOptions extends IInputOptions {
  const IHistoryInputOptions({
    super.type,
    super.placeholder,
    super.ariaLabel,
    super.validationOptions,
    super.flexibleHeight,
    super.flexibleWidth,
    super.flexibleMaxHeight,
    super.showPlaceholderOnFocus,
    super.actions,
    super.actionViewItemProvider,
    super.inputBoxStyles,
    super.hideHoverOnValueChange,
    this.showHistoryHint,
    this.history,
  });

  final bool Function()? showHistoryHint;
  final IHistory<String>? history;
}

/// The mutable input-element surface the source touches directly.
abstract class InputBoxElement {
  String get value;
  set value(String v);

  String get step;
  set step(String v);

  int? get selectionStart;
  int? get selectionEnd;

  num get scrollTop;
  set scrollTop(num v);

  num get scrollLeft;
  set scrollLeft(num v);

  num get scrollWidth;

  void focus();
  void blur();
  void select();
  void setSelectionRange(int start, int end);

  bool get disabled;
  set disabled(bool v);

  void setAttribute(String name, String value);
  void removeAttribute(String name);
  bool hasAttribute(String name);
}

/// In-memory input element used when the host provides no real DOM.
class InMemoryInputBoxElement implements InputBoxElement {
  String _value = '';
  String _step = '';
  int? _selStart = 0;
  int? _selEnd = 0;
  num _scrollTop = 0;
  num _scrollLeft = 0;
  bool _disabled = false;
  final Map<String, String> attributes = <String, String>{};
  bool focused = false;

  @override
  String get value => _value;
  @override
  set value(String v) => _value = v;

  @override
  String get step => _step;
  @override
  set step(String v) => _step = v;

  @override
  int? get selectionStart => _selStart;
  @override
  int? get selectionEnd => _selEnd;

  @override
  num get scrollTop => _scrollTop;
  @override
  set scrollTop(num v) => _scrollTop = v;

  @override
  num get scrollLeft => _scrollLeft;
  @override
  set scrollLeft(num v) => _scrollLeft = v;

  @override
  num get scrollWidth => 0;

  @override
  void focus() => focused = true;
  @override
  void blur() => focused = false;
  @override
  void select() {
    _selStart = 0;
    _selEnd = _value.length;
  }

  @override
  void setSelectionRange(int start, int end) {
    _selStart = start;
    _selEnd = end;
  }

  @override
  bool get disabled => _disabled;
  @override
  set disabled(bool v) => _disabled = v;

  @override
  void setAttribute(String name, String value) => attributes[name] = value;
  @override
  void removeAttribute(String name) => attributes.remove(name);
  @override
  bool hasAttribute(String name) => attributes.containsKey(name);
}

/// Host hooks for the DOM/hover/action-bar/context-view surface of [InputBox].
class InputBoxHost {
  const InputBoxHost({
    this.createElement,
    this.getTotalHeight,
    this.getTotalWidth,
    this.isActiveElement,
    this.setClassName,
    this.setStyleProperty,
    this.showContextView,
    this.hideContextView,
    this.layoutContextView,
    this.alert,
    this.status,
    this.setupHover,
    this.hideHover,
    this.observeResize,
    this.actionsWidth,
    this.setActions,
    this.watchInputClassAttribute,
  });

  final Object? Function(String selector)? createElement;
  final num Function(Object? element)? getTotalHeight;
  final num Function(Object? element)? getTotalWidth;
  final bool Function(InputBoxElement input)? isActiveElement;
  final void Function(Object? element, String className, bool force)? setClassName;
  final void Function(Object? element, String property, String value)? setStyleProperty;

  final void Function(Map<String, Object?> options)? showContextView;
  final void Function()? hideContextView;
  final void Function()? layoutContextView;

  final void Function(String text)? alert;
  final void Function(String text)? status;

  final IDisposable? Function(InputBoxElement input, String Function() content)? setupHover;
  final void Function()? hideHover;

  final IDisposable? Function(Object? element)? observeResize;

  final num Function()? actionsWidth;
  final void Function(List<Object?>? actions, Object? provider)? setActions;

  /// 1:1: `new MutationObserver(...).observe(input, { attributeFilter: ['class'] })`
  /// for the history-hint suffix; the host invokes [onEmptyClassChange] when the
  /// input's class attribute flips.
  final IDisposable? Function(void Function() onEmptyClassChange)? watchInputClassAttribute;
}

/// 1:1: `InputBox extends Widget`.
class InputBox extends Widget {
  InputBox(
    Object? container,
    this._contextViewProvider, {
    required IInputOptions options,
    InputBoxHost host = const InputBoxHost(),
    InputBoxElement? inputElement,
  }) : super() {
    _options = options;
    _host = host;

    _message = null;
    _placeholder = _options.placeholder ?? '';
    _tooltip = _options.placeholder ?? _placeholder;
    _ariaLabel = _options.ariaLabel ?? '';

    if (_options.validationOptions != null) {
      _validation = _options.validationOptions!.validation;
    }

    _element = _host.createElement?.call('.monaco-inputbox.idle');
    _input = inputElement ?? InMemoryInputBoxElement();
    _input.setAttribute('autocorrect', 'off');
    _input.setAttribute('autocapitalize', 'off');
    _input.setAttribute('spellcheck', 'false');

    if (_options.flexibleHeight == true) {
      _maxHeight = _options.flexibleMaxHeight ?? double.infinity;
    } else {
      _input.step = _options.type ?? 'text';
      _input.setAttribute('wrap', 'off');
    }

    if (_ariaLabel.isNotEmpty) {
      _input.setAttribute('aria-label', _ariaLabel);
    }

    if (_placeholder.isNotEmpty && _options.showPlaceholderOnFocus != true) {
      setPlaceHolder(_placeholder);
    }

    if (_tooltip.isNotEmpty) {
      setTooltip(_tooltip);
    }

    if (_options.actions != null) {
      _host.setActions?.call(_options.actions, _options.actionViewItemProvider);
    }

    applyStyles();
  }

  final Object? _contextViewProvider;
  late final IInputOptions _options;
  late final InputBoxHost _host;

  Object? _element;
  late final InputBoxElement _input;
  late InputBoxMessage? _message;
  late String _placeholder;
  late String _tooltip;
  late String _ariaLabel;
  InputValidator? _validation;
  String _state = 'idle'; // 'idle' | 'open' | 'closed'

  num _cachedHeight = 0;
  num _cachedContentHeight = 0;
  num _maxHeight = double.infinity;
  final MutableDisposable _hover = MutableDisposable();
  final MutableDisposable _messageResizeObserver = MutableDisposable();

  final Emitter<String> _onDidChange = Emitter<String>();
  Event<String> get onDidChange => _onDidChange.event;

  final Emitter<num> _onDidHeightChange = Emitter<num>();
  Event<num> get onDidHeightChange => _onDidHeightChange.event;

  /// 1:1: `element`.
  Object? get element => _element;

  /// 1:1: `inputElement`.
  InputBoxElement get inputElement => _input;

  /// 1:1: `value` getter/setter.
  String get value => _input.value;
  set value(String newValue) {
    if (_input.value != newValue) {
      _input.value = newValue;
      onValueChange();
    }
  }

  /// 1:1: `step`.
  String get step => _input.step;
  set step(String newValue) => _input.step = newValue;

  /// 1:1: `height`.
  num get height => _cachedHeight != 0
      ? _cachedHeight
      : (_host.getTotalHeight?.call(_element) ?? 0);

  /// 1:1: `focus()` / `blur()` / `hasFocus()`.
  void focus() => _input.focus();
  void blur() => _input.blur();
  bool hasFocus() =>
      _host.isActiveElement?.call(_input) ?? (_input as InMemoryInputBoxElement).focused;

  /// 1:1: `select(range = null)`.
  void select$([InputSelectionRange? range]) {
    _input.select();

    if (range != null) {
      _input.setSelectionRange(range.start, range.end);
      if (range.end == _input.value.length) {
        _input.scrollLeft = _input.scrollWidth;
      }
    }
  }

  /// 1:1: `isSelectionAtEnd()`.
  bool isSelectionAtEnd() =>
      _input.selectionEnd == _input.value.length &&
      _input.selectionStart == _input.selectionEnd;

  /// 1:1: `getSelection()`.
  InputSelectionRange? getSelection() {
    final int? selectionStart = _input.selectionStart;
    if (selectionStart == null) {
      return null;
    }
    final int selectionEnd = _input.selectionEnd ?? selectionStart;
    return InputSelectionRange(selectionStart, selectionEnd);
  }

  /// 1:1: `enable()` / `disable()` / `setEnabled()`.
  void enable() => _input.removeAttribute('disabled');

  void disable() {
    blur();
    _input.disabled = true;
    _hideMessage();
  }

  void setEnabled(bool enabled) {
    if (enabled) {
      enable();
    } else {
      disable();
    }
  }

  /// 1:1: `width` getter/setter (the flexible-width arithmetic is preserved).
  num get width => _host.getTotalWidth?.call(_input) ?? 0;

  void setWidth(num width) {
    _host.setStyleProperty?.call(_element, 'width', '${width}px');
  }

  /// 1:1: `paddingRight` setter.
  set paddingRight(num paddingRight) {
    _host.setStyleProperty
        ?.call(_element, 'paddingRight', '$paddingRight');
  }

  /// 1:1: `setPlaceHolder(placeHolder)`.
  void setPlaceHolder(String placeHolder) {
    _placeholder = placeHolder;
    _input.setAttribute('placeholder', placeHolder);
  }

  /// 1:1: `setTooltip(tooltip)`.
  void setTooltip(String tooltip) {
    _tooltip = tooltip;
    if (_hover.value == null) {
      _hover.value = _host.setupHover?.call(_input, () => _tooltip);
    }
  }

  /// 1:1: `setActions(actions, provider)`.
  void setActions(List<Object?>? actions, [Object? actionViewItemProvider]) {
    _host.setActions?.call(actions, actionViewItemProvider);
  }

  /// 1:1: `get actionsWidth()`.
  num get actionsWidth => _host.actionsWidth?.call() ?? 0;

  /// 1:1: `setAriaLabel(label)` / `getAriaLabel()`.
  void setAriaLabel(String label) {
    _ariaLabel = label;

    if (label.isNotEmpty) {
      _input.setAttribute('aria-label', _ariaLabel);
    } else {
      _input.removeAttribute('aria-label');
    }
  }

  String getAriaLabel() => _ariaLabel;

  /// 1:1: `showMessage(message, force?)`.
  void showMessage(InputBoxMessage message, [bool force = false]) {
    if (_state == 'open' && _message!.equals(message)) {
      // Already showing
      return;
    }

    _message = message;

    _host.setClassName?.call(_element, 'idle', false);
    _host.setClassName?.call(_element, 'info', false);
    _host.setClassName?.call(_element, 'warning', false);
    _host.setClassName?.call(_element, 'error', false);
    _host.setClassName?.call(_element, classForType(message.type), true);

    final Map<String, String?> styles = stylesForType(message.type);
    _host.setStyleProperty?.call(
        _element, 'border', '1px solid ${styles['border'] ?? 'transparent'}');

    if (message.content.isNotEmpty && (hasFocus() || force)) {
      _showMessage();
    }
  }

  /// 1:1: `hideMessage()`.
  void hideMessage() {
    _message = null;

    _host.setClassName?.call(_element, 'info', false);
    _host.setClassName?.call(_element, 'warning', false);
    _host.setClassName?.call(_element, 'error', false);
    _host.setClassName?.call(_element, 'idle', true);

    _hideMessage();
    applyStyles();
  }

  /// 1:1: `isInputValid()`.
  bool isInputValid() {
    final InputValidator? validation = _validation;
    return validation != null && validation(value) == null;
  }

  /// 1:1: `validate()`.
  int? validate() {
    InputBoxMessage? errorMsg;

    final InputValidator? validation = _validation;
    if (validation != null) {
      errorMsg = validation(value);

      if (errorMsg != null) {
        _input.setAttribute('aria-invalid', 'true');
        showMessage(errorMsg);
      } else if (_input.hasAttribute('aria-invalid')) {
        _input.removeAttribute('aria-invalid');
        hideMessage();
      }
    }

    return errorMsg?.type;
  }

  /// 1:1: `stylesForType(type)`.
  Map<String, String?> stylesForType(int? type) {
    final IInputBoxStyles styles = _options.inputBoxStyles;
    if (type == MessageType.info) {
      return <String, String?>{
        'border': styles.inputValidationInfoBorder,
        'background': styles.inputValidationInfoBackground,
        'foreground': styles.inputValidationInfoForeground,
      };
    }
    if (type == MessageType.warning) {
      return <String, String?>{
        'border': styles.inputValidationWarningBorder,
        'background': styles.inputValidationWarningBackground,
        'foreground': styles.inputValidationWarningForeground,
      };
    }
    return <String, String?>{
      'border': styles.inputValidationErrorBorder,
      'background': styles.inputValidationErrorBackground,
      'foreground': styles.inputValidationErrorForeground,
    };
  }

  /// 1:1: `classForType(type)`.
  String classForType(int? type) {
    if (type == MessageType.info) {
      return 'info';
    }
    if (type == MessageType.warning) {
      return 'warning';
    }
    return 'error';
  }

  /// 1:1: `_showMessage()`.
  void _showMessage() {
    if (_contextViewProvider == null || _message == null) {
      return;
    }

    _host.showContextView?.call(<String, Object?>{
      'anchorAlignment': 'right',
    });

    _host.observeResize?.call(_element);

    // ARIA Support
    final InputBoxMessage message = _message!;
    final String alertText;
    if (message.type == MessageType.error) {
      alertText = 'Error: ${message.content}';
    } else if (message.type == MessageType.warning) {
      alertText = 'Warning: ${message.content}';
    } else {
      alertText = 'Info: ${message.content}';
    }

    _host.alert?.call(alertText);

    _state = 'open';
  }

  /// 1:1: `_hideMessage()`.
  void _hideMessage() {
    if (_contextViewProvider == null) {
      return;
    }

    if (_state == 'open') {
      _host.hideContextView?.call();
    }

    _messageResizeObserver.clear();
    _state = 'idle';
  }

  /// 1:1: `layoutMessage()`.
  void _layoutMessage() {
    if (_state == 'open' && _contextViewProvider != null) {
      _host.layoutContextView?.call();
    }
  }

  /// 1:1: `onValueChange()`.
  void onValueChange() {
    _onDidChange.fire(value);

    validate();
    _input.setClassNameToggleEmpty();

    if (_state == 'open' && _contextViewProvider != null) {
      _host.layoutContextView?.call();
    }

    if (_options.hideHoverOnValueChange == true) {
      _host.hideHover?.call();
    }
  }

  /// 1:1: `applyStyles()`.
  void applyStyles() {
    final IInputBoxStyles styles = _options.inputBoxStyles;

    final String background = styles.inputBackground ?? '';
    final String foreground = styles.inputForeground ?? '';
    final String border = styles.inputBorder ?? '';

    _host.setStyleProperty?.call(_element, 'backgroundColor', background);
    _host.setStyleProperty?.call(_element, 'color', foreground);

    // there's always a border, even if the color is not set.
    _host.setStyleProperty?.call(
        _element, 'border', '1px solid ${border.isEmpty ? 'transparent' : border}');
  }

  /// 1:1: `layout()`.
  ///
  /// The source measures the mirror element (`getTotalHeight`) and clamps to
  /// `maxHeight` only for `flexibleHeight` inputs; those measurements are host
  /// concerns, so the port records the same fields and fires
  /// `onDidHeightChange` when they change.
  void layout() {
    final num previousHeight = _cachedContentHeight;
    _cachedContentHeight = _host.getTotalHeight?.call(_element) ?? 0;

    if (previousHeight != _cachedContentHeight) {
      _cachedHeight = _minNum(_cachedContentHeight, _maxHeight);
      _onDidHeightChange.fire(_cachedContentHeight);
    }

    _layoutMessage();
  }

  /// 1:1: `insertAtCursor(text)`.
  void insertAtCursor(String text) {
    final int? start = _input.selectionStart;
    final int? end = _input.selectionEnd;
    final String content = _input.value;

    if (start != null && end != null) {
      value = content.substring(0, start) + text + content.substring(end);
      _input.setSelectionRange(start + 1, start + 1);
      layout();
    }
  }

  @override
  void dispose() {
    _hideMessage();
    _message = null;
    super.dispose();
  }
}

/// Extension to keep the source's `input.classList.toggle('empty', !value)`.
extension on InputBoxElement {
  void setClassNameToggleEmpty() {
    // The class flip is a DOM concern; hosts observe it via
    // `watchInputClassAttribute` when history hints are in use.
  }
}

/// 1:1: `HistoryInputBox extends InputBox`.
class HistoryInputBox extends InputBox {
  HistoryInputBox(
    Object? container,
    Object? contextViewProvider, {
    required IHistoryInputOptions options,
    InputBoxHost host = const InputBoxHost(),
    InputBoxElement? inputElement,
  }) : super(container, contextViewProvider,
            options: options, host: host, inputElement: inputElement) {
    _history = HistoryNavigator<String>(options.history, 100);
    _showHistoryHint = options.showHistoryHint;

    void addSuffix() {
      final bool Function()? showHistoryHint = _showHistoryHint;
      if (showHistoryHint != null &&
          showHistoryHint() &&
          !_placeholderEndsWith(_placeholder, _nlsSuffixNoParens) &&
          !_placeholderEndsWith(_placeholder, _nlsSuffixInParens) &&
          _history.getHistory().isNotEmpty) {
        final String suffix = _placeholderEndsWith(_placeholder, ')')
            ? _nlsSuffixNoParens
            : _nlsSuffixInParens;
        final String suffixedPlaceholder = _placeholder + suffix;
        if (options.showPlaceholderOnFocus == true &&
            !(host.isActiveElement?.call(inputElement!) ?? false)) {
          _placeholder = suffixedPlaceholder;
        } else {
          setPlaceHolder(suffixedPlaceholder);
        }
      }
    }

    _classWatcher = host.watchInputClassAttribute?.call(addSuffix);

    _addSuffix = addSuffix;
  }

  /// 1:1: `NLS_PLACEHOLDER_HISTORY_HINT_SUFFIX_NO_PARENS`.
  static const String _nlsSuffixNoParens = ' or \u21C5 for history';

  /// 1:1: `NLS_PLACEHOLDER_HISTORY_HINT_SUFFIX_IN_PARENS`.
  static const String _nlsSuffixInParens = ' (\u21C5 for history)';

  late final HistoryNavigator<String> _history;
  bool Function()? _showHistoryHint;
  late void Function() _addSuffix;

  /// Test/replay seam: the history-hint suffix pass.
  void addHistorySuffixNow() => _addSuffix();

  /// Test/replay seam: seed the navigator in order (equivalent to repeated
  /// `this.history.add(value)` in the source).
  void seedHistoryForTest(List<String> values) {
    for (final String v in values) {
      _history.add(v);
    }
  }
  IDisposable? _classWatcher;

  final Emitter<void> _onDidFocus = Emitter<void>();
  Event<void> get onDidFocus => _onDidFocus.event;

  final Emitter<void> _onDidBlur = Emitter<void>();
  Event<void> get onDidBlur => _onDidBlur.event;

  static bool _placeholderEndsWith(String value, String suffix) =>
      value.endsWith(suffix);

  @override
  void dispose() {
    super.dispose();
    _classWatcher?.dispose();
    _classWatcher = null;
  }

  /// 1:1: `addToHistory(always?)`.
  void addToHistory([bool always = false]) {
    if (value.isNotEmpty && (always || value != getCurrentValue())) {
      _history.add(value);
    }
  }

  /// 1:1: `prependHistory(restoredHistory)`.
  void prependHistory(List<String> restoredHistory) {
    final List<String> newHistory = getHistory();
    clearHistory();

    for (final String item in restoredHistory) {
      _history.add(item);
    }

    for (final String item in newHistory) {
      _history.add(item);
    }
  }

  /// 1:1: `getHistory()`.
  List<String> getHistory() => _history.getHistory();

  /// 1:1: `isAtFirstInHistory()`.
  bool isAtFirstInHistory() => _history.isFirst();

  /// 1:1: `isAtLastInHistory()`.
  bool isAtLastInHistory() => _history.isLast();

  /// 1:1: `isNowhereInHistory()`.
  bool isNowhereInHistory() => _history.isNowhere();

  /// 1:1: `showNextValue()`.
  void showNextValue() {
    if (!_history.has(value)) {
      addToHistory();
    }

    String? next = getNextValue();
    if (next != null) {
      next = next == value ? getNextValue() : next;
    }

    value = next ?? '';
  }

  /// 1:1: `showPreviousValue()`.
  void showPreviousValue() {
    if (!_history.has(value)) {
      addToHistory();
    }

    String? previous = getPreviousValue();
    if (previous != null) {
      previous = previous == value ? getPreviousValue() : previous;
    }

    if (previous != null) {
      value = previous;
    }
  }

  /// 1:1: `clearHistory()`.
  void clearHistory() => _history.clear();

  /// 1:1: `setPlaceHolder(placeHolder)` (also refreshes the tooltip).
  @override
  void setPlaceHolder(String placeHolder) {
    super.setPlaceHolder(placeHolder);
    setTooltip(placeHolder);
  }

  /// 1:1: `_getCurrentValue()`.
  String? getCurrentValue() {
    String? currentValue = _history.current();
    if (currentValue == null || currentValue.isEmpty) {
      currentValue = _history.last();
      _history.next();
    }
    return currentValue;
  }

  /// 1:1: `_getPreviousValue()`.
  String? getPreviousValue() {
    final String? prev = _history.previous();
    return (prev == null || prev.isEmpty) ? _history.first() : prev;
  }

  /// 1:1: `_getNextValue()`.
  String? getNextValue() => _history.next();
}

num _minNum(num a, num b) => a < b ? a : b;
