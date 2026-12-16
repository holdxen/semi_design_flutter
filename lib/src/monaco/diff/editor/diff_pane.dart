// One side of the diff editor: line-number/marker gutter + the code viewer.
//
// The pane reuses `MonacoEditorView` (the same renderer as `SemiCodeView`); the
// only diff-specific part is the gutter, which numbers **model** lines while the
// document being rendered uses **display** rows (spacers + collapsed rows included).
//
// Stacking order inside a pane (bottom to top):
//
//   content (gutter + text)
//     → unchanged-region bands
//     → scrollbars
//
// Monaco places the collapsed-region overlay inside the editor and the editor's
// scrollbars above it, so the thumb is never hidden by a band. The pane keeps that
// order instead of drawing one band spanning both panes at the diff-editor level.

import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerSignalEvent;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey, SystemMouseCursors;
import 'package:flutter/widgets.dart';

import '../../textbuffer/document.dart';
import 'diff_view_model.dart';
import '../../editor_view/editor_decoration.dart';
import '../../editor_view/layers/background_layer.dart' show EditorLayerColors;
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/editor_scrollbar.dart';
import '../../editor_view/monaco_editor_view.dart';
import '../../editor_view/syntax_highlighter.dart';
import 'diff_theme.dart';

/// Matches Monaco's line-decorations margin: the `+` / `-` sign column.
const double diffSignColumnWidth = 14;

class DiffPane extends StatefulWidget {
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
    required this.collapsedBands,
    required this.onExpand,
    required this.isOriginal,
    this.unified = false,
    this.sideLabel,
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
  final List<DiffCollapsedBand> collapsedBands;
  final ValueChanged<int> onExpand;
  final bool isOriginal;

  /// Inline / unified pane: markers come from the row kind (deleted/inserted)
  /// instead of which side the pane represents.
  final bool unified;

  /// Key suffix for tests ('original' / 'modified' / 'unified'); defaults from
  /// [isOriginal].
  final String? sideLabel;

  final SemiDiffTheme theme;
  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;
  final SyntaxHighlighter? highlighter;

  @override
  State<DiffPane> createState() => _DiffPaneState();
}

class _DiffPaneState extends State<DiffPane> {
  void _handlePointerSignal(PointerSignalEvent event) {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    registerWheelScroll(
      event,
      widget.scroll,
      shiftPressed: shift,
      stepX: 0,
      stepY: 60,
    );
  }

