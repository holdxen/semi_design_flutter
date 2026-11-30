// batch910: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inlineEditsCustomView.ts
//
// Truth source: tool/ts2dart/_batch910_truth.cjs, which extracts the REAL
// `getState` `rect` derived body and runs it against injected content state for
// end / below / above placements. Values below are the harness output
// (`_batch910_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, constObservable;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/rect.dart'
    show Rect;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/languages.dart'
    show IInlineCompletionHint;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/inline_suggestion_item.dart'
    show InlineSuggestHint;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/provide_inline_completions.dart'
    show InlineCompletionEditorType;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_view_interface.dart'
    show InlineEditTabAction;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_custom_view.dart'
    show CustomViewDom, CustomViewState, InlineEditsCustomView;

class _FontInfo {
  final num typicalHalfwidthCharacterWidth = 8;
}

class _LineHeightObs {
  _LineHeightObs(this.v);
  final num v;
  IObservable<int?> recomputeInitiallyAndOnChange(Object store) =>
      constObservable<int?>(v.toInt());
}

class _EditorTop {
  _EditorTop(this.topFor);
  final Map<int, num> topFor;
  num getTopForLineNumber(int line) => topFor[line] ?? 0;
}

class _FakeEditorObs {
  _FakeEditorObs({
    required this.contentLeft,
    required this.lineHeight,
    required this.scrollTopV,
    required this.scrollLeftV,
    required this.topFor,
  });

  final num contentLeft;
  final num lineHeight;
  final num scrollTopV;
  final num scrollLeftV;
  final Map<int, num> topFor;

  IObservable<Object?> get layoutInfoContentLeft =>
      constObservable<Object?>(contentLeft);
  IObservable<Object?> get scrollTop => constObservable<Object?>(scrollTopV);
  IObservable<Object?> get scrollLeft => constObservable<Object?>(scrollLeftV);
  IObservable<Object?> getOption(int id) => constObservable<Object?>(_FontInfo());
  dynamic observeLineHeightForLine(Object line) => _LineHeightObs(lineHeight);
  Object get editor => _EditorTop(topFor);
  IDisposable createOverlayWidget(Object widget) => Disposable.none;
}

class _FakeEditor {
  num getScrollTop() => 0;
}

InlineEditsCustomView _view(_FakeEditorObs editorObs) => InlineEditsCustomView(
      _FakeEditor(),
      constObservable<InlineSuggestHint?>(null),
      constObservable<String>(InlineEditTabAction.Inactive),
      constObservable<String>(InlineCompletionEditorType.TextEditor),
      editorObs: editorObs,
      dom: CustomViewDom.noop,
      wireHover: false,
    );

InlineSuggestHint _hint(int startLine, int endLine, String content) =>
    InlineSuggestHint.create(IInlineCompletionHint(
      range: Range(startLine, 1, endLine, 4),
      style: 1,
      content: content,
    ));

Map<String, num> _fields(Rect r) =>
    <String, num>{'left': r.left, 'top': r.top, 'right': r.right, 'bottom': r.bottom, 'width': r.width, 'height': r.height};

void main() {
  test('end placement', () {
    final _FakeEditorObs obs = _FakeEditorObs(
        contentLeft: 100, lineHeight: 18, scrollTopV: 0, scrollLeftV: 0, topFor: <int, num>{1: 20});
    final CustomViewState state = _view(obs).getState(
      _hint(1, 1, 'abc'),
      contentStateOverride: <String, num?>{
        'lineWidth': 100,
        'lineWidthBelow': 50,
        'lineWidthAbove': null,
        'startContentLeftOffset': 95,
        'endContentLeftOffset': 95,
      },
      fitsOverride: true,
    );
    expect(_fields(state.rect.read(null)), <String, num>{
      'left': 214,
      'top': 20,
      'right': 246,
      'bottom': 38,
      'width': 32,
      'height': 18,
    });
  });

  test('below placement', () {
    final _FakeEditorObs obs = _FakeEditorObs(
        contentLeft: 50, lineHeight: 20, scrollTopV: 10, scrollLeftV: 3, topFor: <int, num>{2: 40});
    final CustomViewState state = _view(obs).getState(
      _hint(1, 1, 'abc'),
      contentStateOverride: <String, num?>{
        'lineWidth': 500,
        'lineWidthBelow': 5,
        'lineWidthAbove': null,
        'startContentLeftOffset': 100,
        'endContentLeftOffset': 100,
      },
      fitsOverride: false,
    );
    expect(_fields(state.rect.read(null)), <String, num>{
      'left': 151,
      'top': 32,
      'right': 183,
      'bottom': 52,
      'width': 32,
      'height': 20,
    });
  });

  test('above placement', () {
    final _FakeEditorObs obs = _FakeEditorObs(
        contentLeft: 50, lineHeight: 22, scrollTopV: 5, scrollLeftV: 0, topFor: <int, num>{1: 15});
    final CustomViewState state = _view(obs).getState(
      _hint(2, 3, 'abcdef'),
      contentStateOverride: <String, num?>{
        'lineWidth': 500,
        'lineWidthBelow': null,
        'lineWidthAbove': 5,
        'startContentLeftOffset': 100,
        'endContentLeftOffset': 100,
      },
      fitsOverride: false,
    );
    expect(_fields(state.rect.read(null)), <String, num>{
      'left': 154,
      'top': 12,
      'right': 210,
      'bottom': 34,
      'width': 56,
      'height': 22,
    });
  });
}