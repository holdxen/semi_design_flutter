// batch911: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inlineEditsInsertionView.ts
//
// Truth source: tool/ts2dart/_batch911_truth.cjs, which extracts the REAL
// `_state` and `_trimVertically` derived bodies and runs them against a fake
// editor/model. Values below are the harness output (`_batch911_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, constObservable, observableValue;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/model/provide_inline_completions.dart'
    show InlineCompletionEditorType;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_view_interface.dart'
    show InlineEditTabAction;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_insertion_view.dart'
    show
        InsertionState,
        InsertionViewDom,
        InsertionViewInput,
        InlineEditsInsertionView,
        TrimVertically;

class _FakeModel {
  _FakeModel({this.lineLengths = const <int, int>{}});

  final Map<int, int> lineLengths;

  String getEOL() => '\n';
  int getLineLength(int n) => lineLengths[n] ?? 0;
  String getLineContent(int n) => '';
  int getLineCount() => 5;
  String getValueInRange(Object r) => '';
}

class _FakeEditor {
  _FakeEditor(this.model, this.lineHeight);

  final _FakeModel model;
  final num lineHeight;

  _FakeModel getModel() => model;
  num getLineHeightForPosition(Position p) => lineHeight;
  num getTopForLineNumber(int n) => 0;
}

class _FakeEditorObs {
  IDisposable createOverlayWidget(Object widget) => Disposable.none;
  dynamic observePosition(Object pos, DisposableStore store) =>
      constObservable<Position?>(null);
  IObservable<Object?> get versionId => constObservable<Object?>(1);
  IObservable<Object?> get layoutInfo => constObservable<Object?>(null);
  IObservable<Object?> get scrollLeft => constObservable<Object?>(0);
  IObservable<Object?> get scrollTop => constObservable<Object?>(0);
  IObservable<Object?> get layoutInfoVerticalScrollbarWidth =>
      constObservable<Object?>(0);
}

InlineEditsInsertionView _view({
  required InsertionViewInput? input,
  _FakeModel? model,
  num lineHeight = 18,
}) {
  final _FakeModel m = model ?? _FakeModel();
  return InlineEditsInsertionView(
    _FakeEditor(m, lineHeight),
    observableValue<InsertionViewInput?, void>('input', input),
    constObservable<String>(InlineEditTabAction.Inactive),
    editorObs: _FakeEditorObs(),
    dom: InsertionViewDom.noop,
    wireOverlay: false,
  );
}

InsertionViewInput _input(int lineNumber, int startColumn, String text) =>
    InsertionViewInput(
      lineNumber: lineNumber,
      startColumn: startColumn,
      text: text,
      editorType: InlineCompletionEditorType.TextEditor,
    );

void main() {
  group('_state normalization', () {
    test('normal', () {
      final view = _view(input: _input(2, 2, 'abc'));
      final InsertionState? s = view.state.read(null);
      expect(s, isNotNull);
      expect(s!.lineNumber, 2);
      expect(s.column, 2);
      expect(s.text, 'abc');
    });

    test('column 1 ending with eol moves up', () {
      final view = _view(
        input: _input(3, 1, 'a\n'),
        model: _FakeModel(lineLengths: <int, int>{3: 5, 2: 4}),
      );
      final InsertionState? s = view.state.read(null);
      expect(s, isNotNull);
      expect(s!.lineNumber, 2);
      expect(s.column, 5);
      expect(s.text, '\na');
    });

    test('no input', () {
      final view = _view(input: null);
      expect(view.state.read(null), isNull);
    });
  });

  group('_trimVertically', () {
    test('simple two lines', () {
      final view = _view(input: _input(1, 1, 'a\nb'), lineHeight: 18);
      final TrimVertically t = view.trimVertically.read(null);
      expect(t.topOffset, 0);
      expect(t.contentHeight, 36);
      expect(t.linesTop, 0);
      expect(t.linesBottom, 0);
    });

    test('leading + trailing blank lines', () {
      final view = _view(input: _input(1, 1, '\n\na\n'), lineHeight: 20);
      final TrimVertically t = view.trimVertically.read(null);
      expect(t.topOffset, 40);
      expect(t.contentHeight, 20);
      expect(t.linesTop, 2);
      expect(t.linesBottom, 1);
    });

    test('only blank lines', () {
      final view = _view(input: _input(1, 1, '\n\n'), lineHeight: 15);
      final TrimVertically t = view.trimVertically.read(null);
      expect(t.topOffset, 0);
      expect(t.contentHeight, 45);
      expect(t.linesTop, 0);
      expect(t.linesBottom, 0);
    });

    test('no state', () {
      final view = _view(input: null, lineHeight: 10);
      final TrimVertically t = view.trimVertically.read(null);
      expect(t.topOffset, 0);
      expect(t.contentHeight, 0);
      expect(t.linesTop, 0);
      expect(t.linesBottom, 0);
    });
  });
}