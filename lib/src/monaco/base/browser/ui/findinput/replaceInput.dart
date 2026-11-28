// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/findinput/replaceInput.ts (258 lines).
// Translated 1:1. Do not refactor.
// Adaptations: DOM, HistoryInputBox and toggle are injectable hooks/carriers.
// ---------------------------------------------------------------------------

import '../../../common/event.dart' show Emitter, Event;
import '../../../common/lifecycle.dart' show IDisposable;
import '../widget.dart' show Widget;

/// Minimal DOM carrier.
class ReplaceInputElement {
  ReplaceInputElement(this.tag);
  final String tag;
  String className = '';
  final List<String> classNames = <String>[];
  final Map<String, String> style = <String, String>{};
  final List<ReplaceInputElement> children = <ReplaceInputElement>[];
  final Map<String, List<void Function(dynamic)>> listeners =
      <String, List<void Function(dynamic)>>{};
  void set classes(List<String> value) {
    classNames
      ..clear()
      ..addAll(value);
  }
  void addClass(String name) => classNames.add(name);
  void removeClass(String name) {
    final int i = classNames.indexOf(name);
    if (i >= 0) classNames.removeAt(i);
  }
  ReplaceInputElement appendChild(ReplaceInputElement child) {
    children.add(child);
    return child;
  }
}

/// Erased `HistoryInputBox` surface.
abstract class ReplaceInputBox implements IDisposable {
  @override
  void dispose();

  Map<String, Object?> get options;
  ReplaceInputElement get inputElement;
  String get value;
  set value(String v);
  void focus();
  void enable();
  void disable();
  void select();
  void addToHistory();
  void validate();
  void showMessage(Map<String, Object?> message);
  void hideMessage();
  set paddingRight(num value);
}

/// Erased toggle surface.
abstract class ReplaceInputToggle implements IDisposable {
  @override
  void dispose();

  Map<String, Object?> get options;
  bool get checked;
  set checked(bool value);
  ReplaceInputElement get domNode;
  IDisposable onChange(void Function(bool viaKeyboard) handler);
  IDisposable onKeyDown(void Function(Object e) handler);
  num width();
  void enable();
  void disable();
  void focus();
}

/// Injectable hooks.
ReplaceInputElement Function(String tag) replaceInputCreateElement =
    (String tag) => ReplaceInputElement(tag);

void Function(ReplaceInputElement node, String type, void Function(dynamic) e)
    replaceInputAddListener =
    (ReplaceInputElement node, String type, void Function(dynamic) e) {
  (node.listeners[type] ??= <void Function(dynamic)>[]).add(e);
};

typedef ReplaceInputBoxFactory = ReplaceInputBox Function(
  ReplaceInputElement domNode,
  Object? contextViewProvider,
  Map<String, Object?> options,
);

ReplaceInputBoxFactory createReplaceInputBox =
    (ReplaceInputElement domNode, Object? provider, Map<String, Object?> options) {
  throw UnimplementedError('HistoryInputBox implementation is not ported');
};

typedef ReplaceInputToggleFactory = ReplaceInputToggle Function(
    Map<String, Object?> options);

ReplaceInputToggleFactory createReplaceInputToggle =
    (Map<String, Object?> options) {
  throw UnimplementedError('PreserveCaseToggle implementation is not ported');
};

void Function(Object event, ReplaceInputElement node,
        List<ReplaceInputElement> Function() indexes, void Function() focus)
    replaceInputNavigateToggles =
    (Object event, ReplaceInputElement node,
        List<ReplaceInputElement> Function() indexes, void Function() focus) {};

