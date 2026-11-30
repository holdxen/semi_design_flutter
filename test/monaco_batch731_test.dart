// 1:1 replay of cursor.integrationTest.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/controller/cursor.integration_test.dart'
    as official;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch731_truth.json').readAsStringSync())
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
    final Map<String, Object?> ts =
        jsonDecode(encoded) as Map<String, Object?>;
    expect(official.cursorIntegrationRecords['issue23913'], equals(ts));
  });
}
