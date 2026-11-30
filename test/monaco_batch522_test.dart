// 1:1 replay of editor/contrib/suggest/test/browser/suggestWidgetColors.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/suggest/test/browser/suggest_widget_colors.test.dart'
    as official;

void main() {
  test('the official SuggestWidgetColors suite runs', () {
    official.runAll();
  });
}
