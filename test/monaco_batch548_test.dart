// 1:1 replay of platform/quickinput/browser/tree/quickInputTreeSorter.ts.
// Truth: tool/ts2dart/_batch548_truth.cjs -> batch548_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_tree_filter.dart'
    show IQuickTreeItem;
import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_tree_sorter.dart'
    show QuickInputTreeSorter;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch548_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Item implements IQuickTreeItem {
  _Item(this.label, this.description);
  @override
  final String label;
  @override
  final String? description;
  @override
  Object? get children => null;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Map<String, List<IQuickTreeItem>> pairs = <String, List<IQuickTreeItem>>{
    'lt': <IQuickTreeItem>[_Item('a', ''), _Item('b', '')],
    'gt': <IQuickTreeItem>[_Item('b', ''), _Item('a', '')],
    'tieBoth': <IQuickTreeItem>[_Item('a', 'x'), _Item('a', 'y')],
    'tieLeftOnly': <IQuickTreeItem>[_Item('a', 'x'), _Item('a', '')],
    'tieRightOnly': <IQuickTreeItem>[_Item('a', ''), _Item('a', 'y')],
    'tieNone': <IQuickTreeItem>[_Item('a', ''), _Item('a', '')],
    'disabled': <IQuickTreeItem>[_Item('b', ''), _Item('a', '')],
  };
  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('QuickInputTreeSorter ${entry.key} matches real TS truth', () {
      final QuickInputTreeSorter sorter = QuickInputTreeSorter();
      if (entry.key == 'disabled') sorter.sortByLabel = false;
      if (entry.key == 'default' || entry.key == 'disabled') {
        expect(<Object?>[sorter.sortByLabel, sorter.compare(pairs[entry.key == 'default' ? 'gt' : entry.key]![0],
            pairs[entry.key == 'default' ? 'gt' : entry.key]![1])],
            entry.value);
      } else {
        final List<IQuickTreeItem> p = pairs[entry.key]!;
        expect(sorter.compare(p[0], p[1]), entry.value, reason: entry.key);
      }
      sorter.dispose();
    });
  }
}
