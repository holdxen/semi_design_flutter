// 1:1 replay of base/browser/ui/table/table.ts.
// Truth: tool/ts2dart/_batch542_truth.cjs -> batch542_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/ui/table/table.dart' show TableError;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch542_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  for (final dynamic raw in (truth['cases'] as List<dynamic>)) {
    test('TableError ${raw[0]} matches real TS truth', () {
      expect(TableError('user', 'bad thing').message, raw[1]);
    });
  }
}
