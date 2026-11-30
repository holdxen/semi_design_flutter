// 1:1 replay of editor/contrib/line_selection/test/browser/lineSelection.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/line_selection/test/browser/line_selection.test.dart'
    as official;

void main() {
  test('the official LineSelection suite runs', () {
    official.runAll();
  });
}
