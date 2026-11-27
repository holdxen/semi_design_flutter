// 1:1 replay of editor/standalone/test/browser/standaloneCodeEditor.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/standalone/test/browser/standaloneCodeEditor.test.dart'
    as official;

void main() {
  test('the official Standalone editor Markdown images suite runs', () {
    official.runAll();
  });
}
