// Scroll state for the editor.
//
// 1:1 reference: `ViewLayout`'s scroll members (`scrollTop`, `scrollLeft`,
// `getScrollHeight`, `getScrollWidth`, `setScrollPosition`). Reduced to what a
// Flutter host needs: a value object plus clamping, driven by a
// `ChangeNotifier` so the viewport rebuilds only when the offset really moved.
//
// Why not a `ScrollController`: the editor owns its scroll model. Monaco's
// `ViewLayout` also owns the viewport maths (row window, visible ranges), and the
// scroll view in Flutter would compete for the same offsets — the same reason
// `EditorLinesViewport` deliberately has no scroll view inside it.

import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, ValueNotifier;
import 'package:flutter/gestures.dart'
    show GestureBinding, PointerScrollEvent, PointerSignalEvent;

import 'editor_line_metrics.dart';
import 'view_layout.dart';

/// Scroll position plus the extents it is clamped against.
class EditorScrollState extends ChangeNotifier {
  EditorScrollState({double scrollTop = 0, double scrollLeft = 0})
    : _scrollTop = scrollTop,
      _scrollLeft = scrollLeft;

  double _scrollTop;
  double _scrollLeft;

  double _contentWidth = 0;
  double _contentHeight = 0;
  double _viewportWidth = 0;
  double _viewportHeight = 0;

  double get scrollTop => _scrollTop;
  double get scrollLeft => _scrollLeft;

  double get contentWidth => _contentWidth;
  double get contentHeight => _contentHeight;
  double get viewportWidth => _viewportWidth;
  double get viewportHeight => _viewportHeight;

  /// 1:1: `ViewLayout.getScrollHeight() - viewportHeight`, floored at 0.
  double get maxScrollTop =>
      _contentHeight > _viewportHeight ? _contentHeight - _viewportHeight : 0;

  /// 1:1: `ViewLayout.getScrollWidth() - viewportWidth`, floored at 0.
  double get maxScrollLeft =>
      _contentWidth > _viewportWidth ? _contentWidth - _viewportWidth : 0;

  /// Whether the content is taller than the viewport.
  bool get canScrollVertically => maxScrollTop > 0;

  /// Whether the content is wider than the viewport.
  bool get canScrollHorizontally => maxScrollLeft > 0;

  /// Updates the extents and re-clamps.
  ///
  /// Called from layout, where notifying is illegal, so this returns whether the
  /// offset changed and leaves the notification to the caller's next frame.
  bool applyMetrics({
    required double contentWidth,
    required double contentHeight,
    required double viewportWidth,
    required double viewportHeight,
  }) {
    _contentWidth = contentWidth;
    _contentHeight = contentHeight;
    _viewportWidth = viewportWidth;
    _viewportHeight = viewportHeight;

    final double clampedTop = _clampTop(_scrollTop);
    final double clampedLeft = _clampLeft(_scrollLeft);
    final bool changed = clampedTop != _scrollTop || clampedLeft != _scrollLeft;
    _scrollTop = clampedTop;
    _scrollLeft = clampedLeft;
    return changed;
  }

  /// Publishes an offset change produced by clamping in [applyMetrics].
  ///
  /// Kept separate because [applyMetrics] runs during layout, where notifying
  /// listeners synchronously is illegal; the view schedules this for the next
  /// frame.
  void notifyAfterClamp() => notifyListeners();

  /// Fires when [applyMetrics] changed an extent without a scroll offset
  /// changing (no [notifyListeners] then).
  ///
  /// The side-by-side diff shares one [EditorScrollState] between two panes;
  /// the pane that owns the dimensions changes them during layout, and the
  /// other pane's scrollbar layer has to rebuild against the new extents even
  /// though no scroll happened.
  final ValueNotifier<int> _dimensionsRevision = ValueNotifier<int>(0);

  /// Listenable for content/viewport dimension changes; notified by
  /// [notifyDimensionsChanged] after the frame that applied them.
  Listenable get dimensionsListenable => _dimensionsRevision;

  /// Publishes a dimension change from [applyMetrics]. Called post-frame by
  /// the view that applied the metrics.
  void notifyDimensionsChanged() {
    _dimensionsRevision.value++;
  }

  @override
  void dispose() {
    _dimensionsRevision.dispose();
    super.dispose();
  }

  /// 1:1: `ViewLayout.setScrollPosition` — clamps, then notifies.
  void setScrollPosition({double? top, double? left}) {
    final double nextTop = top == null ? _scrollTop : _clampTop(top);
    final double nextLeft = left == null ? _scrollLeft : _clampLeft(left);
    if (nextTop == _scrollTop && nextLeft == _scrollLeft) return;
    _scrollTop = nextTop;
    _scrollLeft = nextLeft;
    notifyListeners();
  }

