// The diff overview ruler: a slim map of insertions/deletions plus the viewport
// slider. Monaco's `DiffEditorOverviewRuler` draws removed markers on the left
// half and inserted markers on the right half; a modified row has both.

import 'package:flutter/widgets.dart';

import 'diff_view_model.dart';
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import 'diff_theme.dart';

class DiffOverviewRuler extends StatelessWidget {
  const DiffOverviewRuler({
    super.key,
    required this.rows,
    required this.metrics,
    required this.scroll,
    required this.theme,
    required this.background,
    required this.foreground,
  });

  final List<DiffRow> rows;
  final EditorLineMetrics metrics;
  final EditorScrollState scroll;
  final SemiDiffTheme theme;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: scroll,
      builder: (BuildContext context, Widget? child) {
        return CustomPaint(
          key: const ValueKey<String>('diff-overview-ruler'),
          painter: DiffOverviewPainter(
            rows: rows,
            metrics: metrics,
            scrollTop: scroll.scrollTop,
            theme: theme,
            background: background,
            foreground: foreground,
          ),
        );
      },
    );
  }
}

class DiffOverviewPainter extends CustomPainter {
  DiffOverviewPainter({
    required this.rows,
    required this.metrics,
    required this.scrollTop,
    required this.theme,
    required this.background,
    required this.foreground,
  });

  final List<DiffRow> rows;
  final EditorLineMetrics metrics;
  final double scrollTop;
  final SemiDiffTheme theme;
  final Color background;
  final Color foreground;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint();
    paint.color = background;
    canvas.drawRect(Offset.zero & size, paint);

    if (rows.isEmpty || size.height <= 0) return;

    final double contentHeight = rows.length * metrics.lineHeight;
    final double scale = size.height / contentHeight;
    final double markerHeight = (metrics.lineHeight * scale).clamp(
      1.0,
      size.height,
    );

    final double half = size.width / 2;
    for (int i = 0; i < rows.length; i++) {
      final DiffRowKind kind = rows[i].kind;
      if (kind == DiffRowKind.collapsed || kind == DiffRowKind.unchanged) {
        continue;
      }
      final double top = i * metrics.lineHeight * scale;
      if (kind == DiffRowKind.inserted || kind == DiffRowKind.modified) {
        paint.color = theme.overviewInserted;
        canvas.drawRect(
          Rect.fromLTWH(half, top, size.width - half, markerHeight),
          paint,
        );
      }
      if (kind == DiffRowKind.deleted || kind == DiffRowKind.modified) {
        paint.color = theme.overviewRemoved;
        canvas.drawRect(Rect.fromLTWH(0, top, half, markerHeight), paint);
      }
    }

    // Viewport slider. Only meaningful when the content overflows.
    if (contentHeight > size.height) {
      final double sliderTop = scrollTop * scale;
      final double sliderHeight = (size.height * size.height / contentHeight)
          .clamp(8.0, size.height);
      paint.color = foreground.withValues(alpha: 0.12);
      canvas.drawRect(
        Rect.fromLTWH(0, sliderTop, size.width, sliderHeight),
        paint,
      );
      paint
        ..color = foreground.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRect(
        Rect.fromLTWH(0.5, sliderTop + 0.5, size.width - 1, sliderHeight - 1),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(DiffOverviewPainter oldDelegate) =>
      oldDelegate.scrollTop != scrollTop ||
      !identical(oldDelegate.rows, rows) ||
      oldDelegate.theme != theme ||
      oldDelegate.background != background ||
      oldDelegate.foreground != foreground;
}
