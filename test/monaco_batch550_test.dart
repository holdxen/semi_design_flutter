// 1:1 replay of platform/quickinput/browser/tree/quickInputTreeAccessibilityProvider.ts.
// Truth: tool/ts2dart/_batch550_truth.cjs -> batch550_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_tree_accessibility_provider.dart'
    show QuickTreeAccessibilityProvider;
import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_tree_filter.dart'
    show IQuickTreeItem;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch550_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _CheckEvent {
  _CheckEvent(this.item);
  final Object item;
}

class _Item implements IQuickTreeItem {
  _Item({this.label = 'Alpha', this.description, this.ariaLabel, this.checked});
  @override
  final String label;
  @override
  final String? description;
  final String? ariaLabel;
  final Object? checked;
  @override
  Object? get children => null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Emitter<Object> checked = Emitter<Object>();
  final QuickTreeAccessibilityProvider<_Item> provider =
      QuickTreeAccessibilityProvider<_Item>(checked.event);

  for (final String name in <String>[
    'widgetAria',
    'widgetRole',
    'role',
    'label',
    'overrideAria'
  ]) {
    test('$name matches real TS truth', () {
      final Object? actual = switch (name) {
        'widgetAria' => provider.getWidgetAriaLabel(),
        'widgetRole' => provider.getWidgetRole(),
        'role' => provider.getRole(_Item()),
        'label' => provider.getAriaLabel(
            _Item(label: '\$(sym)Alpha', description: '\$(sym)Beta')),
        _ => provider.getAriaLabel(
            _Item(ariaLabel: 'Custom', label: 'Alpha', description: 'Beta')),
      };
      expect(actual, expected[name], reason: name);
    });
  }

  for (final String value in <String>['true', 'mixed', 'false', 'undefined']) {
    test('checked:$value matches real TS truth', () {
      final Object? checkedValue = value == 'true'
          ? true
          : value == 'mixed'
              ? 'mixed'
              : value == 'false'
                  ? false
                  : null;
      expect(provider.isChecked(_Item(checked: checkedValue))!.value,
          expected['checked:$value'],
          reason: value);
    });
  }

  test('onDidChange filters by item identity', () {
    final _Item item = _Item(checked: true);
    int fired = 0;
    provider.isChecked(item)!.onDidChange(() {
      fired++;
    });
    (checked as dynamic).fire(_CheckEvent(_Item()));
    expect(fired, expected['filteredOut']);
    (checked as dynamic).fire(_CheckEvent(item));
    expect(fired, expected['filteredIn']);
  });
}
