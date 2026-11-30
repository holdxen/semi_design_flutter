import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/text_model_tokens.test.dart'
    as tmt;

void main() {
  group('textModelTokens.test.ts (1:1 translated mocha suite)', () {
    test('all 2 cases', () => tmt.runAll());
  });
}
