// Upstream: `src/vs/editor/test/common/core/lineRange.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/diff/line_range.dart` (`LineRange` / `LineRangeSet`,
// ported 1:1 from `src/vs/editor/common/core/ranges/lineRange.ts`).
//
// Every expectation below is copied from the upstream `assert.*` calls in the
// upstream test file. No expectation was derived from the Dart implementation.
// All 4 upstream `test(...)` cases are ported (none skipped).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/line_range.dart';

void main() {
  group('LineRange (upstream common/core/lineRange.test.ts)', () {
    test('contains', () {
      final LineRange r = LineRange(2, 3);
      expect(r.contains(1), false);
      expect(r.contains(2), true);
      expect(r.contains(3), false);
      expect(r.contains(4), false);
    });
  });

  group('LineRangeSet (upstream common/core/lineRange.test.ts)', () {
    test('addRange', () {
      final LineRangeSet set = LineRangeSet();
      set.addRange(LineRange(2, 3));
      set.addRange(LineRange(3, 4));
      set.addRange(LineRange(10, 20));
      expect(set.toString(), '[2,4), [10,20)');

      set.addRange(LineRange(3, 21));
      expect(set.toString(), '[2,21)');
    });

    test('getUnion', () {
      final LineRangeSet set1 = LineRangeSet(<LineRange>[
        LineRange(2, 3),
        LineRange(5, 7),
        LineRange(10, 20),
      ]);
      final LineRangeSet set2 = LineRangeSet(<LineRange>[
        LineRange(3, 4),
        LineRange(6, 8),
        LineRange(9, 11),
      ]);

      final LineRangeSet union = set1.getUnion(set2);
      expect(union.toString(), '[2,4), [5,8), [9,20)');
    });

    test('intersects', () {
      final LineRangeSet set1 = LineRangeSet(<LineRange>[
        LineRange(2, 3),
        LineRange(5, 7),
        LineRange(10, 20),
      ]);

      expect(set1.intersects(LineRange(1, 2)), false);
      expect(set1.intersects(LineRange(1, 3)), true);
      expect(set1.intersects(LineRange(3, 5)), false);
    });
  });
}
