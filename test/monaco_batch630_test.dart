// 1:1 replay of codeActionKeybindingResolver.test.ts.
// Truth: tool/ts2dart/_batch630_truth.cjs -> batch630_truth.json.
import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/contrib/code_action/test/browser/code_action_keybinding_resolver.test.dart'
    as car;

void main() {
  group('codeActionKeybindingResolver.test.ts (1:1 translated mocha suite)', () {
    test('all 3 cases', () => car.runAll());
  });
}
