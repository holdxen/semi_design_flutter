// 1:1 replay of platform/quickinput/browser/tree/quickInputTree.ts.
// Truth: tool/ts2dart/_batch558_truth.cjs -> batch558_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/platform/quickinput/browser/tree/quick_input_tree.dart'
    show getParentNodeState;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch558_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Item {
  _Item(this.checked);
  final Object? checked;
}

class _Node {
  _Node(this.element);
  final Object? element;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Map<String, List<Object?>> cases = <String, List<Object?>>{
    'empty': <Object?>[],
    'true': <Object?>[_Node(_Item(true)), _Node(_Item(true))],
    'false': <Object?>[_Node(_Item(false)), _Node(_Item(false))],
    'mixed': <Object?>[_Node(_Item('mixed')), _Node(_Item('mixed'))],
    'mixTrueFalse': <Object?>[_Node(_Item(true)), _Node(_Item(false))],
    'mixTrueMixed': <Object?>[_Node(_Item(true)), _Node(_Item('mixed'))],
    'mixFalseMixed': <Object?>[_Node(_Item(false)), _Node(_Item('mixed'))],
    'all': <Object?>[_Node(_Item(true)), _Node(_Item(false)), _Node(_Item('mixed'))],
    'nullItem': <Object?>[null, _Node(_Item(true))],
  };
  for (final MapEntry<String, Object?> entry in expected.entries) {
    test('getParentNodeState ${entry.key} matches real TS truth', () {
      expect(getParentNodeState(cases[entry.key]!), entry.value,
          reason: entry.key);
    });
  }
}
