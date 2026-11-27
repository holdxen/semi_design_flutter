// 1:1 replay of editor/contrib/inlineCompletions/test/browser/longDistanceWidgetPlacement.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/inlineCompletions/test/browser/longDistanceWidgetPlacement.test.dart'
    as official;

void main() {
  test('the official WidgetPlacementContext suite runs', () {
    official.runAll();
  });
}