/// 1:1: `ReplaceInput`.
class ReplaceInput extends Widget {
  ReplaceInput(
    Object? parent,
    Object? contextViewProvider,
    this._showOptionButtons,
    Map<String, Object?> options,
  ) {
    contextViewProvider = contextViewProvider;
    placeholder = options['placeholder'] as String? ?? '';
    validation = options['validation'];
    label = options['label'] as String? ?? 'input';
    final String appendPreserveCaseLabel =
        options['appendPreserveCaseLabel'] as String? ?? '';
    final Object history = options['history'] ?? <Object?>{};
    final bool flexibleHeight = options['flexibleHeight'] == true;
    final bool flexibleWidth = options['flexibleWidth'] == true;
    final Object? flexibleMaxHeight = options['flexibleMaxHeight'];

    domNode = replaceInputCreateElement('div');
    domNode.addClass('monaco-findInput');

    inputBox = register(createReplaceInputBox(
      domNode,
      contextViewProvider,
      <String, Object?>{
        'ariaLabel': label,
        'placeholder': placeholder,
        'validationOptions': <String, Object?>{'validation': validation},
        'history': history,
        'showHistoryHint': options['showHistoryHint'],
        'flexibleHeight': flexibleHeight,
        'flexibleWidth': flexibleWidth,
        'flexibleMaxHeight': flexibleMaxHeight,
        'inputBoxStyles': options['inputBoxStyles'],
      },
    ));

    final Map<String, Object?> toggleOptions = <String, Object?>{
      'appendTitle': appendPreserveCaseLabel,
      'isChecked': false,
      'hoverLifecycleOptions': options['hoverLifecycleOptions'],
      ...(options['toggleStyles'] as Map<String, Object?>? ?? <String, Object?>{}),
    };
    preserveCase = register(createReplaceInputToggle(toggleOptions));
    register(preserveCase.onChange((bool viaKeyboard) {
      _onDidOptionChange.fire(viaKeyboard);
      if (!viaKeyboard && fixFocusOnOptionClickEnabled) {
        inputBox.focus();
      }
      validate();
    }));
    register(preserveCase.onKeyDown((Object e) => _onPreserveCaseKeyDown.fire(e)));

    cachedOptionsWidth = _showOptionButtons ? preserveCase.width().toInt() : 0;

    final List<ReplaceInputElement> indexes = <ReplaceInputElement>[
      preserveCase.domNode,
    ];
    replaceInputAddListener(domNode, 'keydown', (dynamic event) {
      replaceInputNavigateToggles(
        event,
        domNode,
        () => indexes,
        () => inputBox.focus(),
      );
    });

    final ReplaceInputElement controls = replaceInputCreateElement('div');
    controls.className = 'controls';
    controls.style['display'] = _showOptionButtons ? 'block' : 'none';
    controls.appendChild(preserveCase.domNode);
    domNode.appendChild(controls);
    if (parent is ReplaceInputElement) parent.appendChild(domNode);

    replaceInputAddListener(inputBox.inputElement, 'keydown',
        (dynamic e) => _onKeyDown.fire(e));
    replaceInputAddListener(inputBox.inputElement, 'keyup',
        (dynamic e) => _onKeyUp.fire(e));
    replaceInputAddListener(inputBox.inputElement, 'input',
        (dynamic e) => _onInput.fire(null));
    replaceInputAddListener(inputBox.inputElement, 'mousedown',
        (dynamic e) => _onMouseDown.fire(e));
  }

  final bool _showOptionButtons;
  Object? contextViewProvider;
  late final String placeholder;
  Object? validation;
  late final String label;
  late ReplaceInputElement domNode;
  late ReplaceInputBox inputBox;
  late ReplaceInputToggle preserveCase;
  int cachedOptionsWidth = 0;
  bool fixFocusOnOptionClickEnabled = true;
  int _lastHighlightFindOptions = 0;

  final Emitter<bool> _onDidOptionChange = Emitter<bool>();
  Event<bool> get onDidOptionChange => _onDidOptionChange.event;
  final Emitter<Object> _onKeyDown = Emitter<Object>();
  Event<Object> get onKeyDown => _onKeyDown.event;
  final Emitter<Object> _onMouseDown = Emitter<Object>();
  Event<Object> get onMouseDown => _onMouseDown.event;
  final Emitter<void> _onInput = Emitter<void>();
  Event<void> get onInput => _onInput.event;
  final Emitter<Object> _onKeyUp = Emitter<Object>();
  Event<Object> get onKeyUp => _onKeyUp.event;
  final Emitter<Object> _onPreserveCaseKeyDown = Emitter<Object>();
  Event<Object> get onPreserveCaseKeyDown => _onPreserveCaseKeyDown.event;

  void enable() {
    domNode.removeClass('disabled');
    inputBox.enable();
    preserveCase.enable();
  }

  void disable() {
    domNode.addClass('disabled');
    inputBox.disable();
    preserveCase.disable();
  }

  void setFocusInputOnOptionClick(bool value) =>
      fixFocusOnOptionClickEnabled = value;

  void setEnabled(bool enabled) => enabled ? enable() : disable();

  void clear() {
    clearValidation();
    setValue('');
    focus();
  }

  String getValue() => inputBox.value;
  void setValue(String value) {
    if (inputBox.value != value) inputBox.value = value;
  }

  void onSearchSubmit() => inputBox.addToHistory();

  void select() => inputBox.select();
  void focus() => inputBox.focus();

  bool getPreserveCase() => preserveCase.checked;
  void setPreserveCase(bool value) => preserveCase.checked = value;
  void focusOnPreserve() => preserveCase.focus();

  void highlightFindOptions() {
    domNode.removeClass('highlight-$_lastHighlightFindOptions');
    _lastHighlightFindOptions = 1 - _lastHighlightFindOptions;
    domNode.addClass('highlight-$_lastHighlightFindOptions');
  }

  void validate() => inputBox.validate();
  void showMessage(Map<String, Object?> message) => inputBox.showMessage(message);
  void clearMessage() => inputBox.hideMessage();
  void clearValidation() => inputBox.hideMessage();

  set width(num newWidth) {
    inputBox.paddingRight = cachedOptionsWidth;
    domNode.style['width'] = '${newWidth}px';
  }
}
