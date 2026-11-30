// 1:1 replay of editor/test/common/core/lineTokens.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/common/core/line_tokens.test.dart'
    as official;

void main() {
  test('the official LineTokens suite runs', () {
    official.runAll();
  });
}
