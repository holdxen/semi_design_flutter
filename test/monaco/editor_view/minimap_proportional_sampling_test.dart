// `editor.minimap.size: proportional` never samples the document: upstream's
// sampled-lines list (`MinimapSamplingState`) exists only behind
// `minimapIsSampling`, which `_computeMinimapLayout` writes inside its
// `fill`/`fit` branch. A proportional long document is a sliding window of
// consecutive view lines instead (`MinimapLayout.create`).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `common/config/editorOptions.ts:2903` — `let minimapIsSampling =
//     false;` initialised before the size branch;
//   * `editorOptions.ts:2907,2915-2924` — the ONLY writes:
//     `if (minimapSize === 'fill' || minimapSize === 'fit') { … if (ratio >
//     1) { minimapHeightIsEditorHeight = true; minimapIsSampling = true;
//     minimapScale = 1; minimapLineHeight = 1; … } }`;
//   * `browser/viewParts/minimap/minimap.ts:142` — `this.isSampling =
//     minimapLayout.minimapIsSampling;`, and `minimap.ts:721-723` —
//     `MinimapSamplingState.compute` returns `[null, []]` unless
//     `options.isSampling`, so a proportional editor has no sampled-lines
//     list at all;
//   * `minimap.ts:449-495` (`MinimapLayout.create`) — proportional renders a
//     window of CONSECUTIVE view lines (`startLineNumber … endLineNumber`,
//     `getYForLineNumber` at `:278-280` = `(lineNumber - startLineNumber +
//     topPaddingLineCount) * minimapLineHeight`); `getLineCount` /
//     `getLineContent` / `getMinimapLinesRenderingData` / `revealLineNumber`
//     (`minimap.ts:1127-1163,1239-1242`) map through
//     `minimapLines[lineNumber - 1]` only when the sampling state exists;
//   * `editorLayoutProvider.test.ts:474,498` — the proportional layout cases
//     expect `minimapIsSampling: false`, `:555-650` — only the `fill`/`fit`
//     ("cover"/"contain") cases flip it to `true`;
//   * `editorOptions.ts:2806-2824` `computeContainedMinimapLineCount`
//     (`desiredRatio`, `minimapLineCount`) has exactly two callers:
//     `editorOptions.ts:2909` (the `fill`/`fit` branch) and
//     `minimap.ts:727` (inside the gated `MinimapSamplingState.compute`).
//
// The port matches both halves: `computeMinimapLayout`
// (`editor_minimap.dart:373-509`) only enters the sampling math for
// `fill`/`fit`, and `MinimapVerticalMapping.minimapRowForViewLine` returns
// the view line itself when `!isSampling` (`editor_minimap.dart:1070,
// 1098-1106`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';

void main() {
  group('proportional never samples (editorOptions.ts:2903,2907,2924)', () {
    test('computeMinimapLayout keeps the sampling fields empty', () {
      // The same 100000-line document the `fill` case below samples — the
      // gate is the size, not the length.
      final MinimapLayoutInfo proportional = computeMinimapLayout(
        size: MinimapSize.proportional,
        outerWidth: 800,
        outerHeight: 200,
        lineHeight: 20,
        viewLineCount: 100000,
        minimapWidth: 84,
      );
      expect(proportional.minimapIsSampling, isFalse);
      expect(proportional.samplingRatio, 0);
      expect(proportional.samplingLineCount, 0);
      expect(proportional.minimapHeightIsEditorHeight, isFalse);
      // `minimapLineHeight = BASE_CHAR_HEIGHT * minimapScale = 2 * 1`
      // (`editorOptions.ts:2905`); sampling would force it to 1 and
      // `minimapScale` to 1.
      expect(proportional.minimapLineHeight, 2);
      expect(proportional.minimapScale, 1);

      final MinimapLayoutInfo fill = computeMinimapLayout(
        size: MinimapSize.fill,
        outerWidth: 800,
        outerHeight: 200,
        lineHeight: 20,
        viewLineCount: 100000,
        minimapWidth: 84,
      );
      expect(fill.minimapIsSampling, isTrue);
      expect(fill.minimapHeightIsEditorHeight, isTrue);
      expect(fill.minimapLineHeight, 1);
      expect(fill.samplingLineCount, greaterThan(0));
      expect(fill.samplingRatio, greaterThan(1));
    });

    test(
      'the mapping keeps consecutive view lines per row (no sampled list)',
      () {
        final MinimapVerticalMapping mapping = MinimapVerticalMapping.resolve(
          lineHeight: 20,
          scrollTop: 1000,
          viewportHeight: 200,
          documentLineCount: 100000,
          size: MinimapSize.proportional,
          outerHeight: 200,
          minimapWidth: 84,
          outerWidth: 800,
        );
        expect(mapping.isContained, isFalse);
        expect(mapping.isSampling, isFalse);
        // `kMinimapLineHeight * fontScale` — the proportional 2px row
        // (`editorOptions.ts:2905`), not the sampled 1px row.
        expect(mapping.rowHeight, 2);
        // `modelLineToMinimapLine` (`minimap.ts:833-836`) exists only behind
        // the sampled list; without one a view line maps to itself.
        expect(mapping.minimapRowForViewLine(77777), 77777);
        // Rows are the consecutive window lines: `scrollTop 1000 /
        // lineHeight 20` puts line 51 at row y 0, then one view line per 2px
        // row. This pin resolves the mapping WITHOUT a slider, so the bare
        // window starts at the viewport; the widget and the painter re-anchor
        // it under the slider right after `resolveMinimapSlider`
        // (`MinimapVerticalMapping.withSliderTop`, upstream anchors the same
        // consecutive window so the slider covers the viewport,
        // `minimap.ts:449-495`) — pinned in
        // `minimap_proportional_window_anchor_test.dart`. Sampling is a
        // separate question (proportional never samples), so both draw
        // consecutive lines here.
        expect(mapping.viewLineAtY(0), 51);
        expect(mapping.viewLineAtY(2), 52);
        expect(mapping.viewLineAtY(198), 150);
        // paint (`yForViewLine`) and hit-test (`viewLineAtY`) stay inverses
        // for every row of the window — a sampled list would break this.
        for (final int line in <int>[51, 52, 100, 150]) {
          expect(mapping.viewLineAtY(mapping.yForViewLine(line)), line);
        }
      },
    );
  });
}
