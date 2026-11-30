// 1:1 replay of dragScrolling.ts.
// Truth: tool/ts2dart/_batch631_truth.cjs -> batch631_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/drag_scrolling.dart'
    show
        DragEditorMouseEvent,
        DragEditorPagePosition,
        DragMouseTarget,
        DragMouseTargetOutsideEditor,
        DragScrollingEnvironment,
        IPointerHandlerHelper,
        LeftRightDragScrollingOperation,
        MouseTargetFactoryForDragScrolling,
        PageCoordinates,
        TopBottomDragScrolling,
        TopBottomDragScrollingOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_context.dart'
    show
        IEditorConfigurationForViewContext,
        IViewLayoutForViewContext,
        IViewModelForViewContext,
        ViewContext;
import 'package:semi_design_flutter/src/monaco/editor/common/view_event_handler.dart'
    show ViewEventHandler;
import 'package:semi_design_flutter/src/monaco/platform/theme/common/theme_service.dart'
    show IColorTheme;

final List<Object?> _truth =
    ((jsonDecode(File('tool/ts2dart/batch631_truth.json').readAsStringSync())
            as Map<String, dynamic>)['cases'] as List)
        .cast<Object?>();

List<Object?> _t(int i) => (_truth[i] as List).cast<Object?>();

class _Options {
  const _Options(this.values);
  final Map<int, Object?> values;
  Object? get(Object id) => values[id as int];
}

class _Configuration implements IEditorConfigurationForViewContext {
  const _Configuration(this.options);
  final _Options options;
}

class _LayoutInfo {
  const _LayoutInfo(this.height, this.contentWidth);
  final num height;
  final num contentWidth;
  num get horizontalScrollbarHeight => 15;
}

class _FontInfo {
  const _FontInfo(this.typicalFullwidthCharacterWidth);
  final num typicalFullwidthCharacterWidth;
}

class _Theme implements IColorTheme {
  const _Theme();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ViewportData {
  const _ViewportData(this.startLineNumber, this.endLineNumber);
  final int startLineNumber;
  final int endLineNumber;
}

class _CombinedLayout implements IViewLayoutForViewContext {
  _CombinedLayout(this.events, this.viewport);
  final List<Object?> events;
  _ViewportData viewport;
  void deltaScrollNow(num x, num y) => events.add(<Object?>['delta', x, y]);
  _ViewportData getLinesViewportData() => viewport;
}

class _Model implements IViewModelForViewContext {
  _Model(this.events, this.layout);
  final List<Object?> events;
  final _CombinedLayout layout;
  int lineCount = 100;
  int lineMaxColumn = 50;
  int textDirection = 0;

  @override
  IViewLayoutForViewContext get viewLayout => layout;

  @override
  void addViewEventHandler(ViewEventHandler eventHandler) {}

  @override
  void removeViewEventHandler(ViewEventHandler eventHandler) {}

