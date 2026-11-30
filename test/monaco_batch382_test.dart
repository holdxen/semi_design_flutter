import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/text_model_search.test.dart'
    as tms;

void main() {
  group('textModelSearch.test.ts (1:1 translated mocha suite)', () {
    test('all 38 cases', () => tms.runAll());
  });
}
