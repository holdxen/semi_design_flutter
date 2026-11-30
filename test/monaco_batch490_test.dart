// 1:1 replay of editor/test/common/services/languagesRegistry.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/common/services/languages_registry.test.dart'
    as official;

void main() {
  test('the official LanguagesRegistry suite runs', () {
    official.runAll();
  });
}
