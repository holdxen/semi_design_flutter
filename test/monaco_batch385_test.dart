import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/modes/supports/on_enter.test.dart'
    as oe;

void main() {
  group('onEnter.test.ts (1:1 translated mocha suite)', () {
    test('all 4 cases', () => oe.runAll());
  });
}
