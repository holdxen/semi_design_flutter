// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/quickinput/browser/tree/quickInputTreeAccessibilityProvider.ts
// (44 lines). Translated 1:1. Do not refactor.
//
// Adaptations: AriaRole / CheckBoxAccessibleState / accessibility interfaces
// are file-local carriers; `checked` is read structurally from quick items.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart'
    show Event, IValueWithChangeEvent, eventFilter;
import '../../../../base/common/icon_labels.dart' show getCodiconAriaLabel;
import '../../../../nls.dart' show localize;
import './quick_input_tree_filter.dart' show IQuickTreeItem;

/// 1:1: `AriaRole` subset.
class AriaRole {
  const AriaRole._();
  static const String tree = 'tree';
  static const String checkbox = 'checkbox';
}

/// Accessibility provider for QuickTree.
class QuickTreeAccessibilityProvider<T extends IQuickTreeItem> {
  QuickTreeAccessibilityProvider(this.onCheckedEvent);

  final Event<Object> onCheckedEvent;

  String getWidgetAriaLabel() => localize('quickTree', 'Quick Tree');

  String getAriaLabel(T element) {
    final dynamic e = element;
    final String? aria = e.ariaLabel as String?;
    if (aria != null && aria.isNotEmpty) return aria;
    return <Object?>[e.label, e.description]
        .map((Object? s) => getCodiconAriaLabel(s as String?))
        .where((String s) => s.isNotEmpty)
        .join(', ');
  }

  String getWidgetRole() => AriaRole.tree;

  String getRole(T element) => AriaRole.checkbox;

  IValueWithChangeEvent<Object>? isChecked(T element) {
    final dynamic e = element;
    return _CheckedValue(element, e.checked, onCheckedEvent);
  }
}

class _CheckedValue implements IValueWithChangeEvent<Object> {
  _CheckedValue(this.element, this.checked, this.onCheckedEvent);

  final Object element;
  final Object? checked;
  final Event<Object> onCheckedEvent;

  @override
  Object get value => checked == 'mixed' ? 'mixed' : checked == true;

  @override
  Event<void> get onDidChange =>
      (dynamic listener, [dynamic thisArgs, dynamic disposables]) =>
          eventFilter<Object>(onCheckedEvent, (dynamic ev) =>
              identical((ev as dynamic).item, element))((dynamic _) =>
              Function.apply(listener as Function, const <Object>[]));
}
