// batch907: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/
// inlineEditsWordInsertView.ts
//
// Truth source: tool/ts2dart/_batch907_truth.cjs, which extracts the REAL
// `_layout = derived(...)` body from the TS file and executes it against fake
// observables. Values below are byte-for-byte the harness output
// (`_batch907_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, constObservable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/point.dart'
    show Point;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_view_interface.dart'
    show InlineEditTabAction;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_word_insert_view.dart'
    show InlineEditsWordInsertView, WordInsertDom, WordInsertLayout;

class _FontInfo {
  _FontInfo(this.typicalHalfwidthCharacterWidth);
  final num typicalHalfwidthCharacterWidth;
}

/// Fake `ObservableCodeEditor` surface used by the view.
class _FakeEditor {
  _FakeEditor({
    required this.start,
    required this.contentLeft,
    required this.lineHeight,
    required this.fontWidth,
    required num scrollLeft,
  }) : _scrollLeft = scrollLeft;

  final Point? start;
  final num contentLeft;
  final num lineHeight;
  final num fontWidth;
  final num _scrollLeft;

  IObservable<Point?> observePosition(
          IObservable<Position?> position, DisposableStore store) =>
      constObservable<Point?>(start);

  IObservable<num> get layoutInfoContentLeft =>
      constObservable<num>(contentLeft);

  IObservable<num> get scrollLeft => constObservable<num>(_scrollLeft);

  IObservable<num> observeLineHeightForPosition(Object position) =>
      constObservable<num>(lineHeight);

  IObservable<Object?> getOption(int id) =>
      constObservable<Object?>(_FontInfo(fontWidth));

  IDisposable createOverlayWidget(Object widget) => Disposable.none;
}

Map<String, num> _rect(Object? r) {
  final dynamic rect = r;
  return <String, num>{
    'left': rect.left as num,
    'top': rect.top as num,
    'right': rect.right as num,
    'bottom': rect.bottom as num,
    'width': rect.width as num,
    'height': rect.height as num,
  };
}

InlineEditsWordInsertView _view({
  required Point start,
  required num contentLeft,
  required num lineHeight,
  required num fontWidth,
  required num scrollLeft,
  required String text,
}) {
  final _FakeEditor editor = _FakeEditor(
    start: start,
    contentLeft: contentLeft,
    lineHeight: lineHeight,
    fontWidth: fontWidth,
    scrollLeft: scrollLeft,
  );
  return InlineEditsWordInsertView(
    editor,
    TextReplacement(Range(1, 1, 1, 2), text),
    constObservable<String>(InlineEditTabAction.Inactive),
    dom: WordInsertDom.noop,
  );
}

void main() {
  test('layout: no scroll', () {
    final InlineEditsWordInsertView view = _view(
      start: Point(10, 20),
      contentLeft: 100,
      lineHeight: 18,
      fontWidth: 8,
      scrollLeft: 0,
      text: 'abc',
    );
    final WordInsertLayout? layout = view.layout.read(null);
    expect(layout, isNotNull);
    expect(_rect(layout!.modified), <String, num>{
      'left': 99.5,
      'top': 43,
      'right': 128.5,
      'bottom': 61,
      'width': 29,
      'height': 18,
    });
    expect(layout.center.x, 114);
    expect(layout.center.y, 20);
    expect(_rect(layout.background), <String, num>{
      'left': 95.5,
      'top': 16,
      'right': 132.5,
      'bottom': 65,
      'width': 37,
      'height': 49,
    });
    expect(_rect(layout.lowerBackground), <String, num>{
      'left': 95.5,
      'top': 41,
      'right': 132.5,
      'bottom': 65,
      'width': 37,
      'height': 24,
    });
  });

  test('layout: scrolled + longer text', () {
    final InlineEditsWordInsertView view = _view(
      start: Point(5, 7),
      contentLeft: 40,
      lineHeight: 20,
      fontWidth: 7,
      scrollLeft: 5,
      text: 'abcdefg',
    );
    final WordInsertLayout? layout = view.layout.read(null);
    expect(layout, isNotNull);
    expect(_rect(layout!.modified), <String, num>{
      'left': 16.5,
      'top': 32,
      'right': 70.5,
      'bottom': 52,
      'width': 54,
      'height': 20,
    });
    expect(layout.center.x, 43.5);
    expect(layout.center.y, 7);
    expect(_rect(layout.background), <String, num>{
      'left': 12.5,
      'top': 3,
      'right': 74.5,
      'bottom': 56,
      'width': 62,
      'height': 53,
    });
    expect(_rect(layout.lowerBackground), <String, num>{
      'left': 12.5,
      'top': 30,
      'right': 74.5,
      'bottom': 56,
      'width': 62,
      'height': 26,
    });
  });

  test('viewport when the start position is unavailable', () {
    final _FakeEditor editor = _FakeEditor(
      start: null,
      contentLeft: 0,
      lineHeight: 0,
      fontWidth: 0,
      scrollLeft: 0,
    );
    final InlineEditsWordInsertView view = InlineEditsWordInsertView(
      editor,
      TextReplacement(Range(1, 1, 1, 2), 'x'),
      constObservable<String>(InlineEditTabAction.Inactive),
      dom: WordInsertDom.noop,
    );
    expect(view.layout.read(null), isNull);
  });

  test('isHovered is constant false and onDidClick is a no-op event', () {
    final InlineEditsWordInsertView view = _view(
      start: Point(1, 1),
      contentLeft: 0,
      lineHeight: 10,
      fontWidth: 8,
      scrollLeft: 0,
      text: 'a',
    );
    expect(view.isHovered.read(null), isFalse);
    expect(view.minEditorScrollHeight, isNull);
    view.onDidClick((Object? _) {}).dispose();
  });
}