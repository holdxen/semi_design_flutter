// 1:1 replay of editor/contrib/quick_access/test/browser/gotoLineQuickAccess.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/quick_access/test/browser/goto_line_quick_access.test.dart'
    as official;

void main() {
  test('the official GotoLineQuickAccess suite runs', () {
    official.runAll();
  });
}
