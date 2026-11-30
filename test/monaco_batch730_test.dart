// 1:1 replay of messageController.test.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/message/test/browser/message_controller.test.dart'
    as official;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch730_truth.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  test('official suite replayed against TS truth', () {
    official.runAll();
    final Map<String, Object?> expected =
        ((_truth['cases'] as List<Object?>).first as List<Object?>)[1]
            as Map<String, Object?>;
    final String encoded =
        ((expected['asserts'] as List<Object?>).single as List<Object?>)[1]
            as String;
    final List<Object?> ts = jsonDecode(encoded) as List<Object?>;
    final List<Object?> actual =
        (official.messageControllerRecords['markdownImages'] as List<Object?>)
            .map((Object? v) => '$v')
            .toList();
    expect(actual, equals(ts));
  });
}
