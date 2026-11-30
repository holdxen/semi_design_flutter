// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/controller/dragScrolling.ts (218 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces (IMouseTarget, IPointerHandlerHelper,
// MouseTargetFactory, EditorMouseEvent) become file-local narrow carriers;
// DOM helpers (scheduleAtNextAnimationFrame/getWindow, editorDom position
// helpers) are injectable through [DragScrollingEnvironment] for headless
// replay. Command ids and enums that live in pending files are mirrored here.
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../../../base/browser/dom.dart' as dom
    show getWindow, scheduleAtNextAnimationFrame;
import '../../../base/browser/window.dart' show CodeWindow;
import '../../../base/common/lifecycle.dart'
    show Disposable, IDisposable;
import '../../common/config/editor_options.dart' show EditorOption;
import '../../common/core/position.dart' show Position;
import '../../common/model.dart' show TextDirection;
import '../../common/view_model/view_context.dart' show ViewContext;

/// 1:1: `const enum NavigationCommandRevealType` (coreCommands.ts pending).
class NavigationCommandRevealType {
  static const int Regular = 0;
  static const int Minimal = 1;
  static const int None = 2;
}

/// 1:1: `PageCoordinates` subset (editorDom.ts pending).
class PageCoordinates {
  PageCoordinates(this.x, this.y);
  final num x;
  final num y;
}

/// 1:1: `EditorPagePosition` subset (editorDom.ts pending).
class DragEditorPagePosition {
  DragEditorPagePosition(this.x, this.y, this.width, this.height);
  final num x;
  final num y;
  final num width;
  final num height;
}

/// 1:1: `IMouseTarget` subset used here.
class DragMouseTarget {
  DragMouseTarget({
    this.element,
    this.position,
    required this.mouseColumn,
    this.outsidePosition,
    this.outsideDistance,
  });

  final Object? element;
  final Position? position;
  final int mouseColumn;
  final String? outsidePosition;
  final num? outsideDistance;

  /// 1:1: `MouseTarget.createOutsideEditor`.
  static DragMouseTarget createOutsideEditor(int mouseColumn, Position position,
          String outsidePosition, num outsideDistance) =>
      DragMouseTarget(
        element: Object(),
        position: position,
        mouseColumn: mouseColumn,
        outsidePosition: outsidePosition,
        outsideDistance: outsideDistance,
      );
}

/// 1:1: `IMouseTargetOutsideEditor`.
class DragMouseTargetOutsideEditor extends DragMouseTarget {
  DragMouseTargetOutsideEditor({
    Object? element,
    Position? position,
    required int mouseColumn,
    required this.outsidePosition,
    required this.outsideDistance,
  }) : super(
          element: element,
          position: position,
          mouseColumn: mouseColumn,
        );

  @override
  final String outsidePosition;

  @override
  final num outsideDistance;
}

/// 1:1: `EditorMouseEvent` subset.
class DragEditorMouseEvent {
  DragEditorMouseEvent(this.browserEvent, this.pos);
  final Object? browserEvent;
  final PageCoordinates pos;
}

/// 1:1: `IPointerHandlerHelper` subset.
abstract class IPointerHandlerHelper {
  Object get viewDomNode;
  Object getLastRenderData();
  void renderNow();
}

/// 1:1: `MouseTargetFactory.createMouseTarget` surface.
abstract class MouseTargetFactoryForDragScrolling {
  DragMouseTarget createMouseTarget(Object? lastRenderData,
      DragEditorPagePosition editorPos, PageCoordinates pos,
      Object relativePos, Object? unknown);
}

/// 1:1: DOM boundary injected for headless replay.
class DragScrollingEnvironment {
  const DragScrollingEnvironment({
    this.scheduleAnimationFrameOverride,
    this.getWindowOverride,
    this.createEditorPagePositionOverride,
    this.createCoordinatesRelativeToEditorOverride,
    this.nowOverride,
  });

  final IDisposable Function(Object? targetWindow, void Function() runner)?
      scheduleAnimationFrameOverride;
  final Object? Function(Object? e)? getWindowOverride;
  final DragEditorPagePosition Function(Object node)?
      createEditorPagePositionOverride;
  final Object Function(Object node, DragEditorPagePosition editorPos,
      PageCoordinates pos)? createCoordinatesRelativeToEditorOverride;
  final int Function()? nowOverride;

  IDisposable scheduleAnimationFrame(
      Object? targetWindow, void Function() runner) {
    final IDisposable Function(Object?, void Function())? f =
        scheduleAnimationFrameOverride;
    if (f != null) return f(targetWindow, runner);
    return dom.scheduleAtNextAnimationFrame(
        targetWindow as CodeWindow, runner);
  }

