// batch913: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inlineEditsWordReplacementView.ts
//
// Truth source: tool/ts2dart/_batch913_truth.cjs, which extracts the REAL
// `_layout` derived body (no alternative-action branch). Values below are the
// harness output (`_batch913_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, constObservable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/point.dart'
    show Point;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/rect.dart'
    show Rect;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_view_interface.dart'
    show InlineEditTabAction;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_word_replacement_view.dart'
    show
        InlineEditsWordReplacementView,
        WordReplacementDom,
        WordReplacementLayout,
        WordReplacementsViewData;

class _FontInfo {
  _FontInfo(this.typicalHalfwidthCharacterWidth);
  final num typicalHalfwidthCharacterWidth;
}

class _FakeEditorTop {
  num getScrollTop() => 0;
  Object? getDomNode() => null;
}

class _FakeEditorObs {
  _FakeEditorObs({
    required this.start,
    required this.end,
    required this.lineHeight,
    required this.scrollLeftV,
    required this.fontWidth,
  });

  final Point start;
  final Point end;
  final int lineHeight;
  final num scrollLeftV;
  final num fontWidth;
  int _calls = 0;

  dynamic observePosition(Object pos, Object store) {
    final Point p = _calls == 0 ? start : end;
    _calls++;
    return constObservable<Point?>(p);
  }

  dynamic observeLineHeightForPosition(Object pos) =>
      constObservable<int?>(lineHeight);

  IObservable<Object?> get scrollLeft => constObservable<Object?>(scrollLeftV);

  IObservable<Object?> getOption(int id) => constObservable<Object?>(_FontInfo(fontWidth));

  IObservable<Object?> get model => constObservable<Object?>(null);

  Object get editor => _FakeEditorTop();

  IDisposable createOverlayWidget(Object widget) => Disposable.none;
}

Map<String, num> _rect(Rect r) => <String, num>{
      'left': r.left,
      'top': r.top,
      'right': r.right,
      'bottom': r.bottom,
      'width': r.width,
      'height': r.height,
    };

InlineEditsWordReplacementView _view({
  required String text,
  Point? start,
  Point? endPoint,
  int lineHeight = 18,
  num scrollLeft = 0,
  num fontWidth = 8,
}) {
  final WordReplacementsViewData data = WordReplacementsViewData(
    TextReplacement(Range(1, 1, 1, text.length + 1), text),
    'textEditor',
    null,
  );
  return InlineEditsWordReplacementView(
    null,
    data,
    constObservable<String>(InlineEditTabAction.Inactive),
    editorObs: _FakeEditorObs(
      start: start ?? Point(0, 0),
      end: endPoint ?? Point(0, 0),
      lineHeight: lineHeight,
      scrollLeftV: scrollLeft,
      fontWidth: fontWidth,
    ),
    dom: WordReplacementDom.noop,
  );
}

void main() {
  test('layout: basic', () {
    final view = _view(
      text: 'hello',
      start: Point(10, 20),
      endPoint: Point(50, 20),
      lineHeight: 18,
    );
    final WordReplacementLayout? l = view.layout.read(null);
    expect(l, isNotNull);
    expect(_rect(l!.originalLine), <String, num>{
      'left': 10, 'top': 20, 'right': 50, 'bottom': 38, 'width': 40, 'height': 18,
    });
    expect(_rect(l.codeLine), <String, num>{
      'left': 34, 'top': 42, 'right': 74, 'bottom': 60, 'width': 40, 'height': 18,
    });
    expect(_rect(l.modifiedLine), <String, num>{
      'left': 34, 'top': 42, 'right': 74, 'bottom': 60, 'width': 40, 'height': 18,
    });
    expect(_rect(l.lowerBackground), <String, num>{
      'left': 10, 'top': 42, 'right': 74, 'bottom': 60, 'width': 64, 'height': 18,
    });
    expect(l.lineHeight, 18);
  });

  test('layout: scrolled', () {
    final view = _view(
      text: 'abc',
      start: Point(0, 10),
      endPoint: Point(20, 10),
      lineHeight: 20,
      scrollLeft: 4,
    );
    final WordReplacementLayout? l = view.layout.read(null);
    expect(l, isNotNull);
    expect(_rect(l!.originalLine), <String, num>{
      'left': -4, 'top': 10, 'right': 16, 'bottom': 30, 'width': 20, 'height': 20,
    });
    expect(_rect(l.codeLine), <String, num>{
      'left': 20, 'top': 34, 'right': 44, 'bottom': 54, 'width': 24, 'height': 20,
    });
    expect(_rect(l.lowerBackground), <String, num>{
      'left': -4, 'top': 34, 'right': 44, 'bottom': 54, 'width': 48, 'height': 20,
    });
  });

  test('WordReplacementsViewData.equals', () {
    final a = WordReplacementsViewData(
        TextReplacement(Range(1, 1, 1, 4), 'foo'), 'textEditor', null);
    final b = WordReplacementsViewData(
        TextReplacement(Range(1, 1, 1, 4), 'foo'), 'textEditor', null);
    final c = WordReplacementsViewData(
        TextReplacement(Range(1, 1, 1, 4), 'bar'), 'textEditor', null);
    expect(a.equals(b), isTrue);
    expect(a.equals(c), isFalse);
  });
}