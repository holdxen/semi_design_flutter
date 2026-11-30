// 1:1 replay of editor/contrib/inline_completions/test/browser/longDistanceWidgetPlacement.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/inline_completions/test/browser/long_distance_widget_placement.test.dart'
    as official;

void main() {
  test('the official WidgetPlacementContext suite runs', () {
    official.runAll();
  });
}