  /// Scrolls by a delta, clamped.
  void scrollBy({double dx = 0, double dy = 0}) =>
      setScrollPosition(top: _scrollTop + dy, left: _scrollLeft + dx);

  /// Scrolls so [lineNumber] is the first visible row.
  ///
  /// 1:1: `ViewLayout.revealLine`'s minimal case; centring is a later refinement.
  void revealLine(int lineNumber, EditorLineMetrics metrics) {
    final double top = metrics.rowTop(lineNumber);
    if (top < _scrollTop || top >= _scrollTop + _viewportHeight) {
      setScrollPosition(top: top);
    }
  }

  /// Clamps [lineNumber] into the visible range and scrolls the minimum needed.
  ///
  /// 1:1: `ViewLayout.revealRange`'s "scroll the least amount" rule.
  void revealLineMinimal(int lineNumber, EditorLineMetrics metrics) {
    final double top = metrics.rowTop(lineNumber);
    final double bottom = top + metrics.lineHeight;
    if (top < _scrollTop) {
      setScrollPosition(top: top);
    } else if (bottom > _scrollTop + _viewportHeight) {
      setScrollPosition(top: bottom - _viewportHeight);
    }
  }

  /// Scrolls so [lineNumber]'s top edge is the first visible row, using a
  /// `ViewLayout` so padding, custom row heights and view zones above the line
  /// are included.
  ///
  /// Layout-aware counterpart of [revealLine] (which still uses the fixed-height
  /// `EditorLineMetrics` arithmetic for existing `SemiCodeView`/`SemiCodeEditor`
  /// callers). The layout should be built at this state's current
  /// `scrollTop`/`viewportHeight`; [ViewLayout.scrollOffsetForLineTop] is used.
  void revealLineInLayout(int lineNumber, ViewLayout layout) {
    final double top = layout.scrollOffsetForLineTop(lineNumber);
    if (top < _scrollTop || top >= _scrollTop + _viewportHeight) {
      setScrollPosition(top: top);
    }
  }

  /// Minimal scroll that reveals [lineNumber], delegating to
  /// [ViewLayout.scrollOffsetToReveal].
  ///
  /// Layout-aware counterpart of [revealLineMinimal]. A line whose visual box
  /// already lies inside the viewport leaves the scroll offset untouched; the
  /// line's real top/bottom (custom height + zones above) decide the target.
  void revealLineMinimalInLayout(int lineNumber, ViewLayout layout) {
    final double? next = layout.scrollOffsetToReveal(lineNumber);
    if (next != null && next != _scrollTop) setScrollPosition(top: next);
  }

  double _clampTop(double value) {
    if (value < 0) return 0;
    final double max = maxScrollTop;
    return value > max ? max : value;
  }

  double _clampLeft(double value) {
    if (value < 0) return 0;
    final double max = maxScrollLeft;
    return value > max ? max : value;
  }

  /// Resets to the origin (used when the model is replaced).
  void reset() {
    if (_scrollTop == 0 && _scrollLeft == 0) return;
    _scrollTop = 0;
    _scrollLeft = 0;
    notifyListeners();
  }

  @override
  String toString() =>
      'EditorScrollState(top: $scrollTop, left: $scrollLeft, '
      'viewport: ${viewportWidth}x$viewportHeight, '
      'content: ${contentWidth}x$contentHeight)';
}

/// Registers a wheel handler for [event] with Flutter's [PointerSignalResolver].
///
/// Handling a [PointerScrollEvent] directly from `Listener.onPointerSignal` is wrong when
/// the viewer is nested in another scrollable — the demo page wraps every editor in a
/// `ListView`, so a wheel over the editor would scroll the page *as well as* the editor.
/// Multiple listeners in the hit-test path all receive the signal; the resolver lets only
/// the deepest interested handler act. Registering here makes the editor win over the
/// surrounding page, which is what "the wheel scrolls the code" means.
///
/// [shiftPressed] is read by the caller (from [HardwareKeyboard]) because the viewer should
/// not depend on the keyboard service.
void registerWheelScroll(
  PointerSignalEvent event,
  EditorScrollState scroll, {
  required bool shiftPressed,
  bool altPressed = false,
  double sensitivity = 1,
  double fastSensitivity = 5,
  bool predominantAxis = true,
  double stepX = 0,
  double stepY = 60,
}) {
  if (event is! PointerScrollEvent) return;
  GestureBinding.instance.pointerSignalResolver.register(event, (
    PointerSignalEvent resolved,
  ) {
    if (resolved is! PointerScrollEvent) return;
    applyWheelScroll(
      scroll,
      dx: resolved.scrollDelta.dx,
      dy: resolved.scrollDelta.dy,
      shiftPressed: shiftPressed,
      altPressed: altPressed,
      sensitivity: sensitivity,
      fastSensitivity: fastSensitivity,
      predominantAxis: predominantAxis,
      stepX_: stepX,
      stepY_: stepY,
    );
  });
}

