import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/test/browser/folding_model.test.dart'
    as fm_test;

void main() {
  group('foldingModel.test.ts (1:1 translated mocha suite)', () {
    test('all 22 cases', () => fm_test.runAll());
  });
}
