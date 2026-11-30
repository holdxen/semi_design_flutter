// batch908: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/
// inlineEditsCollapsedView.ts
//
// Truth source: tool/ts2dart/_batch908_truth.cjs, which extracts the REAL
// `createIconPath` body and runs it with the REAL PathBuilder. Path strings
// below are the harness output (`_batch908_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, constObservable, observableValue;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/point.dart'
    show Point;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextEdit, TextReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/text/abstract_text.dart'
    show StringText;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edit_with_changes.dart'
    show InlineEditWithChanges;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/inline_edits_collapsed_view.dart'
    show InlineEditsCollapsedView;

class _FakeModel {
  String getValueInRange(Range range, [int? endOfLinePreference]) => 'abc';
}

class _FakeEditor {
  Object? getModel() => _FakeModel();
}

class _FakeEditorObs {
  dynamic observePosition(Object position, DisposableStore store) =>
      constObservable<Point?>(Point(5, 6));
  IObservable<num> get layoutInfoContentLeft => constObservable<num>(10);
  IObservable<num> get scrollLeft => constObservable<num>(0);
  IDisposable createOverlayWidget(Object widget) => Disposable.none;
}

class _FakeAccessibility {
  _FakeAccessibility(this.motionReduced);
  final bool motionReduced;
  bool isMotionReduced() => motionReduced;
}

InlineEditWithChanges _editWithChanges() => InlineEditWithChanges(
      StringText('abc'),
      null,
      TextEdit(<TextReplacement>[TextReplacement(Range(1, 1, 1, 4), 'abc')]),
      Position(1, 1),
      const <Position>[],
      const <Object>[],
      Object(),
    );

InlineEditsCollapsedView _view(
    {required InlineEditWithChanges? edit, bool motionReduced = true}) {
  return InlineEditsCollapsedView(
    _FakeEditor(),
    observableValue<InlineEditWithChanges?, void>('edit', edit),
    _FakeAccessibility(motionReduced),
    editorObs: _FakeEditorObs(),
  );
}

void main() {
  test('createIconPath: positive point', () {
    final InlineEditsCollapsedView view = _view(edit: null);
    expect(
      view.createIconPath(constObservable<Point?>(Point(100, 50))).read(null),
      'M 97 49 L 103 49 L 103 50 L 100 53 L 97 50 L 97 49 ',
    );
  });

  test('createIconPath: origin point', () {
    final InlineEditsCollapsedView view = _view(edit: null);
    expect(
      view.createIconPath(constObservable<Point?>(Point(0, 0))).read(null),
      'M -3 -1 L 3 -1 L 3 0 L 0 3 L -3 0 L -3 -1 ',
    );
  });

  test('createIconPath: null point yields empty path', () {
    final InlineEditsCollapsedView view = _view(edit: null);
    expect(
      view.createIconPath(constObservable<Point?>(null)).read(null),
      '',
    );
  });

  test('isVisible is true when an edit exists and a start point resolves', () {
    final InlineEditsCollapsedView view = _view(edit: _editWithChanges());
    final Point? startPoint = view.startPoint.read(null);
    expect(startPoint, isNotNull);
    expect(startPoint!.x, 15);
    expect(startPoint.y, 6);
    expect(view.isVisible.read(null), isTrue);
  });

  test('isVisible is false without an edit', () {
    final InlineEditsCollapsedView view = _view(edit: null);
    expect(view.isVisible.read(null), isFalse);
  });

  test('triggerAnimation short-circuits when motion is reduced', () async {
    final InlineEditsCollapsedView view = _view(edit: null, motionReduced: true);
    await view.triggerAnimation();
    expect(view.isHovered.read(null), isFalse);
    expect(view.minEditorScrollHeight, isNull);
  });
}