  int getLineCount() => lineCount;
  int getLineMaxColumn(int line) => lineMaxColumn;
  int getTextDirection(int line) => textDirection;
}

class _ViewHelper implements IPointerHandlerHelper {
  _ViewHelper(this.events);
  final List<Object?> events;
  @override
  Object get viewDomNode => Object();
  @override
  Object getLastRenderData() => Object();
  @override
  void renderNow() => events.add('renderNow');
}

class _MouseTargetFactory implements MouseTargetFactoryForDragScrolling {
  _MouseTargetFactory(this.hitLine);
  final int hitLine;
  @override
  DragMouseTarget createMouseTarget(Object? lastRenderData,
      DragEditorPagePosition editorPos, PageCoordinates pos,
      Object relativePos, Object? unknown) {
    return DragMouseTarget(
        element: Object(),
        position: Position(hitLine, 5),
        mouseColumn: 0);
  }
}

class _RafDisposable implements IDisposable {
  _RafDisposable(this.events);
  final List<Object?> events;
  @override
  void dispose() => events.add('disposeRaf');
}

Object? _canon(Object? value) {
  if (value is num) return value == value.round() ? value.round() : value.toDouble();
  if (value is List) return value.map(_canon).toList();
  if (value is Map) {
    return value.map((Object? k, Object? v) => MapEntry<Object?, Object?>(k, _canon(v)));
  }
  return value;
}

class _Harness {
  _Harness() {
    now = 1000;
    layout = _CombinedLayout(events, const _ViewportData(10, 30));
    model = _Model(events, layout);
    options = _Options(<int, Object?>{
      EditorOption.lineHeight: 20,
      EditorOption.layoutInfo: _LayoutInfo(400, 800),
      EditorOption.fontInfo: const _FontInfo(10),
    });
    context = ViewContext(
        _Configuration(options), const _Theme(), model);
    viewHelper = _ViewHelper(events);
    factory = _MouseTargetFactory(10);
    env = DragScrollingEnvironment(
      scheduleAnimationFrameOverride: (targetWindow, runner) {
        rafCb = runner;
        events.add('raf');
        return _RafDisposable(events);
      },
      getWindowOverride: (e) => Object(),
      createEditorPagePositionOverride: (node) =>
          DragEditorPagePosition(10, 20, 100, 200),
      createCoordinatesRelativeToEditorOverride:
          (node, editorPos, pos) => PageCoordinates(1, 2),
      nowOverride: () => now,
    );
  }

  final List<Object?> events = <Object?>[];
  late int now;
  void Function()? rafCb;
  late final _Options options;
  late final _Model model;
  late final _CombinedLayout layout;
  late final ViewContext context;
  late final _ViewHelper viewHelper;
  late final _MouseTargetFactory factory;
  late final DragScrollingEnvironment env;

  void Function(DragMouseTarget, bool, int) get dispatchFn =>
      (DragMouseTarget target, bool inSel, int reveal) {
        events.add(<Object?>[
          'dispatch',
          target.mouseColumn,
          target.outsidePosition ?? 'hit',
          target.position?.lineNumber,
          target.position?.column,
          inSel,
          reveal,
        ]);
      };

  DragMouseTargetOutsideEditor outside(
          String outsidePosition, num outsideDistance, int line, int column) =>
      DragMouseTargetOutsideEditor(
          element: Object(),
          position: Position(line, column),
          mouseColumn: 5,
          outsidePosition: outsidePosition,
          outsideDistance: outsideDistance);

  DragEditorMouseEvent mouseEvent() => DragEditorMouseEvent(
      Object(), PageCoordinates(7, 0));

  void fresh() {
    events.clear();
    rafCb = null;
    now = 1000;
  }

