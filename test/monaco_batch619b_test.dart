// 1:1 replay of editor/test/common/model/editStack.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/common/model/edit_stack.test.dart' as official;

void main() {
  test('the official EditStack suite runs', () {
    official.runAll();
  });
}
