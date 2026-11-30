// batch915: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/originalEditorInlineDiffView.ts
//
// Truth source: tool/ts2dart/_batch915_truth.cjs (real TS
// `allowsTrueInlineDiffRendering`). Values below are its output.
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/common/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/original_editor_inline_diff_view.dart'
    show OriginalEditorInlineDiffView, allowsTrueInlineDiffRendering;

DetailedLineRangeMapping _mapping(List<RangeMapping>? innerChanges) =>
    DetailedLineRangeMapping(LineRange(1, 2), LineRange(1, 2), innerChanges);

void main() {
  test('allowsTrueInlineDiffRendering: no innerChanges -> false', () {
    expect(allowsTrueInlineDiffRendering(_mapping(null)), isFalse);
  });

  test('allowsTrueInlineDiffRendering: all single-line -> true', () {
    final mapping = _mapping(<RangeMapping>[
      RangeMapping(Range(1, 1, 1, 4), Range(2, 1, 2, 4)),
      RangeMapping(Range(3, 1, 3, 2), Range(4, 1, 4, 2)),
    ]);
    expect(allowsTrueInlineDiffRendering(mapping), isTrue);
  });

  test('allowsTrueInlineDiffRendering: one multi-line -> false', () {
    final mapping = _mapping(<RangeMapping>[
      RangeMapping(Range(1, 1, 1, 4), Range(2, 1, 2, 4)),
      RangeMapping(Range(3, 1, 5, 2), Range(6, 1, 6, 2)),
    ]);
    expect(allowsTrueInlineDiffRendering(mapping), isFalse);
  });

  test('OriginalEditorInlineDiffView.supportsInlineDiffRendering delegates', () {
    final mapping = _mapping(<RangeMapping>[
      RangeMapping(Range(1, 1, 1, 2), Range(1, 3, 1, 4)),
    ]);
    expect(OriginalEditorInlineDiffView.supportsInlineDiffRendering(mapping),
        isTrue);
    expect(
        OriginalEditorInlineDiffView.supportsInlineDiffRendering(_mapping(null)),
        isFalse);
  });
}