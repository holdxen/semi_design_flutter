// batch909: focused verification of
// editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/jumpToView.ts
//
// Truth source: tool/ts2dart/_batch909_truth.cjs, which extracts the REAL
// `_layout = derived(...)` body and runs it against fake observables. Values
// below are the harness output (`_batch909_truth.json`).
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event, eventNone;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, DisposableStore, IDisposable;
import 'package:semi_design_flutter/src/monaco/base/common/observable.dart'
    show IObservable, constObservable, observableValue;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/point.dart'
    show Point;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/rect.dart'
    show Rect;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/jump_to_view.dart'
    show JumpToView, JumpToViewDom;

class _LayoutInfo {
  _LayoutInfo(this.contentLeft);
  final num contentLeft;
}

/// Fake `ObservableCodeEditor` surface used by the view.
class _FakeEditor {
  _FakeEditor({
    required this.point,
    required this.lineHeight,
    required num scrollLeft,
    required this.contentLeft,
  }) : _scrollLeft = scrollLeft;

  final Point point;
  final int lineHeight;
  final num _scrollLeft;
  final num contentLeft;

  IObservable<List<Object?>>? capturedDecorations;

  dynamic observePosition(Object position, DisposableStore store) =>
      constObservable<Point?>(point);

  IObservable<int?> observeLineHeightForLine(Object lineNumber) =>
      constObservable<int?>(lineHeight);

  IObservable<num> get scrollLeft => constObservable<num>(_scrollLeft);

  IObservable<Object?> get layoutInfo =>
      constObservable<Object?>(_LayoutInfo(contentLeft));

  IDisposable createOverlayWidget(Object widget) => Disposable.none;

  IDisposable setDecorations(IObservable<List<Object?>> decorations) {
    capturedDecorations = decorations;
    return Disposable.none;
  }
}

class _FakeContextKeyService {
  Event<Object?> get onDidChangeContext => eventNone;
}

class _FakeKeybindingService {
  Object? lookupKeybinding(String commandId) => null;
}

Map<String, num> _rectFields(Rect r) => <String, num>{
      'left': r.left,
      'top': r.top,
      'width': r.width,
      'height': r.height,
    };

_FakeEditor _editor({
  Point? point,
  int lineHeight = 18,
  num scrollLeft = 0,
  num contentLeft = 100,
}) =>
    _FakeEditor(
      point: point ?? Point(0, 0),
      lineHeight: lineHeight,
      scrollLeft: scrollLeft,
      contentLeft: contentLeft,
    );

JumpToView _view({
  required Map<String, Object?>? data,
  _FakeEditor? editor,
  String style = 'label',
}) {
  return JumpToView(
    editor ?? _editor(),
    <String, Object?>{'style': style},
    observableValue<Map<String, Object?>?, void>('data', data),
    keybindingService: _FakeKeybindingService(),
    contextKeyService: _FakeContextKeyService(),
    dom: JumpToViewDom.noop,
  );
}

void main() {
  test('layout: basic', () {
    final JumpToView view = _view(
      data: <String, Object?>{'jumpToPosition': Position(3, 5)},
      editor: _editor(point: Point(10, 20), lineHeight: 18),
    );
    final Map<String, Object?>? layout = view.layout.read(null);
    expect(layout, isNotNull);
    expect(_rectFields(layout!['widgetRect']! as Rect), <String, num>{
      'left': 112,
      'top': 20,
      'width': 100,
      'height': 18,
    });
  });

  test('layout: scrolled', () {
    final JumpToView view = _view(
      data: <String, Object?>{'jumpToPosition': Position(1, 2)},
      editor: _editor(
          point: Point(5, 6), lineHeight: 22, scrollLeft: 7, contentLeft: 50),
    );
    final Map<String, Object?>? layout = view.layout.read(null);
    expect(layout, isNotNull);
    expect(_rectFields(layout!['widgetRect']! as Rect), <String, num>{
      'left': 50,
      'top': 6,
      'width': 100,
      'height': 22,
    });
  });

  test('layout: no data yields null', () {
    final JumpToView view = _view(data: null);
    expect(view.layout.read(null), isNull);
  });

  test('decoration content depends on style label vs cursor', () {
    final _FakeEditor editor = _editor(point: Point(1, 1), lineHeight: 10);
    final JumpToView view = JumpToView(
      editor,
      <String, Object?>{'style': 'label'},
      observableValue<Map<String, Object?>?, void>(
          'data', <String, Object?>{'jumpToPosition': Position(1, 1)}),
      keybindingService: _FakeKeybindingService(),
      contextKeyService: _FakeContextKeyService(),
      dom: JumpToViewDom.noop,
    );
    final List<Object?> decorations =
        editor.capturedDecorations!.read(null);
    expect(decorations, hasLength(1));
    final Map<String, Object?> deco = decorations[0]! as Map<String, Object?>;
    final Map<String, Object?> options =
        deco['options']! as Map<String, Object?>;
    expect((options['after']! as Map<String, Object?>)['content'], '          ');
    expect(options['description'], 'inline-edit-jump-to-decoration');
    expect(view.blink.read(null), isTrue);
  });
}