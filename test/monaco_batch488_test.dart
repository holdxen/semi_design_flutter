// 1:1 replay of editor/test/common/modes/supports/characterPair.test.ts.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/common/modes/supports/character_pair.test.dart'
    as official;

void main() {
  test('the official CharacterPairSupport suite runs', () {
    official.runAll();
  });
}
