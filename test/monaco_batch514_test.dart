// 1:1 replay of editor/contrib/colorPicker/test/browser/colorPickerPointerMonitor.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/browser/color_picker_pointer_monitor.test.dart'
    as official;

void main() {
  test('the official Color picker pointer monitors suite runs', () {
    official.runAll();
  });
}