  @override
  Widget build(BuildContext context) {
    final DiffPane pane = widget;
    final String side =
        pane.sideLabel ?? (pane.isOriginal ? 'original' : 'modified');

    return Focus(
      // Not a traversal target itself: the `MonacoEditorView` focus node inside
      // is. `hasFocus` includes descendants, so this fires when the caret enters
      // or leaves the pane and the layer stack can hide/show the caret.
      canRequestFocus: false,
      onFocusChange: (_) => setState(() {}),
      child: Listener(
        // Catches the wheel over the scrollbars and the bands, which absorb the
        // hit test before the content's own listener below them.
        onPointerSignal: _handlePointerSignal,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (pane.showLineNumbers)
                    SizedBox(
                      width: pane.gutterWidth,
                      child: ListenableBuilder(
                        listenable: pane.scroll,
                        builder: (BuildContext context, Widget? child) {
                          return CustomPaint(
                            key: ValueKey<String>('diff-gutter-$side'),
                            painter: DiffGutterPainter(
                              metrics: pane.metrics,
                              scrollTop: pane.scroll.scrollTop,
                              rows: pane.rows,
                              lineNumbers: pane.lineNumbers,
                              isOriginal: pane.isOriginal,
                              unified: pane.unified,
                              theme: pane.theme,
                              textStyle: pane.textStyle,
                              padding: 10,
                            ),
                          );
                        },
                      ),
                    ),
                  Expanded(
                    child: MonacoEditorView(
                      document: pane.document,
                      metrics: pane.metrics,
                      textStyle: pane.textStyle,
                      colors: pane.colors,
                      scrollState: pane.scroll,
                      showCurrentLine: false,
                      showIndentGuides: pane.showIndentGuides,
                      // The pane owns the scrollbars so they can sit above the
                      // unchanged-region bands.
                      showScrollbars: false,
                      // Input-like: a focused pane draws the same vertical caret
                      // an editable text field uses, and clicks/drags move the
                      // selection.
                      focusable: true,
                      showCaretWhenUnfocused: false,
                      highlighter: pane.highlighter,
                      decorations: pane.decorations,
                      onCaretMoved: (_) => setState(() {}),
                      onSelectionChanged: (_) => setState(() {}),
                      // Width is measured post-frame; rebuild so the pane's
                      // horizontal scrollbar appears as soon as the content
                      // becomes wider than the viewport.
                      onContentWidthChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ),
            // Unchanged-region bands, below the scrollbars.
            Positioned.fill(
              child: ListenableBuilder(
                listenable: pane.scroll,
                builder: (BuildContext context, Widget? child) {
                  final double scrollTop = pane.scroll.scrollTop;
                  return LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      return Stack(
                        children: <Widget>[
                          for (final DiffCollapsedBand band
                              in pane.collapsedBands)
                            _buildBand(band, scrollTop, side, c.maxHeight),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            if (pane.showScrollbars)
              Positioned.fill(
                // Clip the bars to the pane even if a stale metric would put a
                // thumb past the bottom edge, and build them from a
                // `LayoutBuilder` so the content has already applied the current
                // `contentHeight/viewportHeight` (the editor applies its metrics
                // during layout, after the build phase).
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      return ListenableBuilder(
                        listenable: pane.scroll,
                        builder: (BuildContext context, Widget? child) {
                          return _PaneScrollbars(
                            scroll: pane.scroll,
                            colors: pane.colors,
                            gutterWidth: pane.gutterWidth,
                            side: side,
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBand(
    DiffCollapsedBand band,
    double scrollTop,
    String side,
    double viewportHeight,
  ) {
    final double top =
        band.displayRowIndex * widget.metrics.lineHeight - scrollTop;
    if (top + widget.metrics.lineHeight < 0 || top > viewportHeight) {
      return const SizedBox.shrink();
    }

    final double labelFontSize = math.max(10, widget.metrics.fontSize - 1);
    final TextStyle labelStyle = widget.textStyle.copyWith(
      color: widget.theme.unchangedRegionForeground,
      fontSize: labelFontSize,
    );

    return Positioned(
      left: 0,
      right: 0,
      top: top,
      height: widget.metrics.lineHeight,
      // The band is a click target ("N unchanged lines" + chevron): hovering
      // it shows the pointing-hand cursor instead of the text cursor the
      // editor surface sets for the rest of the pane.
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onExpand(band.expandId),
          child: Container(
            key: ValueKey<String>('diff-unchanged-band-$side'),
            decoration: BoxDecoration(
              color: widget.theme.unchangedRegionBackground,
              border: Border.symmetric(
                horizontal: BorderSide(color: widget.theme.border),
              ),
            ),
            alignment: Alignment.center,
            // Monaco centres the label in the editor's *content* area: the margin
            // column is reserved for the fold control. Without the left inset the
            // label would drift left by half a gutter.
            child: Padding(
              padding: EdgeInsets.only(
                left: widget.showLineNumbers ? widget.gutterWidth : 0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Text(
                    '${band.hiddenLineCount} unchanged lines',
                    style: labelStyle,
                  ),
                  const SizedBox(width: 6),
                  // A painted chevron in a square the same height as the label is
                  // geometrically centred; the text glyph "⌄" sat on a different
                  // baseline and looked a couple of pixels high.
                  SizedBox(
                    width: labelFontSize,
                    height: labelFontSize,
                    child: CustomPaint(
                      key: ValueKey<String>('diff-unchanged-chevron-$side'),
                      painter: _ChevronPainter(
                        widget.theme.unchangedRegionForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Vertical + horizontal scrollbars for one pane.
///
/// Mirrors `MonacoEditorView`'s internal wrapping (track-less thumbs, 10px thick,
/// tied to the shared `EditorScrollState`) but is layered above the diff bands.
class _PaneScrollbars extends StatelessWidget {
  const _PaneScrollbars({
    required this.scroll,
    required this.colors,
    required this.gutterWidth,
    required this.side,
  });

  static const double thickness = 10;

  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double gutterWidth;
  final String side;

  @override
  Widget build(BuildContext context) {
    final bool showVertical = scroll.canScrollVertically;
    final bool showHorizontal = scroll.canScrollHorizontally;
    final Color thumb = colors.foreground.withValues(alpha: 0.32);
    final Color thumbHover = colors.foreground.withValues(alpha: 0.62);

    return Stack(
      children: <Widget>[
        if (showVertical)
          Positioned(
            top: 0,
            // Vertical always spans the full height; when both bars are shown
            // the horizontal one yields its right end to it (see below), so the
            // bottom-right corner belongs to the vertical bar.
            bottom: 0,
            right: 0,
            width: thickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-vertical-scrollbar-$side'),
              axis: Axis.vertical,
              scrollOffset: scroll.scrollTop,
              maxScrollOffset: scroll.maxScrollTop,
              thumbFraction: scroll.contentHeight <= 0
                  ? 1
                  : scroll.viewportHeight / scroll.contentHeight,
              visible: true,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
              onScrollTo: (double target) =>
                  scroll.setScrollPosition(top: target),
            ),
          ),
        if (showHorizontal)
          Positioned(
            left: gutterWidth,
            right: showVertical ? thickness : 0,
            bottom: 0,
            height: thickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-horizontal-scrollbar-$side'),
              axis: Axis.horizontal,
              scrollOffset: scroll.scrollLeft,
              maxScrollOffset: scroll.maxScrollLeft,
              thumbFraction: scroll.contentWidth <= 0
                  ? 1
                  : scroll.viewportWidth / scroll.contentWidth,
              visible: true,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
              onScrollTo: (double target) =>
                  scroll.setScrollPosition(left: target),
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
    this.unified = false,
    required this.theme,
    required this.textStyle,
    required this.padding,
  });

  final EditorLineMetrics metrics;
  final double scrollTop;
  final List<DiffRow> rows;
  final List<int> lineNumbers;
  final bool isOriginal;

  /// Inline / unified pane: markers come from the row kind (deleted/inserted)
  /// instead of which side the pane represents.
  final bool unified;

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

      final bool removed = unified
          ? diffRow.kind == DiffRowKind.deleted
          : isOriginal &&
                (diffRow.kind == DiffRowKind.deleted ||
                    diffRow.kind == DiffRowKind.modified);
      final bool inserted = unified
          ? diffRow.kind == DiffRowKind.inserted
          : !isOriginal &&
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
      oldDelegate.unified != unified ||
      oldDelegate.theme != theme ||
      oldDelegate.metrics != metrics ||
      oldDelegate.textStyle != textStyle;

  @override
  bool shouldRebuildSemantics(DiffGutterPainter oldDelegate) => false;
}

/// A down chevron centred in its box, used by the unchanged-region band.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path path = Path()
      ..moveTo(size.width * 0.2, size.height * 0.38)
      ..lineTo(size.width * 0.5, size.height * 0.62)
      ..lineTo(size.width * 0.8, size.height * 0.38);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => oldDelegate.color != color;
}
