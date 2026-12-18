// Upstream: `src/vs/editor/test/common/model/model.line.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/editor_view/layers/indent_guides_layer.dart`
// (`computeIndentLevel`, ported from `src/vs/editor/common/model/utils.ts`;
// upstream `model.line.test.ts` imports it from `common/model/utils.js`).
//
// Every expectation is copied verbatim from the upstream `assertIndentLevel`
// calls (`assert.strictEqual(computeIndentLevel(text, tabSize), expected, text)`);
// nothing is derived from the Dart implementation.
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * lib used to keep `computeIndentLevel` as the library-private
//    `_computeIndentLevel`, observable only through
//    `computeSimpleIndentGuides` (which rounds the indent up to whole tab stops,
//    so `' Hello'` and `'   Hello'` were indistinguishable from `'\t'`). The
//    function is now the public `computeIndentLevel`, exactly like the upstream
//    `utils.ts` export, so the 14 upstream rows are asserted with the upstream
//    `tabSize` (4) and the upstream integers -1 / 0 / 1 / 3 / 4 / 5 / 8.
//  * `assertIndentLevel(text, expected, tabSize = 4)` becomes
//    `expect(computeIndentLevel(text, 4), expected, reason: text)`; the
//    `tabSize` default is the upstream one.
//  * a second group checks the alignment of that function with the guide layer:
//    `computeSimpleIndentGuides` derives each line's `guideCount` from it
//    (`ceil(indent / tabSize)`); this checks that the two stay aligned, not
//    only the raw indent columns.
//
// Ported: 1 of the 2 upstream `test(...)` cases in this file
// (`ModelLine - getIndentLevel` -> `getIndentLevel`). The second
// (`ModelLinesTokens` -> `insertion on empty line`) is out of scope: it drives
// `ManualTokenizationSupport` + `ContiguousMultilineTokensBuilder` +
// `LineTokens` token stores, none of which exist in this port (README).
import 'dart:ui' show Canvas, PictureRecorder, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/indent_guides_layer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// The guide rows `computeSimpleIndentGuides` emits at [tabSize], keyed by
/// 1-based line number.
Map<int, List<int>> _guideRowsAtTabSize(Document doc, int tabSize) {
  final List<IndentGuideRow> rows = computeSimpleIndentGuides(
    EditorLayerContext(
      canvas: Canvas(PictureRecorder()),
      document: doc,
      geometry: EditorLayerGeometry(
        viewport: const Size(400, 200),
        scrollTop: 0,
        scrollLeft: 0,
        lineHeight: 20,
        charWidth: 8,
        contentLeft: 50,
        paddingTop: 0,
        firstVisibleLine: 1,
        lastVisibleLine: doc.getLineCount(),
      ),
      selection: Range(1, 1, 1, 1),
      selections: <Range>[Range(1, 1, 1, 1)],
      focused: false,
    ),
    tabSize: tabSize,
    highlightActiveIndentGuide: false,
  );
  return <int, List<int>>{
    for (final IndentGuideRow r in rows) r.lineNumber: r.levels,
  };
}

void main() {
  // ---------------------------------------------------------------------------
  // Upstream: suite('ModelLine - getIndentLevel')
  // ---------------------------------------------------------------------------
  group('ModelLine - getIndentLevel', () {
    /// Upstream `assertIndentLevel(text, expected, tabSize)`.
    void assertIndentLevel(String text, int expected, [int tabSize = 4]) {
      expect(computeIndentLevel(text, tabSize), expected, reason: text);
    }

    test('getIndentLevel', () {
      assertIndentLevel('', -1);
      assertIndentLevel(' ', -1);
      assertIndentLevel('   \t', -1);
      assertIndentLevel('Hello', 0);
      assertIndentLevel(' Hello', 1);
      assertIndentLevel('   Hello', 3);
      assertIndentLevel('\tHello', 4);
      assertIndentLevel(' \tHello', 4);
      assertIndentLevel('  \tHello', 4);
      assertIndentLevel('   \tHello', 4);
      assertIndentLevel('    \tHello', 8);
      assertIndentLevel('     \tHello', 8);
      assertIndentLevel('\t Hello', 5);
      assertIndentLevel('\t \tHello', 8);
    });

    test('getIndentLevel drives the indent-guide row counts', () {
      // 1:1 `getLinesIndentGuides`: the guide count of a content line is
      // `ceil(computeIndentLevel(line, tabSize) / tabSize)`; the guides sit at
      // `(level - 1) * tabSize + 1` of the row.
      const int tabSize = 4;
      final Document doc = Document.create(
          '\tHello\n   Hello\n    \tHello\n\t \tHello\nHello');
      final Map<int, List<int>> rows = _guideRowsAtTabSize(doc, tabSize);

      // '\tHello' -> 4 -> ceil(4 / 4) == 1 guide at column 1.
      expect(rows[1], <int>[1]);
      // '   Hello' -> 3 -> ceil(3 / 4) == 1 guide at column 1.
      expect(rows[2], <int>[1]);
      // '    \tHello' -> 8 -> 2 guides at columns 1 and 5.
      expect(rows[3], <int>[1, 5]);
      // '\t \tHello' -> 8 -> 2 guides at columns 1 and 5.
      expect(rows[4], <int>[1, 5]);
      // 'Hello' -> 0 -> no guide row (the guide layer only materializes rows
      // that paint a rule).
      expect(rows[5], isNull);
    });
  });
}
