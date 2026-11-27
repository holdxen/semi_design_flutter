// 1:1 replay of editor/contrib/quickAccess/test/browser/gotoLineQuickAccess.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/quickAccess/test/browser/gotoLineQuickAccess.test.dart'
    as official;

void main() {
  test('the official GotoLineQuickAccess suite runs', () {
    official.runAll();
  });
}
