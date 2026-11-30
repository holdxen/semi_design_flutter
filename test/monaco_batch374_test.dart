import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/test/browser/indent_fold.test.dart'
    as indent_fold;

void main() {
  group('indentFold.test.ts (1:1 translated mocha suite)', () {
    test('Limit by indent', indent_fold.runAll);
  });
}
