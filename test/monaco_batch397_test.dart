import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/services/unicode_text_model_highlighter.test.dart'
    as uh;

void main() {
  group('unicodeTextModelHighlighter.test.ts (1:1 translated mocha suite)', () {
    test('computeUnicodeHighlights #168068', () => uh.runAll());
  });
}
