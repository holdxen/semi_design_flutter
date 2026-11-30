// 1:1 replay of scrollToReveal.test.ts.
// Truth: tool/ts2dart/_batch633_truth.cjs -> batch633_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../lib/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;
import '../lib/src/monaco/editor/contrib/inline_completions/test/browser/scroll_to_reveal.test.dart'
    as str;

void main() {
  final List<Object?> cases =
      ((jsonDecode(File('tool/ts2dart/batch633_truth.json').readAsStringSync())
              as Map<String, dynamic>)['cases'] as List)
          .cast<Object?>();
  group('scrollToReveal.test.ts (1:1 translated mocha suite)', () {
    test('official cases', () => str.runAll());
    for (final Object? c in cases) {
      final List<Object?> item = (c as List).cast<Object?>();
      test('truth ${item[0]}/${item[1]} [${item[2]},${item[3]})', () {
        final int actual = str.scrollToReveal(
          item[0] as int,
          item[1] as int,
          OffsetRange(item[2] as int, item[3] as int),
        ).newScrollPosition;
        assert(actual == item[4], 'expected ${item[4]}, got $actual');
      });
    }
  });
}
