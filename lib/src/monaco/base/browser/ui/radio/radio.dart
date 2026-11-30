// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/radio/radio.ts (306 lines).
// Translated 1:1. Do not refactor.
// Adaptations: DOM and the pending Button are injectable hooks/carriers.
// ---------------------------------------------------------------------------

import '../../../common/event.dart' show Emitter, Event;
import '../../../common/key_codes.dart' show KeyCode;
import '../widget.dart' show Widget;

/// Minimal DOM carrier.
class RadioElement {
  RadioElement(this.cls);
  String cls;
  final Map<String, String> style = <String, String>{};
  final Map<String, String> attributes = <String, String>{};
  final List<RadioElement> children = <RadioElement>[];
  final Map<String, List<void Function(dynamic)>> listeners =
      <String, List<void Function(dynamic)>>{};
  final Set<String> classes = <String>{};
  bool containsClass(String name) => classes.contains(name);
  void addClass(String name) => classes.add(name);
  void removeClass(String name) => classes.remove(name);
  void toggleClass(String name, bool force) =>
      force ? classes.add(name) : classes.remove(name);
  void appendChild(RadioElement child) => children.add(child);
  void setAttribute(String key, String value) => attributes[key] = value;
  List<Object> getAnimations() => <Object>[];
  Map<String, Object?> getBoundingClientRect() => <String, Object?>{
        'left': 0,
        'top': 0,
        'width': 20,
        'height': 10,
      };
}

/// Erased `Button` surface.
abstract class RadioButton {
  RadioElement get element;
  bool get enabled;
  set enabled(bool value);
  Event<void> get onDidClick;
  void focus();
}

/// 1:1: `IRadioOptionItem`.
class RadioOptionItem {
  const RadioOptionItem({
    required this.text,
    this.tooltip,
    this.ariaLabel,
    this.isActive,
    this.disabled,
    this.startsRow,
  });
  final String text;
  final String? tooltip;
  final String? ariaLabel;
  final bool? isActive;
  final bool? disabled;
  final bool? startsRow;
}

/// 1:1: `IRadioOptions`.
class RadioOptions {
  RadioOptions({
    required this.items,
    this.activeIcon,
    this.hoverDelegate,
    this.ariaLabel,
    this.className,
    this.allowNoSelection,
    this.arrowKeyBehavior,
  });
  final List<RadioOptionItem> items;
  final Object? activeIcon;
  final Object? hoverDelegate;
  final String? ariaLabel;
  final String? className;
  final bool? allowNoSelection;
  final String? arrowKeyBehavior;
}

/// Injectable hooks.
RadioElement Function(String cls) radioCreateElement =
    (String cls) => RadioElement(cls);

RadioButton Function(RadioElement container, Map<String, Object?> options)
    createRadioButton =
    (RadioElement container, Map<String, Object?> options) {
  throw UnimplementedError('Button implementation is not ported');
};

Object Function() radioCreateInstantHoverDelegate = () => 'hoverDelegate';
void Function(Object event) radioStopPropagation = (Object event) {};
String Function(String id) radioAsCssVariable = (String id) => 'var($id)';

void Function(RadioElement node, String type, void Function(dynamic) handler)
    radioAddListener =
    (RadioElement node, String type, void Function(dynamic) handler) {
  (node.listeners[type] ??= <void Function(dynamic)>[]).add(handler);
};

/// 1:1: `Radio`.
class Radio extends Widget {
  Radio(RadioOptions opts) {
    hoverDelegate = opts.hoverDelegate ?? radioCreateInstantHoverDelegate();
    _arrowKeyBehavior = opts.arrowKeyBehavior ?? 'select';
    _allowNoSelection = opts.allowNoSelection ?? false;
    domNode = radioCreateElement('.monaco-custom-radio');
    if (opts.className != null) domNode.addClass(opts.className!);
    domNode.setAttribute('role', 'radiogroup');
    if (opts.ariaLabel != null) {
      domNode.setAttribute('aria-label', opts.ariaLabel!);
    }
    if (domNode.containsClass('segmented')) {
      selectionIndicator = radioCreateElement('.monaco-radio-selection');
      domNode.appendChild(selectionIndicator!);
    }
    setItems(opts.items);
  }

  late final Object hoverDelegate;
  late final String _arrowKeyBehavior;
  late final bool _allowNoSelection;
  late RadioElement domNode;
  RadioElement? selectionIndicator;
  final List<RadioButton> _orderedButtons = <RadioButton>[];
  List<RadioOptionItem> _items = <RadioOptionItem>[];
  RadioOptionItem? _activeItem;
  final Emitter<int> _onDidSelect = Emitter<int>();
  Event<int> get onDidSelect => _onDidSelect.event;
  final Emitter<int> _onDidActivate = Emitter<int>();
  Event<int> get onDidActivate => _onDidActivate.event;

