// 1:1 replay of editor/test/browser/config/editorConfiguration.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/browser/config/editor_configuration.test.dart'
    as official;

void main() {
  test('the official Common Editor Config suite runs', () {
    official.runAll();
  });
}
