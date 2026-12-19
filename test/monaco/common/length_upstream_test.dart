// Port of VSCode `bfbf12b35b9`
// `src/vs/editor/test/common/model/bracketPairColorizer/length.test.ts`
// (suite `Bracket Pair Colorizer - Length`, 2 `test(...)` cases, 0 skips).
//
// Both cases are copied assertion-for-assertion. `toStr(length)` is upstream's
// `lengthToObj(length).toString()`; the port's `TextLength.toString()` prints
// `'<lineCount>,<columnCount>'`, the same shape as upstream `LengthObj`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/length.dart';

void main() {
  group('Bracket Pair Colorizer - Length', () {
    String toStr(Length length) => lengthToObj(length).toString();

    test('Basic', () {
      final Length l1 = toLength(100, 10);
      expect(lengthToObj(l1).lineCount, 100);
      expect(lengthToObj(l1).columnCount, 10);

      expect(toStr(lengthAdd(l1, toLength(100, 10))), '200,10');
      expect(toStr(lengthAdd(l1, toLength(0, 10))), '100,20');
    });

    test('lengthDiffNonNeg', () {
      expect(
        toStr(
          lengthDiffNonNegative(toLength(100, 10), toLength(100, 20)),
        ),
        '0,10',
      );

      expect(
        toStr(
          lengthDiffNonNegative(toLength(100, 10), toLength(101, 20)),
        ),
        '1,20',
      );

      expect(
        toStr(
          lengthDiffNonNegative(toLength(101, 30), toLength(101, 20)),
        ),
        '0,0',
      );

      expect(
        toStr(
          lengthDiffNonNegative(toLength(102, 10), toLength(101, 20)),
        ),
        '0,0',
      );
    });
  });
}
