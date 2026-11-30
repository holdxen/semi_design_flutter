import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/linesOperations/test/browser/sort_lines_command.test.dart'
    as slc;

void main() {
  group('sortLinesCommand.test.ts (1:1 translated mocha suite)', () {
    test('all 7 cases', () => slc.runAll());
  });
}
