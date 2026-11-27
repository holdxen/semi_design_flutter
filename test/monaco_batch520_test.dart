// 1:1 replay of editor/test/browser/services/decorationRenderOptions.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/browser/services/decorationRenderOptions.test.dart'
    as official;

void main() {
  test('the official Decoration Render Options suite runs', () {
    official.runAll();
  });
}
