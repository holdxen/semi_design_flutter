import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/services/languagesAssociations.test.dart'
    as la;

void main() {
  group('languagesAssociations.test.ts (1:1 translated mocha suite)', () {
    test('all 10 cases', () => la.runAll());
  });
}
