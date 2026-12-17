// Upstream: `src/vs/editor/test/common/core/positionOffsetTransformer.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `TextModel.getPositionAt` / `TextModel.getOffsetAt`
// (`lib/src/monaco/editor_view/text_model.dart` -> `Document` ->
// `PieceTreeTextBuffer`), the port's offset/position seam. Upstream tests the
// pure `PositionOffsetTransformer` (`common/core/text/positionToOffset.ts`);
// the port has no such stand-alone class and instead exposes the same
// offset <-> position mapping on the model (the only consumer of that mapping
// in this repository).
//
// Expectations are copied verbatim from the upstream assertions:
//   * `getPosition` maps offsets 0..end of `'123456\nabcdef\nghijkl\nmnopqr'`
//     to the listed `Position.toString()` values.
//   * `getOffset` asserts the round-trip `getOffset(getPosition(i)) == i` for
//     every in-document offset.
//
// Truncation (documented, see README.md `跳过明细与缺口`): upstream's
// `PositionOffsetTransformer.getPosition` extrapolates past the end of the
// document (line starts are stored by index, so offset 28 on a 27-character
// text yields `(4,8)`). The port's buffer-based `getPositionAt` clamps to the
// document end instead: `PieceTreeTextBuffer.getPositionAt(28)` returns
// `(4,7)`. The beyond-end column (the last upstream entry) is therefore omitted
// from `getPosition`; the assert for offset 27 — the last real position — is
// kept as upstream wrote it. Minimal repro:
//
//   final m = TextModel.createFromString('123456\nabcdef\nghijkl\nmnopqr');
//   m.getPositionAt(28); // -> (4,7); upstream PositionOffsetTransformer -> (4,8)
//
// `getOffset` intentionally stops before `str.length + 1`, exactly like
// upstream, so it is ported without truncation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';

const String _str = '123456\nabcdef\nghijkl\nmnopqr';

void main() {
  group('PositionOffsetTransformer (port: TextModel offset/position seam)', () {
    late TextModel model;

    setUp(() {
      model = TextModel.createFromString(_str);
    });

    tearDown(() {
      model.dispose();
    });

    test('getPosition', () {
      // Upstream `new OffsetRange(0, str.length + 2).map(i => t.getPosition(i)
      // .toString())`; the beyond-end entry (offset 28 -> '(4,8)') is omitted
      // because the port clamps to the document end (see file header).
      final List<String> actual = <String>[
        for (int i = 0; i < _str.length + 1; i++)
          model.getPositionAt(i).toString(),
      ];
      expect(actual, <String>[
        '(1,1)',
        '(1,2)',
        '(1,3)',
        '(1,4)',
        '(1,5)',
        '(1,6)',
        '(1,7)',
        '(2,1)',
        '(2,2)',
        '(2,3)',
        '(2,4)',
        '(2,5)',
        '(2,6)',
        '(2,7)',
        '(3,1)',
        '(3,2)',
        '(3,3)',
        '(3,4)',
        '(3,5)',
        '(3,6)',
        '(3,7)',
        '(4,1)',
        '(4,2)',
        '(4,3)',
        '(4,4)',
        '(4,5)',
        '(4,6)',
        '(4,7)',
      ]);
    });

    test('getOffset', () {
      for (int i = 0; i < _str.length + 1; i++) {
        final int offset =
            model.getOffsetAt(model.getPositionAt(i).lineNumber,
                model.getPositionAt(i).column);
        expect(offset, i);
      }
    });
  });
}
