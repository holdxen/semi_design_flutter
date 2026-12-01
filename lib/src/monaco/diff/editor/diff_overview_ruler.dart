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
        // `LayoutBuilder` defers the painter until the panes have laid out and
        // applied the current content/viewport metrics; building it directly
        // would read the previous frame's values.
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return CustomPaint(
              key: const ValueKey<String>('diff-overview-ruler'),
              size: constraints.biggest,
              painter: DiffOverviewPainter(
                rows: rows,
                metrics: metrics,
                scrollTop: scroll.scrollTop,
                contentHeight: scroll.contentHeight,
                viewportHeight: scroll.viewportHeight,
                theme: theme,
                background: background,
                foreground: foreground,
              ),
            );
          },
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
    required this.contentHeight,
    required this.viewportHeight,
    required this.theme,
    required this.background,
    required this.foreground,
  });

  final List<DiffRow> rows;
  final EditorLineMetrics metrics;
  final double scrollTop;

  /// Total content height **as the scroll model sees it** (it includes the
  /// `scrollBeyondLastLine` padding). Using `rows * lineHeight` here made the
  /// slider taller than the track at the bottom of the document.
  final double contentHeight;

  /// Visible height of the editor.
  final double viewportHeight;

  final SemiDiffTheme theme;
  final Color background;
  final Color foreground;

  /// The slider rectangle for the current scroll position.
  ///
  /// Exposed for tests: at the maximum scroll offset its bottom edge must equal
  /// the ruler's bottom (`size.height`), never exceed it.
  static Rect sliderRect({
    required Size size,
    required double contentHeight,
    required double viewportHeight,
    required double scrollTop,
  }) {
    if (contentHeight <= 0) return Rect.zero;
    final double scale = size.height / contentHeight;
    final double top = (scrollTop * scale).clamp(0.0, size.height);
    final double height = (viewportHeight * scale).clamp(
      8.0,
      size.height - top,
    );
    return Rect.fromLTWH(0, top, size.width, height);
  }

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
      oldDelegate.contentHeight != contentHeight ||
      oldDelegate.viewportHeight != viewportHeight ||
      !identical(oldDelegate.rows, rows) ||
      oldDelegate.theme != theme ||
      oldDelegate.background != background ||
      oldDelegate.foreground != foreground;
}