  void verify(int index, Object? actual) {
    final Object? expected = _t(index).skip(1).toList();
    final String e = jsonEncode(_canon(expected));
    final String g = jsonEncode(_canon(actual));
    assert(g == e, 'case $index:\n expected $e\n got      $g');
  }
}

final _Harness h = _Harness();

void testStart() {
  h.fresh();
  final TopBottomDragScrolling drag = TopBottomDragScrolling(
      h.context, h.viewHelper, h.factory, h.dispatchFn, h.env);
  drag.start(h.outside('above', 40, 1, 5), h.mouseEvent());
  h.verify(0, <Object?>[
    h.events,
    h.rafCb != null,
  ]);
  h.events.clear();
  drag.start(h.outside('below', 60, 1, 5), h.mouseEvent());
  h.verify(1, <Object?>[
    h.events,
    h.rafCb != null,
  ]);
  h.events.clear();
  drag.stop();
  h.verify(2, <Object?>[
    h.events,
    h.rafCb != null,
  ]);
}

void testTopBottomSpeeds() {
  const List<int> distances = <int>[10, 20, 30, 40, 60, 80, 120, 200];
  final List<Object?> speeds = <Object?>[];
  for (final int d in distances) {
    final TopBottomDragScrollingOperation op =
        TopBottomDragScrollingOperation(
            h.context,
            h.viewHelper,
            h.factory,
            h.dispatchFn,
            h.outside('above', d, 1, 5),
            h.mouseEvent(),
            h.env);
    speeds.add(op.getScrollSpeedForTest());
    op.dispose();
  }
  h.verify(3, <Object?>[speeds]);
}

void testTopBottomExecute() {
  h.fresh();
  h.events.clear();
  // Reconstruct a fresh operation with the 1000ms clock, then advance to 1100.
  final TopBottomDragScrollingOperation op = TopBottomDragScrollingOperation(
      h.context,
      h.viewHelper,
      h.factory,
      h.dispatchFn,
      h.outside('above', 40, 1, 5),
      h.mouseEvent(),
      h.env);
  h.now = 1100;
  h.rafCb!();
  final List<Object?> actual = <Object?>[...h.events];
  op.dispose();
  h.verify(4, <Object?>[actual]);
}

void testTopBottomBelow() {
  h.fresh();
  final TopBottomDragScrollingOperation op = TopBottomDragScrollingOperation(
      h.context,
      h.viewHelper,
      h.factory,
      h.dispatchFn,
      h.outside('below', 40, 1, 5),
      h.mouseEvent(),
      h.env);
  h.now = 1100;
  h.rafCb!();
  final List<Object?> actual = <Object?>[...h.events];
  op.dispose();
  h.verify(5, <Object?>[actual]);
}

void testTopBottomEdge() {
  h.fresh();
  h.layout.viewport = const _ViewportData(1, 30);
  final TopBottomDragScrollingOperation op = TopBottomDragScrollingOperation(
      h.context,
      h.viewHelper,
      h.factory,
      h.dispatchFn,
      h.outside('above', 40, 1, 5),
      h.mouseEvent(),
      h.env);
  h.now = 1100;
  h.rafCb!();
  final List<Object?> actual = <Object?>[...h.events];
  op.dispose();
  h.layout.viewport = const _ViewportData(10, 30);
  h.verify(6, <Object?>[actual]);
}

void testLeftRightSpeeds() {
  const List<int> distances = <int>[10, 20, 30, 40, 60, 80, 120, 200];
  final List<Object?> speeds = <Object?>[];
  for (final int d in distances) {
    final LeftRightDragScrollingOperation op =
        LeftRightDragScrollingOperation(
            h.context,
            h.viewHelper,
            h.factory,
            h.dispatchFn,
            h.outside('right', d, 10, 5),
            h.mouseEvent(),
            h.env);
    speeds.add(op.getScrollSpeedForTest());
    op.dispose();
  }
  h.verify(7, <Object?>[speeds]);
}

List<Object?> _runLeftRight(
    String dir, int distance, int line, int column, int direction,
    {bool withPosition = true}) {
  h.fresh();
  h.model.textDirection = direction;
  final DragMouseTargetOutsideEditor o = h.outside(dir, distance, line, column);
  // The carrier keeps the position even in the "no position" case; use a
  // dedicated subclass to clear it.
  final DragMouseTargetOutsideEditor p = withPosition
      ? o
      : DragMouseTargetOutsideEditor(
          element: Object(),
          mouseColumn: 5,
          outsidePosition: dir,
          outsideDistance: distance);
  final LeftRightDragScrollingOperation op = LeftRightDragScrollingOperation(
      h.context, h.viewHelper, h.factory, h.dispatchFn, p, h.mouseEvent(), h.env);
  h.now = 1100;
  h.rafCb!();
  final List<Object?> actual = <Object?>[...h.events];
  op.dispose();
  h.model.textDirection = 0;
  return actual;
}

void testLeftRightExecutes() {
  h.verify(8, <Object?>[_runLeftRight('right', 40, 15, 7, 0)]);
  h.verify(9, <Object?>[_runLeftRight('left', 40, 15, 7, 0)]);
  h.verify(10, <Object?>[_runLeftRight('left', 40, 15, 7, 1)]);
  h.verify(11, <Object?>[_runLeftRight('right', 40, 15, 7, 0, withPosition: false)]);
}

void runAll() {
  testStart();
  testTopBottomSpeeds();
  testTopBottomExecute();
  testTopBottomBelow();
  testTopBottomEdge();
  testLeftRightSpeeds();
  testLeftRightExecutes();
}

void main() {
  group('dragScrolling.ts (1:1 truth replay)', () {
    test('all cases', () => runAll());
  });
}
