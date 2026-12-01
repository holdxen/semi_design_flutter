// One side of the diff editor: line-number/marker gutter + the code viewer.
//
// The pane reuses `MonacoEditorView` (the same renderer as `SemiCodeView`); the
// only diff-specific part is the gutter, which numbers **model** lines while the
// document being rendered uses **display** rows (spacers + collapsed rows included).

import 'package:flutter/widgets.dart';

import '../../textbuffer/document.dart';
import 'diff_view_model.dart';
import '../../editor_view/editor_decoration.dart';
import '../../editor_view/layers/background_layer.dart' show EditorLayerColors;
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/monaco_editor_view.dart';
import '../../editor_view/syntax_highlighter.dart';
import 'diff_theme.dart';

/// Matches Monaco's line-decorations margin: the `+` / `-` sign column.
const double diffSignColumnWidth = 14;

class DiffPane extends StatelessWidget {
  const DiffPane({
    super.key,
    required this.document,
    required this.metrics,
    required this.textStyle,
    required this.colors,
    required this.scroll,
    required this.gutterWidth,
    required this.decorations,
    required this.lineNumbers,
    required this.rows,
    required this.isOriginal,
    required this.theme,
    required this.showLineNumbers,
    required this.showIndentGuides,
    required this.showScrollbars,
    this.highlighter,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final EditorLayerColors colors;
  final EditorScrollState scroll;
  final double gutterWidth;
  final List<EditorDecoration> decorations;
  final List<int> lineNumbers;
  final List<DiffRow> rows;
  final bool isOriginal;
  final SemiDiffTheme theme;
  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;
  final SyntaxHighlighter? highlighter;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (showLineNumbers)
          SizedBox(
            width: gutterWidth,
            child: ListenableBuilder(
              listenable: scroll,
              builder: (BuildContext context, Widget? child) {
                return CustomPaint(
                  key: ValueKey<String>(
                    isOriginal
                        ? 'diff-gutter-original'
                        : 'diff-gutter-modified',
                  ),
                  painter: DiffGutterPainter(
                    metrics: metrics,
                    scrollTop: scroll.scrollTop,
                    rows: rows,
                    lineNumbers: lineNumbers,
                    isOriginal: isOriginal,
                    theme: theme,
                    textStyle: textStyle,
                    padding: 10,
                  ),
                );
              },
            ),
          ),
        Expanded(
          child: MonacoEditorView(
            document: document,
            metrics: metrics,
            textStyle: textStyle,
            colors: colors,
            scrollState: scroll,
            showCurrentLine: false,
            showIndentGuides: showIndentGuides,
            showScrollbars: showScrollbars,
            focusable: false,
            showCaretWhenUnfocused: false,
            highlighter: highlighter,
            decorations: decorations,
          ),
        ),
      ],
    );
  }
}

/// Draws line numbers plus the added/removed marker for one pane.
class DiffGutterPainter extends CustomPainter {
  DiffGutterPainter({
    required this.metrics,
    required this.scrollTop,
    required this.rows,
    required this.lineNumbers,
    required this.isOriginal,
    required this.theme,
    required this.textStyle,
    required this.padding,
  });

  final EditorLineMetrics metrics;
  final double scrollTop;
  final List<DiffRow> rows;
  final List<int> lineNumbers;
  final bool isOriginal;
  final SemiDiffTheme theme;
  final TextStyle textStyle;
  final double padding;

  @override
  void paint(Canvas canvas, Size size) {
    if (rows.isEmpty) return;

    final ({int startLineNumber, int endLineNumber}) range = metrics
        .visibleRowRange(
          scrollTop: scrollTop,
          viewportHeight: size.height,
          totalLines: rows.length,
        );

    final TextStyle numberStyle = textStyle.copyWith(
      color: textStyle.color?.withValues(alpha: 0.55),
      fontSize: metrics.fontSize,
    );
    final TextStyle signStyle = textStyle.copyWith(
      color: textStyle.color?.withValues(alpha: 0.7),
      fontSize: metrics.fontSize - 1,
    );
    final Paint marker = Paint();

    for (int row = range.startLineNumber; row <= range.endLineNumber; row++) {
      final DiffRow diffRow = rows[row - 1];
      if (diffRow.kind == DiffRowKind.collapsed) continue;

      final bool removed =
          isOriginal &&
          (diffRow.kind == DiffRowKind.deleted ||
              diffRow.kind == DiffRowKind.modified);
      final bool inserted =
          !isOriginal &&
          (diffRow.kind == DiffRowKind.inserted ||
              diffRow.kind == DiffRowKind.modified);

      final double top = metrics.rowTop(row) - scrollTop;

      if (removed || inserted) {
        marker.color = removed ? theme.gutterRemoved : theme.gutterInserted;
        canvas.drawRect(
          Rect.fromLTWH(0, top, size.width, metrics.lineHeight),
          marker,
        );
      }

      final int lineNumber = lineNumbers[row - 1];
      if (lineNumber > 0) {
        final TextPainter painter = TextPainter(
          text: TextSpan(text: '$lineNumber', style: numberStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        painter.paint(
          canvas,
          Offset(
            size.width - diffSignColumnWidth - padding - painter.width,
            top + (metrics.lineHeight - painter.height) / 2,
          ),
        );
        painter.dispose();
      }

      if (removed || inserted) {
        final TextPainter painter = TextPainter(
          text: TextSpan(text: removed ? '−' : '+', style: signStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        painter.paint(
          canvas,
          Offset(
            size.width -
                diffSignColumnWidth +
                (diffSignColumnWidth - painter.width) / 2,
            top + (metrics.lineHeight - painter.height) / 2,
          ),
        );
        painter.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(DiffGutterPainter oldDelegate) =>
      oldDelegate.scrollTop != scrollTop ||
      !identical(oldDelegate.rows, rows) ||
      !identical(oldDelegate.lineNumbers, lineNumbers) ||
      oldDelegate.theme != theme ||
      oldDelegate.metrics != metrics ||
      oldDelegate.textStyle != textStyle;

  @override
  bool shouldRebuildSemantics(DiffGutterPainter oldDelegate) => false;
}
