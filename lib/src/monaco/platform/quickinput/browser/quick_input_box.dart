// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/quickInputBox.ts (188 lines).
// Translated 1:1. Do not refactor.
// Adaptations: DOM and the pending FindInput are injectable hooks/carriers.
// ---------------------------------------------------------------------------

import '../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../base/common/severity.dart' show Severity;

/// Minimal DOM carrier.
class QuickInputElement {
  QuickInputElement(this.className);
  String className;
  QuickInputElement? child;
  String type = 'text';
  final Map<String, String> style = <String, String>{};
  final Map<String, String> attributes = <String, String>{};
  void setAttribute(String key, String value) => attributes[key] = value;
  String? getAttribute(String key) => attributes[key];
  void removeAttribute(String key) => attributes.remove(key);
  void toggleAttribute(String key, bool force) {
    if (force) {
      attributes[key] = '';
    } else {
      attributes.remove(key);
    }
  }
}

/// 1:1: `MessageType` (pending inputBox.ts) — erased carrier.
class MessageType {
  const MessageType._();
  static const int INFO = 0;
  static const int WARNING = 1;
  static const int ERROR = 2;
}

/// Erased `FindInput` surface used by `QuickInputBox`.
abstract class QuickInputFindInput implements IDisposable {
  @override
  void dispose();

  Map<String, Object?> get options;
  Function get onKeyDown;
  Function get onMouseDown;
  IDisposable onDidChange(void Function(String) handler);
  String getValue();
  void setValue(String value);
  void select(Object? range);
  Object? getSelection();
  bool isSelectionAtEnd();
  void clearMessage();
  void showMessage(Map<String, Object?> message);
  void setAdditionalToggles(List<Object?>? toggles);
  void setActions(List<Object?>? actions, Object? actionViewItemProvider);
  void focus();
  bool hasFocus();
  void layout();
  Object stylesForType(int type);
  QuickInputElement get inputElement;
  QuickInputElement get element;
}

/// Injectable DOM factory.
QuickInputElement Function(String selector) quickInputCreateElement =
    (String selector) => QuickInputElement(selector);

/// Injectable `dom.append`.
void Function(QuickInputElement parent, QuickInputElement child)
    quickInputAppend =
    (QuickInputElement parent, QuickInputElement child) {};

/// Injectable `createToggleActionViewItemProvider`.
Object Function(Object toggleStyles) quickInputToggleActionViewItemProvider =
    (Object toggleStyles) => 'provider';

/// Injectable `FindInput` factory.
typedef QuickInputFindInputFactory = QuickInputFindInput Function(
  QuickInputElement container,
  Object? unknown,
  Map<String, Object?> options,
);

QuickInputFindInputFactory createQuickInputFindInput =
    (QuickInputElement container, Object? unknown, Map<String, Object?> options) {
  throw UnimplementedError('FindInput implementation is not ported');
};

/// 1:1: `QuickInputBox`.
class QuickInputBox extends Disposable {
  QuickInputBox(
    this.parent,
    Object inputBoxStyles,
    Object toggleStyles,
  ) {
    container = quickInputCreateElement('.quick-input-box');
    quickInputAppend(parent, container);
    findInput = register(createQuickInputFindInput(
      container,
      null,
      <String, Object?>{
        'label': '',
        'inputBoxStyles': inputBoxStyles,
        'toggleStyles': toggleStyles,
        'actionViewItemProvider':
            quickInputToggleActionViewItemProvider(toggleStyles),
        'hideHoverOnValueChange': true,
      },
    ));
  }

  final QuickInputElement parent;
  late final QuickInputElement container;
  late final QuickInputFindInput findInput;
  bool _listFocusMode = false;

  Function get onKeyDown => findInput.onKeyDown;
  Function get onMouseDown => findInput.onMouseDown;

  IDisposable onDidChange(void Function(String) handler) =>
      findInput.onDidChange(handler);

  String get value => findInput.getValue();
  set value(String value) => findInput.setValue(value);

  void select([Object? range]) => findInput.select(range);
  Object? getSelection() => findInput.getSelection();
  bool isSelectionAtEnd() => findInput.isSelectionAtEnd();

  void setPlaceholder(String placeholder) => findInput.inputElement
      .setAttribute('placeholder', placeholder);

  String get placeholder =>
      findInput.inputElement.getAttribute('placeholder') ?? '';
  set placeholder(String placeholder) => setPlaceholder(placeholder);

  bool get password => findInput.inputElement.type == 'password';
  set password(bool password) =>
      findInput.inputElement.type = password ? 'password' : 'text';

  set enabled(bool enabled) => findInput.inputElement
      .toggleAttribute('readonly', !enabled);

  set toggles(List<Object?>? toggles) =>
      findInput.setAdditionalToggles(toggles);

  set actions(List<Object?>? actions) => setActions(actions);

  void setActions(List<Object?>? actions, [Object? actionViewItemProvider]) =>
      findInput.setActions(actions, actionViewItemProvider);

  String get ariaLabel =>
      findInput.inputElement.getAttribute('aria-label') ?? '';
  set ariaLabel(String ariaLabel) =>
      findInput.inputElement.setAttribute('aria-label', ariaLabel);

  bool hasFocus() => findInput.hasFocus();

  void setAttribute(String name, String value) =>
      findInput.inputElement.setAttribute(name, value);
  void removeAttribute(String name) =>
      findInput.inputElement.removeAttribute(name);

  /// 1:1: `setListFocusMode(hasActiveDescendant)`.
  void setListFocusMode(bool hasActiveDescendant) {
    if (_listFocusMode == hasActiveDescendant) return;
    _listFocusMode = hasActiveDescendant;
    final QuickInputElement input = findInput.inputElement;
    if (hasActiveDescendant) {
      input.setAttribute('aria-haspopup', 'listbox');
      input.setAttribute('aria-autocomplete', 'list');
    } else {
      input.removeAttribute('aria-haspopup');
      input.removeAttribute('aria-autocomplete');
    }
  }

  void showDecoration(int decoration) {
    if (decoration == Severity.Ignore) {
      findInput.clearMessage();
    } else {
      findInput.showMessage(<String, Object?>{
        'type': decoration == Severity.Info
            ? MessageType.INFO
            : decoration == Severity.Warning
                ? MessageType.WARNING
                : MessageType.ERROR,
        'content': '',
      });
    }
  }

  Object stylesForType(int decoration) => findInput.stylesForType(
        decoration == Severity.Info
            ? MessageType.INFO
            : decoration == Severity.Warning
                ? MessageType.WARNING
                : MessageType.ERROR,
      );

  void setFocus() => findInput.focus();
  void layout() => findInput.layout();
  void setHeight(int? height) =>
      findInput.element.style['height'] = height == null ? '' : '${height}px';
}
