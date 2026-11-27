// 1:1 replay of base/browser/contextmenu.ts.
// Truth: tool/ts2dart/_batch576_truth.cjs -> batch576_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/contextmenu.dart'
    show IContextMenuDelegate, getContextMenuAutoSelectItem;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch576_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Delegate implements IContextMenuDelegate {
  _Delegate(this.autoSelectItem);
  @override
  final Object? autoSelectItem;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final List<Object> actions = <Object>[
    _Delegate(null),
    _Delegate(null),
    _Delegate(null)
  ];
  final Map<String, Object?> values = <String, Object?>{
    'true': true,
    'false': false,
    'zero': 0,
    'one': 1,
    'last': 2,
    'outOfRange': 3,
    'negative': -1,
    'fraction': 1.5,
    'nan': double.nan,
    'undefined': null,
  };

  for (final MapEntry<String, Object?> entry in values.entries) {
    test('autoSelect ${entry.key} matches real TS truth', () {
      expect(getContextMenuAutoSelectItem(_Delegate(entry.value), actions),
          expected[entry.key]);
    });
  }
  test('empty actions matches real TS truth', () {
    expect(getContextMenuAutoSelectItem(_Delegate(0), <Object>[]),
        expected['emptyActions']);
  });
}
