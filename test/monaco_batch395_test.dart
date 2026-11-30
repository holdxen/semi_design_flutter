import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/test/browser/hover_utils.test.dart'
    as hu;

void main() {
  group('hoverUtils.test.ts (1:1 translated mocha suite)', () {
    test('all cases', () => hu.runAll());
  });
}