  Object? getWindow(Object? e) {
    final Object? Function(Object?)? f = getWindowOverride;
    if (f != null) return f(e);
    return dom.getWindow(e);
  }

  DragEditorPagePosition createEditorPagePosition(Object node) {
    final DragEditorPagePosition Function(Object)? f =
        createEditorPagePositionOverride;
    if (f != null) return f(node);
    return DragEditorPagePosition(0, 0, 0, 0);
  }

  Object createCoordinatesRelativeToEditor(
      Object node, DragEditorPagePosition editorPos, PageCoordinates pos) {
    final Object Function(Object, DragEditorPagePosition, PageCoordinates)? f =
        createCoordinatesRelativeToEditorOverride;
    if (f != null) return f(node, editorPos, pos);
    return PageCoordinates(0, 0);
  }

  int now() {
    final int Function()? f = nowOverride;
    if (f != null) return f();
    return DateTime.now().millisecondsSinceEpoch;
  }

  static const DragScrollingEnvironment instance = DragScrollingEnvironment();
}

typedef _DispatchMouse = void Function(DragMouseTarget position,
    bool inSelectionMode, int revealType);

dynamic _option(ViewContext context, int id) =>
    (context.configuration as dynamic).options.get(id);

/// 1:1: `export abstract class DragScrolling extends Disposable`.
abstract class DragScrolling extends Disposable {
  DragScrolling(
    this._context,
    this._viewHelper,
    this._mouseTargetFactory,
    this._dispatchMouse, [
    this._env = DragScrollingEnvironment.instance,
  ]) : super();

  final ViewContext _context;
  final IPointerHandlerHelper _viewHelper;
  final MouseTargetFactoryForDragScrolling _mouseTargetFactory;
  final _DispatchMouse _dispatchMouse;
  final DragScrollingEnvironment _env;

  DragScrollingOperation? _operation;

  @override
  void dispose() {
    super.dispose();
    stop();
  }

  /// 1:1: `start(position, mouseEvent)`.
  void start(DragMouseTargetOutsideEditor position,
      DragEditorMouseEvent mouseEvent) {
    final DragScrollingOperation? operation = _operation;
    if (operation != null) {
      operation.setPosition(position, mouseEvent);
    } else {
      _operation =
          _createDragScrollingOperation(position, mouseEvent);
    }
  }

  /// 1:1: `stop()`.
  void stop() {
    final DragScrollingOperation? operation = _operation;
    if (operation != null) {
      operation.dispose();
      _operation = null;
    }
  }

  /// 1:1: `_createDragScrollingOperation`.
  DragScrollingOperation _createDragScrollingOperation(
      DragMouseTargetOutsideEditor position, DragEditorMouseEvent mouseEvent);
}

/// 1:1: `export abstract class DragScrollingOperation extends Disposable`.
abstract class DragScrollingOperation extends Disposable {
  DragScrollingOperation(
    this._context,
    this._viewHelper,
    this._mouseTargetFactory,
    this._dispatchMouse,
    this._position,
    this._mouseEvent, [
    this._env = DragScrollingEnvironment.instance,
  ]) : super() {
    _lastTime = _env.now();
    _animationFrameDisposable = _env.scheduleAnimationFrame(
        _env.getWindow(_mouseEvent.browserEvent), _execute);
  }

  final ViewContext _context;
  final IPointerHandlerHelper _viewHelper;
  final MouseTargetFactoryForDragScrolling _mouseTargetFactory;
  final _DispatchMouse _dispatchMouse;
  final DragScrollingEnvironment _env;

  DragMouseTargetOutsideEditor _position;
  DragEditorMouseEvent _mouseEvent;
  late int _lastTime;
  late IDisposable _animationFrameDisposable;

  @override
  void dispose() {
    _animationFrameDisposable.dispose();
    super.dispose();
  }

  /// 1:1: `setPosition`.
  void setPosition(DragMouseTargetOutsideEditor position,
      DragEditorMouseEvent mouseEvent) {
    _position = position;
    _mouseEvent = mouseEvent;
  }

  /// 1:1: `_tick()` — update state and return elapsed ms since last time.
  int _tick() {
    final int now = _env.now();
    final int elapsed = now - _lastTime;
    _lastTime = now;
    return elapsed;
  }

  /// 1:1: `_execute()`.
  void _execute();

  /// Exposed for the 1:1 truth replay (TS `private` is compile-time only).
  num getScrollSpeedForTest();

  num get lineHeightForTest =>
      (_option(_context, EditorOption.lineHeight) as num);

  num get layoutHeightForTest =>
      (_option(_context, EditorOption.layoutInfo) as dynamic).height as num;

  num get layoutContentWidthForTest =>
      (_option(_context, EditorOption.layoutInfo) as dynamic).contentWidth as num;

