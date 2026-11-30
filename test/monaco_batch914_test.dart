// batch914: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inlineEditsSideBySideView.ts
//
// Truth source: tool/ts2dart/_batch914_truth.cjs, which runs the REAL static
// `fitsInsideViewport` and the REAL `_previewEditorLayoutInfo` derived body.
// Values below are the harness output (`_batch914_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IReader;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/rect.dart'
    show Rect;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_side_by_side_view.dart'
    show computePreviewEditorLayout;

class _Obs {
  _Obs(this.v);
  final dynamic v;
  dynamic read([Object? reader]) => v;
}

class _LayoutInfo {
  _LayoutInfo({
    required this.contentWidth,
    required this.verticalScrollbarWidth,
    required this.contentLeft,
    required this.width,
    required this.height,
  });
  final num contentWidth;
  final num verticalScrollbarWidth;
  final num contentLeft;
  final num width;
  final num height;
}

class _RectLike {
  _RectLike({required this.left, required this.right});
  final num left;
  final num right;
}

class _EditorTop {
  Object? getContainerDomNode() => null;
  num getTopForLineNumber(int l) => 0;
  num getBottomForLineNumber(int l) => 0;
}

class _FakeEditorObs {
  _FakeEditorObs(this._layoutInfo);
  final _LayoutInfo _layoutInfo;
  _Obs get scrollLeft => _Obs(0);
  _Obs get scrollTop => _Obs(0);
  _Obs get layoutInfo => _Obs(_layoutInfo);
  Object get editor => _EditorTop();
}

class _FakePreviewObs {
  _Obs observeLineHeightsForLineRange(Object range) => _Obs(<num>[18]);
}

Map<String, num> _rect(Rect r) => <String, num>{
      'left': r.left,
      'top': r.top,
      'right': r.right,
      'bottom': r.bottom,
      'width': r.width,
      'height': r.height,
    };

void main() {
  test('computePreviewEditorLayout: basic', () {
    final layoutInfo = _LayoutInfo(
        contentWidth: 800,
        verticalScrollbarWidth: 10,
        contentLeft: 100,
        width: 1000,
        height: 600);
    final editorObs = _FakeEditorObs(layoutInfo);
    final previewEditorObs = _FakePreviewObs();

    final Map<String, Object?>? l = computePreviewEditorLayout(
      editorObs: editorObs,
      previewEditorObs: previewEditorObs,
      previewContentWidthObs: _Obs(120),
      editorMaxContentWidthInRangeObs: _Obs(300),
      cursorPosIfTouchesEditObs: _Obs(null),
      originalVerticalStartPositionObs: _Obs(20),
      originalVerticalEndPositionObs: _Obs(50),
      editorDomContentRectObs: _Obs(_RectLike(left: 0, right: 1000)),
      originalLineRange: LineRange(1, 2),
      modifiedLineRange: LineRange(1, 2),
      uiState: <String, Object?>{'newTextLineCount': 1, 'editorType': 'textEditor'},
      windowInnerWidth: (Object? containerDomNode) => 1200,
      getOffsetForPosFn: (Object? editorObs, Position pos, IReader? reader) => 0,
      reader: null,
    );

    expect(l, isNotNull);
    expect(_rect(l!['codeRect'] as Rect), <String, num>{
      'left': 100, 'top': 20, 'right': 420, 'bottom': 50, 'width': 320, 'height': 30,
    });
    expect(_rect(l['editRect'] as Rect), <String, num>{
      'left': 421, 'top': 20, 'right': 553, 'bottom': 50, 'width': 132, 'height': 30,
    });
    expect(l['isInsertion'], isFalse);
    expect(l['maxContentWidth'], 510);
    expect(l['shouldShowShadow'], isFalse);
    expect(l['desiredPreviewEditorScrollLeft'], 0);
    expect(l['previewEditorWidth'], 132);
    expect(l['codeScrollLeft'], 0);
    expect(l['contentLeft'], 100);
  });
}