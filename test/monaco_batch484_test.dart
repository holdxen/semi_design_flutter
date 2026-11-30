// 1:1 replay of editor/test/browser/view/viewLayer.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/browser/view/view_layer.test.dart' as official;

void main() {
  test('the official RenderedLinesCollection suite runs', () {
    official.runAll();
  });
}
