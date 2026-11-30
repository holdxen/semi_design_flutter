import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/semantic_tokens/test/browser/get_semantic_tokens.test.dart'
    as gst;

void main() {
  group('getSemanticTokens.test.ts (1:1 translated mocha suite)', () {
    test('issue #136540', () => gst.runAll());
  });
}
