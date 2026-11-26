import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/editorState/test/browser/editorState.test.dart'
    as es;

void main() {
  group('editorState.test.ts (1:1 translated mocha suite)', () {
    test('all 6 cases', () => es.runAll());
  });
}
