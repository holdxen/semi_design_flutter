// batch912: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inlineEditsLineReplacementView.ts
//
// Truth source: tool/ts2dart/_batch912_truth.cjs, which runs the REAL
// `rangesToBubbleRanges` and the REAL `_layout` derived body. Values below are
// the harness output (`_batch912_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, constObservable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/rect.dart'
    show Rect;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_line_replacement_view.dart'
    show
        LineReplacementEdit,
        Replacement,
        computeLineReplacementLayout,
        rangesToBubbleRanges;

class _Val {
  _Val(this.v);
  final dynamic v;
  dynamic read([Object? reader]) => v;
}

class _FakeTextModel {
  _FakeTextModel(this.maxColumns);
  final Map<int, int> maxColumns;
  int getLineMaxColumn(int line) => maxColumns[line] ?? 1;
}

class _FakeEditorTop {
  _FakeEditorTop(this.maxColumns, this.offsets, this.topFor, this.bottomFor);
  final Map<int, int> maxColumns;
  final Map<String, num> offsets;
  final Map<int, num> topFor;
  final Map<int, num> bottomFor;
  dynamic getModel() => _FakeTextModel(maxColumns);
  num getOffsetForColumn(int line, int col) => offsets['$line:$col'] ?? 0;
  num getTopForLineNumber(int line) => topFor[line] ?? 0;
  num getBottomForLineNumber(int line) => bottomFor[line] ?? 0;
}

class _FakeEditorObs {
  _FakeEditorObs({
    required this.heights,
    required this.contentLeft,
    required this.vscroll,
    required this.scrollLeftV,
    required this.scrollTopV,
    required this.maxColumns,
    required this.offsets,
    required this.topFor,
    required this.bottomFor,
  });

  final List<num> heights;
  final num contentLeft;
  final num vscroll;
  final num scrollLeftV;
  final num scrollTopV;
  final Map<int, int> maxColumns;
  final Map<String, num> offsets;
  final Map<int, num> topFor;
  final Map<int, num> bottomFor;

  dynamic observeLineHeightsForLineRange(Object range) => _Val(heights);
  IObservable<Object?> get layoutInfoContentLeft =>
      constObservable<Object?>(contentLeft);
  IObservable<Object?> get layoutInfoVerticalScrollbarWidth =>
      constObservable<Object?>(vscroll);
  IObservable<Object?> get scrollLeft => constObservable<Object?>(scrollLeftV);
  IObservable<Object?> get scrollTop => constObservable<Object?>(scrollTopV);
  Object get editor =>
      _FakeEditorTop(maxColumns, offsets, topFor, bottomFor);
}

Map<String, num> _rect(Rect r) => <String, num>{
      'left': r.left,
      'top': r.top,
      'right': r.right,
      'bottom': r.bottom,
      'width': r.width,
      'height': r.height,
    };

Map<String, Object?> _normRange(Range r) => <String, Object?>{
      'sl': r.startLineNumber,
      'sc': r.startColumn,
      'el': r.endLineNumber,
      'ec': r.endColumn,
    };

