// 1:1 replay of linesTextBufferBuilder.test.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/lines_text_buffer/lines_text_buffer_builder.test.dart'
    as official;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch733_truth.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  test('official suite replayed against TS truth', () {
    official.runAll();
    for (final Object? raw in (_truth['cases'] as List<Object?>)) {
      final List<Object?> entry = raw as List<Object?>;
      final String name = entry[0] as String;
      final List<Object?> ts =
          (((entry[1] as Map<String, Object?>)['asserts'] as List<Object?>)
              .map((Object? a) => (a as List<Object?>)[1])
              .toList());
      expect(official.linesTextBufferBuilderRecords[name], equals(ts),
          reason: name);
    }
  });
}