  num get horizontalScrollbarHeightForTest =>
      (_option(_context, EditorOption.layoutInfo) as dynamic)
          .horizontalScrollbarHeight as num;

  num get typicalFullwidthCharacterWidthForTest =>
      (_option(_context, EditorOption.fontInfo) as dynamic)
          .typicalFullwidthCharacterWidth as num;

  bool get isRtlForTest {
    final int line = _position.position!.lineNumber;
    return (_context.viewModel as dynamic).getTextDirection(line) ==
        TextDirection.RTL;
  }
}

/// 1:1: `export class TopBottomDragScrolling extends DragScrolling`.
class TopBottomDragScrolling extends DragScrolling {
  TopBottomDragScrolling(
    ViewContext context,
    IPointerHandlerHelper viewHelper,
    MouseTargetFactoryForDragScrolling mouseTargetFactory,
    _DispatchMouse dispatchMouse, [
    DragScrollingEnvironment env = DragScrollingEnvironment.instance,
  ]) : super(context, viewHelper, mouseTargetFactory, dispatchMouse, env);

  @override
  DragScrollingOperation _createDragScrollingOperation(
          DragMouseTargetOutsideEditor position,
          DragEditorMouseEvent mouseEvent) =>
      TopBottomDragScrollingOperation(_context, _viewHelper,
          _mouseTargetFactory, _dispatchMouse, position, mouseEvent, _env);
}

/// 1:1: `export class TopBottomDragScrollingOperation`.
class TopBottomDragScrollingOperation extends DragScrollingOperation {
  TopBottomDragScrollingOperation(
    ViewContext context,
    IPointerHandlerHelper viewHelper,
    MouseTargetFactoryForDragScrolling mouseTargetFactory,
    _DispatchMouse dispatchMouse,
    DragMouseTargetOutsideEditor position,
    DragEditorMouseEvent mouseEvent, [
    DragScrollingEnvironment env = DragScrollingEnvironment.instance,
  ]) : super(context, viewHelper, mouseTargetFactory, dispatchMouse, position,
            mouseEvent, env);

  /// 1:1: `_getScrollSpeed()` — number of lines per second to auto-scroll.
  num _getScrollSpeed() {
    final num lineHeight = lineHeightForTest;
    final num viewportInLines = layoutHeightForTest / lineHeight;
    final num outsideDistanceInLines = _position.outsideDistance / lineHeight;

    if (outsideDistanceInLines <= 1.5) {
      return math.max(30, viewportInLines * (1 + outsideDistanceInLines));
    }
    if (outsideDistanceInLines <= 3) {
      return math.max(60, viewportInLines * (2 + outsideDistanceInLines));
    }
    return math.max(200, viewportInLines * (7 + outsideDistanceInLines));
  }

  @override
  num getScrollSpeedForTest() => _getScrollSpeed();

  @override
  void _execute() {
    final num lineHeight = lineHeightForTest;
    final num scrollSpeedInLines = _getScrollSpeed();
    final int elapsed = _tick();
    final num scrollInPixels = scrollSpeedInLines * (elapsed / 1000) * lineHeight;
    final num scrollValue = _position.outsidePosition == 'above'
        ? -scrollInPixels
        : scrollInPixels;

    (_context.viewModel.viewLayout as dynamic).deltaScrollNow(0, scrollValue);
    _viewHelper.renderNow();

    final dynamic viewportData =
        (_context.viewLayout as dynamic).getLinesViewportData();
    final int edgeLineNumber = _position.outsidePosition == 'above'
        ? viewportData.startLineNumber as int
        : viewportData.endLineNumber as int;
    final bool cannotScrollAnymore = _position.outsidePosition == 'above'
        ? viewportData.startLineNumber == 1
        : viewportData.endLineNumber ==
            (_context.viewModel as dynamic).getLineCount();

    // First, try to find a position that matches the horizontal position of
    // the mouse.
    DragMouseTarget mouseTarget;
    {
      final DragEditorPagePosition editorPos =
          _env.createEditorPagePosition(_viewHelper.viewDomNode);
      final num horizontalScrollbarHeight = horizontalScrollbarHeightForTest;
      final PageCoordinates pos = PageCoordinates(
          _mouseEvent.pos.x,
          editorPos.y +
              editorPos.height -
              horizontalScrollbarHeight -
              0.1);
      final Object relativePos = _env.createCoordinatesRelativeToEditor(
          _viewHelper.viewDomNode, editorPos, pos);
      mouseTarget = _mouseTargetFactory.createMouseTarget(
          _viewHelper.getLastRenderData(), editorPos, pos, relativePos, null);
    }
    if (mouseTarget.position == null ||
        mouseTarget.position!.lineNumber != edgeLineNumber ||
        cannotScrollAnymore) {
      if (_position.outsidePosition == 'above') {
        mouseTarget = DragMouseTarget.createOutsideEditor(
            _position.mouseColumn, Position(edgeLineNumber, 1), 'above',
            _position.outsideDistance);
      } else {
        mouseTarget = DragMouseTarget.createOutsideEditor(
            _position.mouseColumn,
            Position(
                edgeLineNumber,
                (_context.viewModel as dynamic)
                    .getLineMaxColumn(edgeLineNumber) as int),
            'below',
            _position.outsideDistance);
      }
    }

    _dispatchMouse(mouseTarget, true, NavigationCommandRevealType.None);
    _animationFrameDisposable = _env.scheduleAnimationFrame(
        _env.getWindow(mouseTarget.element), _execute);
  }
}

