import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/editor_state/test/browser/editor_state.test.dart'
    as es;

void main() {
  group('editorState.test.ts (1:1 translated mocha suite)', () {
    test('all 6 cases', () => es.runAll());
  });
}
