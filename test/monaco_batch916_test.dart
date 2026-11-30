// batch916: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/
// longDistanceHint/longDistancePreviewEditor.ts
//
// Truth source: tool/ts2dart/_batch916_truth.cjs (real TS
// `expandLineRangeWithContext` and `growUntilVariableBoundaries`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/long_distance_hint/long_distance_preview_editor.dart'
    show expandLineRangeWithContext, growUntilVariableBoundaries;

class _FakeTextModel {
  String getLineContent(int lineNumber) => 'const fooBar = baz;';
}

void main() {
  test('expandLineRangeWithContext: target 5, ctx 0', () {
    final LineRange r = expandLineRangeWithContext(5, 0, 10);
    expect(r.startLineNumber, 5);
    expect(r.endLineNumberExclusive, 6);
  });

  test('expandLineRangeWithContext: clamped at top', () {
    final LineRange r = expandLineRangeWithContext(1, 2, 10);
    expect(r.startLineNumber, 1);
    expect(r.endLineNumberExclusive, 4);
  });

  test('expandLineRangeWithContext: clamped at bottom', () {
    final LineRange r = expandLineRangeWithContext(10, 1, 10);
    expect(r.startLineNumber, 9);
    expect(r.endLineNumberExclusive, 11);
  });

  test('growUntilVariableBoundaries: inside variable', () {
    final Range r =
        growUntilVariableBoundaries(_FakeTextModel(), Range(1, 8, 1, 10), 5);
    expect(r.startLineNumber, 1);
    expect(r.endLineNumber, 1);
    expect(r.startColumn, 7);
    expect(r.endColumn, 13);
  });

  test('growUntilVariableBoundaries: maxGrow limit', () {
    final Range r =
        growUntilVariableBoundaries(_FakeTextModel(), Range(1, 8, 1, 10), 1);
    expect(r.startColumn, 7);
    expect(r.endColumn, 12);
  });

  test('growUntilVariableBoundaries: at boundary', () {
    final Range r =
        growUntilVariableBoundaries(_FakeTextModel(), Range(1, 7, 1, 7), 5);
    expect(r.startColumn, 7);
    expect(r.endColumn, 7);
  });
}