import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart' show ChangeNotifier;

/// Holds the editor's 2-D scroll offset plus the current viewport / content
/// extents, and clamps the offset so it always stays in range.
///
/// The render object owns the geometry: it calls [applyMetrics] during layout
/// (without notifying, since notifying during layout is illegal). Everything
/// else (wheel, drag, keyboard, reveal) calls [scrollBy] / [scrollTo], which
/// clamp against the last-known extents and notify listeners so the render
/// object repaints.
class ScrollBridge extends ChangeNotifier {
  ScrollBridge({Offset initial = Offset.zero}) : _offset = initial;

  Offset _offset;
  Size _viewport = Size.zero;
  Size _content = Size.zero;

  Offset get offset => _offset;
  Size get viewport => _viewport;
  Size get content => _content;

  double get maxScrollY => math.max(0, _content.height - _viewport.height);
  double get maxScrollX => math.max(0, _content.width - _viewport.width);

  /// Updates viewport/content extents and silently re-clamps the offset.
  ///
  /// Does **not** notify listeners; called from the render object's layout pass
  /// (which repaints anyway). Returns `true` if the offset had to be clamped.
  bool applyMetrics(Size viewport, Size content) {
    _viewport = viewport;
    _content = content;
    final Offset clamped = _clamp(_offset);
    final bool changed = clamped != _offset;
    _offset = clamped;
    return changed;
  }

  /// Scrolls by [delta] (clamped) and notifies listeners if it moved.
  void scrollBy(Offset delta) => scrollTo(_offset + delta);

  /// Scrolls to [target] (clamped) and notifies listeners if it moved.
  void scrollTo(Offset target) {
    final Offset clamped = _clamp(target);
    if (clamped == _offset) return;
    _offset = clamped;
    notifyListeners();
  }

  /// Scrolls vertically so [y] (content-space pixels) sits at the top.
  void scrollToY(double y) => scrollTo(Offset(_offset.dx, y));

  /// Resets both offsets to the origin.
  void reset() => scrollTo(Offset.zero);

  Offset _clamp(Offset value) {
    return Offset(
      value.dx.clamp(0.0, maxScrollX),
      value.dy.clamp(0.0, maxScrollY),
    );
  }
}
