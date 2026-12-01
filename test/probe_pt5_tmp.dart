import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/textbuffer/piece_tree_base.dart';
import 'package:semi_design_flutter/src/textbuffer/piece_tree_types.dart';

void main() {
  test('minimal', () {
    final t = PieceTreeBase(
      <StringBufferHolder>[StringBufferHolder('abc', createLineStartsFast('abc'))],
      '\n', true);
    t.insert(1, 'XY');
    t.delete(1, 2);
    t.insert(1, 'XY');
    print('4 [${t.getLinesRawContent()}]');
  });
}
