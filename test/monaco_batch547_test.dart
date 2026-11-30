// 1:1 replay of platform/quickinput/browser/tree/quickInputTreeFilter.ts.
// Truth: tool/ts2dart/_batch547_truth.cjs -> batch547_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_tree_filter.dart'
    show IQuickTreeItem, QuickInputTreeFilter, TreeVisibility, TreeFilterDataResult;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch547_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Item implements IQuickTreeItem {
  _Item(this.label, this.description, this.children);
  @override
  final String label;
  @override
  final String? description;
  @override
  final Object? children;
}

Map<String, Object?> _norm(TreeFilterDataResult r) => <String, Object?>{
      'visibility': r.visibility,
      if (r.data.labelHighlights != null)
        'labelHighlights': r.data.labelHighlights!
            .map((m) => <String, Object>{'start': m.start, 'end': m.end})
            .toList(),
      if (r.data.descriptionHighlights != null)
        'descriptionHighlights': r.data.descriptionHighlights!
            .map((m) => <String, Object>{'start': m.start, 'end': m.end})
            .toList(),
    };

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  TreeFilterDataResult run(String name, QuickInputTreeFilter f) {
    switch (name) {
      case 'emptyParent':
        return f.filter(_Item('abc', '', const <Object>[]), TreeVisibility.Recurse);
      case 'emptyLeaf':
        return f.filter(_Item('abc', '', null), TreeVisibility.Recurse);
      case 'label':
        return f.filter(_Item('abc', '', null), TreeVisibility.Recurse);
      case 'noMatchLeaf':
      case 'parentVisible':
        return f.filter(_Item('abc', '', null),
            name == 'parentVisible' ? TreeVisibility.Visible : TreeVisibility.Recurse);
      case 'noMatchParent':
        return f.filter(_Item('abc', '', const <Object>[]), TreeVisibility.Recurse);
      case 'description':
        return f.filter(_Item('abc', 'a description', null), TreeVisibility.Recurse);
      default:
        return f.filter(_Item('abc', '', null), TreeVisibility.Recurse);
    }
  }

  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('QuickInputTreeFilter ${entry.key} matches real TS truth', () {
      final QuickInputTreeFilter filter = QuickInputTreeFilter();
      switch (entry.key) {
        case 'label':
        case 'noMatchLeaf':
        case 'noMatchParent':
        case 'parentVisible':
          filter.filterValue = 'xyz';
          if (entry.key == 'label') filter.filterValue = 'ab';
          break;
        case 'description':
          filter.filterValue = 'desc';
          filter.matchOnLabel = false;
          filter.matchOnDescription = true;
          break;
        case 'disabled':
          filter.filterValue = 'ab';
          filter.matchOnLabel = false;
          break;
      }
      expect(_norm(run(entry.key, filter)), entry.value, reason: entry.key);
    });
  }
}