/// 1:1: `export class LeftRightDragScrolling extends DragScrolling`.
class LeftRightDragScrolling extends DragScrolling {
  LeftRightDragScrolling(
    ViewContext context,
    IPointerHandlerHelper viewHelper,
    MouseTargetFactoryForDragScrolling mouseTargetFactory,
    _DispatchMouse dispatchMouse, [
    DragScrollingEnvironment env = DragScrollingEnvironment.instance,
  ]) : super(context, viewHelper, mouseTargetFactory, dispatchMouse, env);

  @override
  DragScrollingOperation _createDragScrollingOperation(
          DragMouseTargetOutsideEditor position,
          DragEditorMouseEvent mouseEvent) =>
      LeftRightDragScrollingOperation(_context, _viewHelper,
          _mouseTargetFactory, _dispatchMouse, position, mouseEvent, _env);
}

/// 1:1: `export class LeftRightDragScrollingOperation`.
class LeftRightDragScrollingOperation extends DragScrollingOperation {
  LeftRightDragScrollingOperation(
    ViewContext context,
    IPointerHandlerHelper viewHelper,
    MouseTargetFactoryForDragScrolling mouseTargetFactory,
    _DispatchMouse dispatchMouse,
    DragMouseTargetOutsideEditor position,
    DragEditorMouseEvent mouseEvent, [
    DragScrollingEnvironment env = DragScrollingEnvironment.instance,
  ]) : super(context, viewHelper, mouseTargetFactory, dispatchMouse, position,
            mouseEvent, env);

  /// 1:1: `_getScrollSpeed()` — number of cols per second to auto-scroll.
  num _getScrollSpeed() {
    final num charWidth = typicalFullwidthCharacterWidthForTest;
    final num viewportInChars = layoutContentWidthForTest / charWidth;
    final num outsideDistanceInChars = _position.outsideDistance / charWidth;
    if (outsideDistanceInChars <= 1.5) {
      return math.max(30, viewportInChars * (1 + outsideDistanceInChars));
    }
    if (outsideDistanceInChars <= 3) {
      return math.max(60, viewportInChars * (2 + outsideDistanceInChars));
    }
    return math.max(200, viewportInChars * (7 + outsideDistanceInChars));
  }

  @override
  num getScrollSpeedForTest() => _getScrollSpeed();

  @override
  void _execute() {
    final num charWidth = typicalFullwidthCharacterWidthForTest;
    final num scrollSpeedInChars = _getScrollSpeed();
    final int elapsed = _tick();
    final num scrollInPixels =
        scrollSpeedInChars * (elapsed / 1000) * charWidth * 0.5;
    final num scrollValue = _position.outsidePosition == 'left'
        ? -scrollInPixels
        : scrollInPixels;

    (_context.viewModel.viewLayout as dynamic).deltaScrollNow(scrollValue, 0);
    _viewHelper.renderNow();

    if (_position.position == null) {
      return;
    }
    final int edgeLineNumber = _position.position!.lineNumber;

    DragMouseTarget mouseTarget;

    // In case of RTL, the line is exceeded on the left. Otherwise on the right.
    final bool isRtl = isRtlForTest;
    final String exceedingPosition = isRtl ? 'left' : 'right';
    if (_position.outsidePosition == exceedingPosition) {
      // Move the selection to the far end of the line.
      final int lineWidth =
          (_context.viewModel as dynamic).getLineMaxColumn(edgeLineNumber) as int;
      mouseTarget = DragMouseTarget.createOutsideEditor(
          lineWidth,
          Position(edgeLineNumber, lineWidth),
          'right',
          _position.outsideDistance);
    } else {
      // Move the selection to the beginning of the line.
      mouseTarget = DragMouseTarget.createOutsideEditor(1,
          Position(edgeLineNumber, 1), 'left', _position.outsideDistance);
    }

    _dispatchMouse(mouseTarget, true, NavigationCommandRevealType.None);
    _animationFrameDisposable = _env.scheduleAnimationFrame(
        _env.getWindow(mouseTarget.element), _execute);
  }
}
