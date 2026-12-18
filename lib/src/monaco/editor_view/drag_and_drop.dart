// `contrib/dnd` visuals.
//
// Upstream (`src/vs/editor/contrib/dnd/browser/dnd.css`) paints the drop
// position with a decoration whose class name is `dnd-target`:
//
// ```css
// .monaco-editor.vs .dnd-target,
// .monaco-editor.hc-light .dnd-target {
//   border-right: 2px dotted black;
//   color: white; /* opposite of black */
// }
// .monaco-editor.vs-dark .dnd-target {
//   border-right: 2px dotted #AEAFAD;
//   color: #51504f; /* opposite of #AEAFAD */
// }
// .monaco-editor.hc-black .dnd-target {
//   border-right: 2px dotted #fff;
//   color: #000; /* opposite of #fff */
// }
// ```
//
// `DragAndDropController.showAt` uses a *zero-length* range
// (`Range(position, position)`), so the declared `color` styles no glyph: only
// the dotted right border is visible. The port paints that border as an
// overlay at the same spot and deliberately adds no dragged-selection shadow
// or other embellishment (upstream has none).
//
// The cursor change is the second half of the contribution: while a drag is in
// flight `dnd.ts` sets `mouseStyle` to `'copy'` when the trigger modifier is
// held and `'default'` otherwise (`_onEditorMouseDrag`), restoring `'text'`
// on drop/cancel.
import 'dart:math' as math;
import 'dart:ui' show Canvas, Color, Offset, Paint, PaintingStyle, Rect, Size;

import 'package:flutter/rendering.dart' show CustomPainter;

import '../controller/monaco_editor_controller.dart' show MonacoEditorController;
import '../textbuffer/range.dart' show Range;

/// The `.dnd-target` border colour for a theme base (`dnd.css`).
///
/// `vs` and `hc-light` use black; `vs-dark` uses `#AEAFAD`; `hc-black` uses
/// white. The base theme (`isDark` plus high contrast) is the only distinction
/// upstream makes.
Color dragAndDropTargetBorderColor({
  required bool isDark,
  bool isHighContrast = false,
}) {
  if (isHighContrast) {
    return isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
  }
  return isDark ? const Color(0xFFAEAFAD) : const Color(0xFF000000);
}

/// Paints `.dnd-target`'s `border-right: 2px dotted <colour>`.
///
/// CSS `dotted` with a 2px border draws 2px squares separated by a gap of the
/// same size, so the dots are laid out every 4px down the line height.
class DragAndDropTargetPainter extends CustomPainter {
  const DragAndDropTargetPainter({
    required this.color,
    this.width = 2,
    this.dotLength = 2,
    this.gapLength = 2,
  });

  final Color color;

  /// Border width in logical pixels (CSS `2px`).
  final double width;

  /// Length of one dot along the vertical axis.
  final double dotLength;

  /// Gap between two dots. CSS dotted uses the border width as the step.
  final double gapLength;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final double step = dotLength + gapLength;
    for (double y = 0; y < size.height; y += step) {
      final double bottom = math.min(y + dotLength, size.height);
      canvas.drawRect(
        Rect.fromLTWH(size.width - width, y, width, bottom - y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(DragAndDropTargetPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.width != width ||
      oldDelegate.dotLength != dotLength ||
      oldDelegate.gapLength != gapLength;
}

/// A selection in flight, offered to other editors when the pointer leaves the
/// editor it was grabbed in.
///
/// This is a port extension: upstream `contrib/dnd` is per-editor, and a
/// pointer-up outside the editor cancels the drag (`mouseHandler` only emits
/// `onMouseDrop` for a target inside the editor). The port keeps the same
/// in-editor command and lets a *different* editor apply the drop instead of
/// discarding the selection.
class TextDragPayload {
  const TextDragPayload({
    required this.controller,
    required this.range,
    required this.text,
  });

  /// The editor the selection was dragged from.
  final MonacoEditorController controller;

  /// The dragged model range.
  final Range range;

  /// The dragged text (`model.getValueInRange(selection)`).
  final String text;
}

/// A surface that may receive a [TextDragPayload].
class TextDropSurface {
  const TextDropSurface({required this.tryDrop});

  /// Applies the payload at [globalPosition] if the point is inside this
  /// surface and the surface accepts the drop. Returns true when an edit was
  /// applied.
  final bool Function(TextDragPayload payload, Offset globalPosition) tryDrop;
}

/// Registered editor surfaces, consulted in reverse registration order so the
/// most recently built editor wins a point both surfaces consider theirs
/// (overlapping widgets).
abstract final class TextDropRegistry {
  static final List<TextDropSurface> _surfaces = <TextDropSurface>[];

  static void register(TextDropSurface surface) => _surfaces.add(surface);

  static void unregister(TextDropSurface surface) => _surfaces.remove(surface);

  /// Offers [payload] to the surfaces under [globalPosition].
  static bool dropAt(Offset globalPosition, TextDragPayload payload) {
    for (final TextDropSurface surface in _surfaces.reversed) {
      if (surface.tryDrop(payload, globalPosition)) return true;
    }
    return false;
  }
}