/// Whether [event] would change [scroll]'s offset, without mutating it.
///
/// Mirrors the delta transformation of [applyWheelScroll] (upstream computes
/// `consumeMouseWheel = didScroll` by comparing the future scroll position).
/// Used when `alwaysConsumeMouseWheel` is false, so a wheel that changes
/// nothing is left for an enclosing scrollable to handle.
///
/// The port implements upstream's **editor** consume rule exactly:
/// `consumeMouseWheel = didScroll || alwaysConsumeMouseWheel`
/// (`scrollableElement.ts:571-577`). The third term upstream declares —
/// `consumeMouseWheelIfScrollbarIsNeeded && (vertical.isNeeded() ||
/// horizontal.isNeeded())` (`:576`; option default **false** at `:780`) — is
/// deliberately absent: `editorScrollbar.ts:44-65` never sets it and no
/// `src/vs/editor/**` call site does (grep leaves only VS Code workbench
/// hosts — `hoverWidget.ts:42`, `actionList.ts:2914`, the chat widgets,
/// `terminalInstance.ts:2331` (false), `inlineChatZoneWidget.ts:140`,
/// `connectionDiagnosticsReport.ts:62` — none of which the port hosts), so
/// the Monaco editor always runs the two-term rule. Pinned by
/// `test/monaco/editor_view/wheel_consume_rule_test.dart`.
bool wheelWouldScroll(
  EditorScrollState scroll,
  PointerScrollEvent event, {
  required bool shiftPressed,
  bool altPressed = false,
  double sensitivity = 1,
  double fastSensitivity = 5,
  bool predominantAxis = true,
}) {
  double dxValue = event.scrollDelta.dx;
  double dyValue = event.scrollDelta.dy;
  if (shiftPressed && dxValue == 0) {
    dxValue = dyValue;
    dyValue = 0;
  }
  if (predominantAxis && !shiftPressed) {
    if (dyValue.abs() >= dxValue.abs()) {
      dxValue = 0;
    } else {
      dyValue = 0;
    }
  }
  final double factor = sensitivity * (altPressed ? fastSensitivity : 1);
  final double nextLeft = (scroll.scrollLeft + dxValue * factor).clamp(
    0.0,
    scroll.maxScrollLeft,
  );
  final double nextTop = (scroll.scrollTop + dyValue * factor).clamp(
    0.0,
    scroll.maxScrollTop,
  );
  return nextLeft != scroll.scrollLeft || nextTop != scroll.scrollTop;
}

/// Applies a wheel event's deltas to [scroll].
///
/// Shared by the content area and the line-number gutter: a wheel over the gutter has to
/// scroll the text, and it used to do nothing at all because only the content area had a
/// `Listener`.
///
/// 1:1: `View`'s wheel handler. A plain wheel reports only `dy`; the horizontal axis comes
/// from a trackpad's `dx`, or from Shift + wheel, which every desktop editor maps to
/// horizontal.
void applyWheelScroll(
  EditorScrollState scroll, {
  required double dx,
  required double dy,
  required bool shiftPressed,
  bool altPressed = false,
  double sensitivity = 1,
  double fastSensitivity = 5,
  bool predominantAxis = true,
  double stepX_ = 0,
  double stepY_ = 60,
}) {
  double dxValue = dx;
  double dyValue = dy;
  if (shiftPressed && dxValue == 0) {
    dxValue = dyValue;
    dyValue = 0;
  }
  if (predominantAxis && !shiftPressed) {
    // 1:1: `ScrollableElement._onMouseWheel` — `if (Math.abs(deltaY) >=
    // Math.abs(deltaX)) deltaX = 0; else deltaY = 0;` (ties go to the vertical).
    if (dyValue.abs() >= dxValue.abs()) {
      dxValue = 0;
    } else {
      dyValue = 0;
    }
  }
  final double factor = sensitivity * (altPressed ? fastSensitivity : 1);
  scroll.scrollBy(dx: dxValue * factor, dy: dyValue * factor);
}