void main() {
  group('rangesToBubbleRanges', () {
    test('single line unchanged', () {
      expect(rangesToBubbleRanges(<Range>[Range(1, 3, 1, 7)]).map(_normRange),
          <Map<String, Object?>>[
            <String, Object?>{'sl': 1, 'sc': 3, 'el': 1, 'ec': 7},
          ]);
    });
    test('multi line splits', () {
      expect(rangesToBubbleRanges(<Range>[Range(2, 4, 5, 6)]).map(_normRange),
          <Map<String, Object?>>[
            <String, Object?>{'sl': 2, 'sc': 4, 'el': 2, 'ec': 9007199254740991},
            <String, Object?>{'sl': 3, 'sc': 1, 'el': 3, 'ec': 9007199254740991},
            <String, Object?>{'sl': 4, 'sc': 1, 'el': 4, 'ec': 9007199254740991},
            <String, Object?>{'sl': 5, 'sc': 1, 'el': 5, 'ec': 6},
          ]);
    });
    test('two ranges', () {
      expect(
          rangesToBubbleRanges(<Range>[Range(1, 1, 1, 2), Range(3, 1, 4, 2)])
              .map(_normRange),
          <Map<String, Object?>>[
            <String, Object?>{'sl': 1, 'sc': 1, 'el': 1, 'ec': 2},
            <String, Object?>{'sl': 3, 'sc': 1, 'el': 3, 'ec': 9007199254740991},
            <String, Object?>{'sl': 4, 'sc': 1, 'el': 4, 'ec': 2},
          ]);
    });
  });

  test('computeLineReplacementLayout: basic', () {
    final obs = _FakeEditorObs(
      heights: <num>[18, 18],
      contentLeft: 100,
      vscroll: 10,
      scrollLeftV: 0,
      scrollTopV: 0,
      maxColumns: <int, int>{1: 10, 2: 8},
      offsets: <String, num>{'1:10': 80, '2:8': 60},
      topFor: <int, num>{1: 20},
      bottomFor: <int, num>{2: 50},
    );
    final Map<String, Object?>? l = computeLineReplacementLayout(
      editorObs: obs,
      maxPrefixTrim: <String, num>{'prefixTrim': 2, 'prefixLeftOffset': 10},
      requiredWidth: 120,
      edit: LineReplacementEdit(LineRange(1, 3), LineRange(1, 2), <String>[], <Replacement>[]),
      reader: null,
    );
    expect(l, isNotNull);
    expect(_rect(l!['originalLinesOverlay'] as Rect), <String, num>{
      'left': 110, 'top': 20, 'right': 230, 'bottom': 50, 'width': 120, 'height': 30,
    });
    expect(_rect(l['modifiedLinesOverlay'] as Rect), <String, num>{
      'left': 110, 'top': 50, 'right': 230, 'bottom': 68, 'width': 120, 'height': 18,
    });
    expect(_rect(l['background'] as Rect), <String, num>{
      'left': 110, 'top': 20, 'right': 230, 'bottom': 68, 'width': 120, 'height': 48,
    });
    expect(_rect(l['lowerBackground'] as Rect), <String, num>{
      'left': 110, 'top': 50, 'right': 230, 'bottom': 68, 'width': 120, 'height': 18,
    });
    expect((l['modifiedLineHeights'] as List<num>), <num>[18]);
    expect(l['minContentWidthRequired'], 140);
  });

  test('computeLineReplacementLayout: scrolled + padded heights', () {
    final obs = _FakeEditorObs(
      heights: <num>[20],
      contentLeft: 40,
      vscroll: 5,
      scrollLeftV: 4,
      scrollTopV: 5,
      maxColumns: <int, int>{1: 10, 2: 8, 3: 6},
      offsets: <String, num>{'1:10': 70, '2:8': 50, '3:6': 30},
      topFor: <int, num>{1: 15},
      bottomFor: <int, num>{3: 60},
    );
    final Map<String, Object?>? l = computeLineReplacementLayout(
      editorObs: obs,
      maxPrefixTrim: <String, num>{'prefixTrim': 0, 'prefixLeftOffset': 0},
      requiredWidth: 50,
      edit: LineReplacementEdit(LineRange(1, 4), LineRange(1, 3), <String>[], <Replacement>[]),
      reader: null,
    );
    expect(l, isNotNull);
    expect(_rect(l!['originalLinesOverlay'] as Rect), <String, num>{
      'left': 36, 'top': 10, 'right': 106, 'bottom': 55, 'width': 70, 'height': 45,
    });
    expect(_rect(l['modifiedLinesOverlay'] as Rect), <String, num>{
      'left': 36, 'top': 55, 'right': 106, 'bottom': 95, 'width': 70, 'height': 40,
    });
    expect(_rect(l['lowerBackground'] as Rect), <String, num>{
      'left': 36, 'top': 55, 'right': 106, 'bottom': 95, 'width': 70, 'height': 40,
    });
    expect(l['modifiedLineHeights'] as List<num>, <num>[20, 20]);
    expect(l['minContentWidthRequired'], 75);
  });
}