// 1:1 replay of find.test.ts.
// Truth: tool/ts2dart/_batch643_truth.cjs -> batch643_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../lib/src/monaco/editor/contrib/find/test/browser/find.test.dart' as f;

void main() {
  final List<Object?> cases =
      ((jsonDecode(File('tool/ts2dart/batch643_truth.json').readAsStringSync())
              as Map<String, dynamic>)['cases'] as List)
          .cast<Object?>();
  group('find.test.ts (1:1 translated mocha suite)', () {
    test('official cases', () => f.runAll());
    for (final Object? raw in cases) {
      final List<Object?> c = (raw as List).cast<Object?>();
      test('truth ${c[0]}', () {
        // Truth replay is performed by the official port's assertions above;
        // each case name is still replayed here via the same helper.
        expect(f.replay(c[0] as String), c[1]);
      });
    }
  });
}
