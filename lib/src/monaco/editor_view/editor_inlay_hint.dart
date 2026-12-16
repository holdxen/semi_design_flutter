// Injected-text inlay hints consumed by `EditorViewport`.
//
// A hint is inserted into the row's display text at its model position, so the
// text after it shifts right and the row's shaped width includes the hint.
import 'dart:ui' show Color;

/// One inlay hint in model coordinates.
class EditorInlayHint {
  const EditorInlayHint({
    required this.line,
    required this.column,
    required this.label,
    this.color,
    this.background,
    this.paddingLeft = true,
    this.paddingRight = true,
  });

  /// 1-based model line.
  final int line;

  /// 1-based model column the hint is injected before.
  final int column;

  final String label;
  final Color? color;
  final Color? background;
  final bool paddingLeft;
  final bool paddingRight;

  String get displayText =>
      '${paddingLeft ? ' ' : ''}$label${paddingRight ? ' ' : ''}';
}
