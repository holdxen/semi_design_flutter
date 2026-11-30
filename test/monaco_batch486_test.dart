// 1:1 replay of editor/test/common/modes/linkComputer.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/common/modes/link_computer.test.dart'
    as official;

void main() {
  test('the official Link Computer suite runs', () {
    official.runAll();
  });
}
