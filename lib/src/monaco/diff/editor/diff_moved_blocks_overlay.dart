// Moved-blocks connector overlay for the side-by-side diff layout.
//
// 1:1 reference: VS Code `bfbf12b35b9`
// `src/vs/editor/browser/widget/diffEditor/features/movedBlocksLinesFeature.ts`:
// the SVG element (`.moved-blocks-lines`) is positioned at
// `info.width - info.verticalScrollbarWidth` inside the diff editor's root and
// contains one `<path>` + `<polygon>` + `<rect>` per moved block, in the
// coordinates computed by [MovedBlocksGeometry].
//
// Flutter has no SVG element here, so the same coordinates are painted by a
// `CustomPainter`. The geometry (track assignment, centres, widths, arrow
// points, overlay text) lives in `diff_moved_blocks.dart` and is unit tested
// there; this file only draws it.
//
// Documented deviations:
//  * upstream anchors the SVG in the diff editor's DOM and lets it scroll with
//    the editors' `scrollTop` observables; the port recomputes the geometry from
//    the shared scroll state on every frame (same arithmetic, same result).
//  * upstream's per-move `ViewZoneOverlayWidget` caption is rendered by the
//    pane's own moved-block view-zone builder
//    (`DiffEditorPane` `_DiffMovedBlockCaption`), and the per-move
//    `blockClassName` outline is painted by `_MovedBlockOutlinePainter`; this
//    file only draws the connectors, exactly like upstream's
//    `.moved-blocks-lines` SVG does.

import 'package:flutter/widgets.dart';

import '../lines_diff_computer.dart' show MovedText;
import 'diff_moved_blocks.dart';

/// Paints the moved-blocks connectors for one frame.
///
/// [geometry] is `null` when there is nothing to draw (no moves, or a layout
/// that is not side by side) — upstream sets the SVG width to 0 in that case.
class DiffMovedBlocksLines extends StatelessWidget {
  const DiffMovedBlocksLines({
    super.key,
    required this.geometry,
    required this.borderColor,
    required this.activeBorderColor,
    required this.backgroundColor,
    this.activeMove,
  });

  final MovedBlocksGeometry? geometry;

  /// `diffEditor.move.border`.
  final Color borderColor;

  /// `diffEditor.moveActive.border` (`.currentMove`).
  final Color activeBorderColor;

  /// `editor.background`, painted inside the gutter rectangle.
  ///
  /// `style.css` `.monaco-diff-editor .moved-blocks-lines .arrow-rectangle
  /// { fill: var(--vscode-editor-background) }`: the rectangle that closes the
  /// connector's path is a background-coloured knockout, not a filled border.
  final Color backgroundColor;

  /// The move the cursor currently sits in (`setActiveMovedText`).
  final MovedText? activeMove;

  @override
  Widget build(BuildContext context) {
    final MovedBlocksGeometry? g = geometry;
    if (g == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: CustomPaint(
        key: const ValueKey<String>('diff-moved-blocks-lines'),
        size: Size.infinite,
        painter: _MovedBlocksLinesPainter(
          geometry: g,
          borderColor: borderColor,
          activeBorderColor: activeBorderColor,
          backgroundColor: backgroundColor,
          activeMove: activeMove,
        ),
      ),
    );
  }
}

class _MovedBlocksLinesPainter extends CustomPainter {
  _MovedBlocksLinesPainter({
    required this.geometry,
    required this.borderColor,
    required this.activeBorderColor,
    required this.backgroundColor,
    required this.activeMove,
  });

  final MovedBlocksGeometry geometry;
  final Color borderColor;
  final Color activeBorderColor;
  final Color backgroundColor;
  final MovedText? activeMove;

  @override
  void paint(Canvas canvas, Size size) {
    final double right = size.width;
    // `style.css` `.monaco-diff-editor .moved-blocks-lines path
    // { stroke-width: 2 }`.
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = movedBlockStrokeWidth;
    final Paint fill = Paint()..style = PaintingStyle.fill;

    for (int i = 0; i < geometry.connectors.length; i++) {
      final MovedBlockConnector line = geometry.connectors[i];
      final bool isActive = activeMove != null && line.move == activeMove;
      final Color color = isActive ? activeBorderColor : borderColor;
      stroke.color = color;
      fill.color = color;

      // `verticalY = lineAreaLeft + padding + track * 10`.
      final double verticalY = geometry.lineAreaLeft + geometry.layout.trackVerticalY(i);
      final double arrowWidth = movedBlockArrowSize;

      // `path.d = 'M 0 from L verticalY from L verticalY to L right-arrowWidth to'`
      final Path path = Path()
        ..moveTo(0, line.from)
        ..lineTo(verticalY, line.from)
        ..lineTo(verticalY, line.to)
        ..lineTo(right - arrowWidth, line.to);
      canvas.drawPath(path, stroke);

      // `arrowRight.points = (right - 15, to - 7.5) (right, to) (right - 15, to + 7.5)`
      final Path arrow = Path()
        ..moveTo(right - arrowWidth, line.arrowTop)
        ..lineTo(right, line.to)
        ..lineTo(right - arrowWidth, line.arrowBottom)
        ..close();
      canvas.drawPath(arrow, fill);

      // The gutter rectangle sits in the modified pane's
      // `glyphMarginWidth + lineNumbersWidth`; the port passes that width as
      // `geometry.rectWidth`.
      //
      // `style.css` `.arrow-rectangle { fill: var(--vscode-editor-background) }`:
      // the rect is a background-coloured knockout drawn over the text, so it
      // uses the editor background rather than the connector colour.
      final double rectWidth = geometry.rectWidth;
      if (rectWidth > 0) {
        canvas.drawRect(
          Rect.fromLTWH(
            right - rectWidth,
            line.rectTop,
            rectWidth,
            movedBlockRectHeight,
          ),
          Paint()
            ..style = PaintingStyle.fill
            ..color = backgroundColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_MovedBlocksLinesPainter oldDelegate) =>
      oldDelegate.geometry != geometry ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.activeBorderColor != activeBorderColor ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.activeMove != activeMove;
}
