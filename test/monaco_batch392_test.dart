import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/view_layout/line_decorations.test.dart'
    as ld;

void main() {
  group('lineDecorations.test.ts (1:1 translated mocha suite)', () {
    test('all 8 cases', () => ld.runAll());
  });
}
