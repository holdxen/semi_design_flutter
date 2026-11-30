import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/caret_operations/test/browser/move_carret_command.test.dart'
    as mct;

void main() {
  group('moveCarretCommand.test.ts (1:1 translated mocha suite)', () {
    test('all 4 cases', () => mct.runAll());
  });
}