  List<RadioElement> get optionElements =>
      _orderedButtons.map((RadioButton b) => b.element).toList();

  void setItems(List<RadioOptionItem> items) {
    _orderedButtons.clear();
    _items = items;
    _activeItem = items.isNotEmpty && items.any((RadioOptionItem i) => i.isActive == true)
        ? items.firstWhere((RadioOptionItem i) => i.isActive == true)
        : (_allowNoSelection ? null : (items.isNotEmpty ? items.first : null));
    final bool segmented = domNode.containsClass('segmented');
    domNode.toggleClass('multi-row',
        segmented && items.asMap().entries.any((MapEntry<int, RadioOptionItem> e) =>
            e.key > 0 && e.value.startsRow == true));
    for (int index = 0; index < items.length; index++) {
      final RadioOptionItem item = items[index];
      if (segmented && index > 0 && item.startsRow == true) {
        domNode.appendChild(radioCreateElement('.monaco-radio-row-break'));
      }
      final RadioButton button = createRadioButton(
        domNode,
        <String, Object?>{
          'hoverDelegate': hoverDelegate,
          'title': item.tooltip,
          'ariaLabel': item.ariaLabel,
          'supportIcons': true,
        },
      );
      button.element.setAttribute('role', 'radio');
      button.enabled = item.disabled != true;
      _orderedButtons.add(button);
      radioAddListener(button.element, 'click', (dynamic e) {
        selectItem(index);
        _onDidActivate.fire(index);
      });
      radioAddListener(button.element, 'keydown', (dynamic e) {
        final int delta = _keyDelta(e);
        if (delta == 0) return;
        radioStopPropagation(e);
        _navigate(index, delta);
      });
    }
    _updateButtons();
  }

  int _keyDelta(Object e) {
    final int keyCode = e is Map ? e['keyCode'] as int : (e as dynamic).keyCode as int;
    if (keyCode == KeyCode.RightArrow || keyCode == KeyCode.DownArrow) return 1;
    if (keyCode == KeyCode.LeftArrow || keyCode == KeyCode.UpArrow) return -1;
    return 0;
  }

  void _navigate(int from, int delta) {
    final int count = _items.length;
    for (int offset = 1; offset <= count; offset++) {
      final int index = ((from + delta * offset) % count + count) % count;
      if (_items[index].disabled == true) continue;
      if (_arrowKeyBehavior == 'select') selectItem(index);
      _focusItem(index);
      return;
    }
  }

  void _focusItem(int index) {
    if (index < 0 || index >= _orderedButtons.length) return;
    _orderedButtons[index].focus();
  }

  void selectItem(int index) {
    if (index < 0 || index >= _orderedButtons.length) return;
    if (identical(_activeItem, _items[index])) return;
    _activeItem = _items[index];
    _updateButtons();
    _onDidSelect.fire(index);
    _layoutSelectionIndicator();
  }

  void _updateButtons() {
    for (int i = 0; i < _orderedButtons.length; i++) {
      final RadioElement el = _orderedButtons[i].element;
      final bool active = identical(_items[i], _activeItem);
      el.toggleClass('active', active);
      el.setAttribute('aria-checked', active ? 'true' : 'false');
    }
  }

  void _layoutSelectionIndicator() {
    final RadioElement? indicator = selectionIndicator;
    if (indicator == null || _activeItem == null) return;
    final int index = _items.indexOf(_activeItem!);
    if (index < 0 || index >= _orderedButtons.length) return;
    final Map<String, Object?> rect =
        _orderedButtons[index].element.getBoundingClientRect();
    indicator.style['width'] = '${rect['width']}px';
    indicator.style['height'] = '${rect['height']}px';
    indicator.style['left'] = '${rect['left']}px';
    indicator.style['top'] = '${rect['top']}px';
  }

  Object overrideOptionLabel(int index, String text) {
    if (index < 0 || index >= _orderedButtons.length) return _NoOpDisposable();
    final RadioButton button = _orderedButtons[index];
    button.element.setAttribute('aria-label', text);
    return _RestoreLabelDisposable(button, _items[index].text);
  }
}

class _NoOpDisposable {
  void dispose() {}
}

class _RestoreLabelDisposable {
  _RestoreLabelDisposable(this.button, this.label);
  final RadioButton button;
  final String label;
  void dispose() => button.element.setAttribute('aria-label', label);
}
