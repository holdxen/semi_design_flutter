// 1:1 replay of platform/quickinput/browser/tree/quickInputDelegate.ts.
// Truth: tool/ts2dart/_batch549_truth.cjs -> batch549_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_delegate.dart'
    show QuickInputTreeDelegate;
import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_tree_filter.dart'
    show IQuickTreeItem;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch549_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Item implements IQuickTreeItem {
  @override
  String get label => 'x';
  @override
  String? get description => null;
  @override
  Object? get children => null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final QuickInputTreeDelegate<_Item> delegate = QuickInputTreeDelegate<_Item>();
  test('height matches real TS truth', () {
    expect(delegate.getHeight(_Item()), expected['height']);
  });
  test('template id matches real TS truth', () {
    expect(delegate.getTemplateId(_Item()), expected['template']);
  });
}
