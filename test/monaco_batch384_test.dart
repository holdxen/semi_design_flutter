import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/language_configuration.test.dart'
    as lc;

void main() {
  group('languageConfiguration.test.ts (1:1 translated mocha suite)', () {
    test('all 11 cases', () => lc.runAll());
  });
}
