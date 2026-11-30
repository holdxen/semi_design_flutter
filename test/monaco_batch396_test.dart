import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/commands/shift_command.test.dart'
    as sc;

void main() {
  group('shiftCommand.test.ts core cases (1:1 translated mocha suite)', () {
    test('6 core cases', () => sc.runAll());
  });
}
