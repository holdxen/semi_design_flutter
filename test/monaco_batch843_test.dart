// batch843 replay: pieceTreeTextBuffer.test.ts (official buffer suites).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/model/piece_tree_text_buffer/piece_tree_text_buffer.test.dart'
    as official;

void main() {
  test('official pieceTreeTextBuffer suites replayed against TS trace', () {
    official.runAll();
    expect(
      official.mismatches,
      isEmpty,
      reason: official.mismatches.take(10).join('\n'),
    );
    expect(official.cases.length, greaterThan(0));
  });
}
