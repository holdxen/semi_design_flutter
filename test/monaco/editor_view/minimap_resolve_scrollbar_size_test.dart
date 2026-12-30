// `MinimapVerticalMapping.resolve`'s null-layout fallback reads the
// `scrollbar.verticalScrollbarSize` option in `minimapLeft`, like every
// other `minimapLeft` computation (upstream `editorOptions.ts:2999` with
// `verticalScrollbarWidth = scrollbar.verticalScrollbarSize` at `:3042`,
// default 14 at `:4317`).
//
// `resolve` only reaches its own `computeMinimapLayout` when the caller does
// not pass `layoutInfo` — the widget `build` (`editor_minimap.dart:2160`)
// and `MinimapPainter.paint` (`:2560`) both do, so this is the standalone
// path (tests, hosts without a precomputed layout). Without the option
// threaded through it the fallback silently used the parameter default `14`
// and disagreed with `getLayoutInfo().minimap.minimapLeft` for a non-default
// `verticalScrollbarSize`.
//
// RED (wave184): against the pristine tree this file does not compile —
// `resolve` has no `verticalScrollbarSize` parameter; with the parameter
// present but not threaded into `computeMinimapLayout` the non-default case
// fails `Expected: 616 / Actual: 702`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';

void main() {
  group('MinimapVerticalMapping.resolve — verticalScrollbarSize fallback', () {
    MinimapVerticalMapping resolveWith({
      double verticalScrollbarSize = 14,
      MinimapSide side = MinimapSide.right,
    }) => MinimapVerticalMapping.resolve(
      lineHeight: 20,
      scrollTop: 0,
      viewportHeight: 200,
      documentLineCount: 60,
      size: MinimapSize.proportional,
      outerHeight: 200,
      minimapWidth: 84,
      outerWidth: 800,
      side: side,
      verticalScrollbarSize: verticalScrollbarSize,
    );

    test('a non-default option moves the fallback minimapLeft '
        '(editorOptions.ts:2999,3042)', () {
      final MinimapLayoutInfo info = resolveWith(verticalScrollbarSize: 100)
          .layoutInfo;
      // 800 - 84 - 100, not 800 - 84 - 14.
      expect(info.minimapLeft, 616);
      // `side: left` is 0 whatever the option is (`editorOptions.ts:2999`).
      expect(
        resolveWith(
          verticalScrollbarSize: 100,
          side: MinimapSide.left,
        ).layoutInfo.minimapLeft,
        0,
      );
    });

    test('the default stays byte-identical to the literal 14', () {
      final MinimapLayoutInfo info = resolveWith().layoutInfo;
      expect(info.minimapLeft, 800 - 84 - 14);
      expect(resolveWith(side: MinimapSide.left).layoutInfo.minimapLeft, 0);
    });
  });
}
