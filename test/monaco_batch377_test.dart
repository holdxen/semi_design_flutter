import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/caretOperations/test/browser/moveCarretCommand.test.dart'
    as mct;

void main() {
  group('moveCarretCommand.test.ts (1:1 translated mocha suite)', () {
    test('all 4 cases', () => mct.runAll());
  });
}
