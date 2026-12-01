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

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'editor_line_metrics.dart';

/// Scroll position plus the extents it is clamped against.
class EditorScrollState extends ChangeNotifier {
  EditorScrollState({
    double scrollTop = 0,
    double scrollLeft = 0,
  })  : _scrollTop = scrollTop,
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
    final bool changed =
        clampedTop != _scrollTop || clampedLeft != _scrollLeft;
    _scrollTop = clampedTop;
    _scrollLeft = clampedLeft;
    return changed;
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
  String toString() => 'EditorScrollState(top: $scrollTop, left: $scrollLeft, '
      'viewport: ${viewportWidth}x$viewportHeight, '
      'content: ${contentWidth}x$contentHeight)';
}
