import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/textModelSearch.test.dart'
    as tms;

void main() {
  group('textModelSearch.test.ts core cases (1:1 translated mocha suite)', () {
    test('all 11 core cases', () => tms.runAll());
  });
}
