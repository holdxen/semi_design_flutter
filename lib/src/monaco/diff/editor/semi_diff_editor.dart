// A read-only, side-by-side diff editor.
//
// Layout:
//
//   original pane | divider | modified pane | overview ruler
//
// Both panes render the same number of **display rows** (spacers fill the side
// that has no line for a pairing), and share one [EditorScrollState], so scrolling
// either pane keeps the corresponding lines aligned.
//
// Diff decorations use [EditorContentDecorationsLayer]:
//   * whole-line red/green strips (`line-insert` / `line-delete`);
//   * character-range strips for `innerChanges` (`char-insert` / `char-delete`);
//   * diagonal fill for alignment spacers.
//
// 1:1 reference: `DiffEditorWidget` + `DiffEditorViewModel` in
// `src/vs/editor/browser/widget/diffEditor/`.

import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/widgets.dart';

import '../../textbuffer/document.dart';
import 'diff_overview_ruler.dart';
import 'diff_pane.dart';
import 'diff_theme.dart';
import 'diff_view_model.dart';
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/lib_text_metrics.dart';
import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;
import '../../editor_view/syntax_highlighter.dart';

/// A side-by-side diff editor.
class SemiDiffEditor extends StatefulWidget {
  const SemiDiffEditor({
    super.key,
    required this.originalText,
    required this.modifiedText,
    this.languageId = 'plaintext',
    this.fontSize = 13,
    this.lineHeight,
    this.fontFamily,
    this.theme = SemiCodeTheme.vs,
    this.diffTheme,
    this.ignoreTrimWhitespace = true,
    this.maxComputationTimeMs = 5000,
    this.hideUnchangedRegions = false,
    this.contextLineCount = 3,
    this.minimumLineCount = 3,
    this.showLineNumbers = true,
    this.showIndentGuides = true,
    this.showScrollbars = true,
    this.showOverviewRuler = true,
    this.scrollState,
    this.originalHighlighter,
    this.modifiedHighlighter,
    this.semanticLabel,
  });

  final String originalText;
  final String modifiedText;
  final String languageId;
  final double fontSize;
  final double? lineHeight;
  final String? fontFamily;
  final SemiCodeTheme theme;

  /// Diff-specific colours; defaults to [SemiDiffTheme.of].
  final SemiDiffTheme? diffTheme;

  final bool ignoreTrimWhitespace;
  final int maxComputationTimeMs;

  /// 1:1: `diffEditor.hideUnchangedRegions.enabled` (Monaco default `false`).
  final bool hideUnchangedRegions;
  final int contextLineCount;
  final int minimumLineCount;

  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;
  final bool showOverviewRuler;

  final EditorScrollState? scrollState;
  final SyntaxHighlighter? originalHighlighter;
  final SyntaxHighlighter? modifiedHighlighter;
  final String? semanticLabel;

  @override
  State<SemiDiffEditor> createState() => _SemiDiffEditorState();
}

class _SemiDiffEditorState extends State<SemiDiffEditor> {
  static const String _defaultMonospaceFamily = 'monospace';
  static const List<String> _defaultMonospaceFallback = <String>[
    'Menlo',
    'Consolas',
    'Courier New',
    'monospace',
  ];
  static const double _lineNumberPadding = 10;
  static const double _minGutterWidth = 40;
  static const double _overviewWidth = 12;

  Document? _originalDocument;
  Document? _modifiedDocument;
  late EditorLineMetrics _metrics;
  late TextStyle _textStyle;
  late DiffModel _model;
  late DiffRender _render;

  final Set<int> _expanded = <int>{};

  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  SemiDiffTheme get _diffTheme =>
      widget.diffTheme ?? SemiDiffTheme.of(widget.theme);

  @override
  void initState() {
    super.initState();
    _scroll; // create the fallback before the first build
    _measure();
    _rebuild();
  }

  @override
  void didUpdateWidget(SemiDiffEditor oldWidget) {
    super.didUpdateWidget(oldWidget);

    final bool textChanged =
        oldWidget.originalText != widget.originalText ||
        oldWidget.modifiedText != widget.modifiedText;
    final bool algorithmChanged =
        oldWidget.ignoreTrimWhitespace != widget.ignoreTrimWhitespace ||
        oldWidget.maxComputationTimeMs != widget.maxComputationTimeMs;
    final bool styleChanged =
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.lineHeight != widget.lineHeight ||
        oldWidget.fontFamily != widget.fontFamily;
    final bool collapseChanged =
        oldWidget.hideUnchangedRegions != widget.hideUnchangedRegions ||
        oldWidget.contextLineCount != widget.contextLineCount ||
        oldWidget.minimumLineCount != widget.minimumLineCount;
    final bool themeChanged =
        oldWidget.theme != widget.theme ||
        oldWidget.diffTheme != widget.diffTheme;

    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      _ownedScroll?.dispose();
      _ownedScroll = null;
      _scroll;
    }

    if (textChanged || algorithmChanged) {
      if (styleChanged) _measure();
      _rebuild();
    } else if (styleChanged || themeChanged) {
      if (styleChanged || themeChanged) _measure();
      if (themeChanged || collapseChanged) {
        if (collapseChanged) _expanded.clear();
        _applyRender();
      }
    } else if (collapseChanged || themeChanged) {
      if (collapseChanged) _expanded.clear();
      _applyRender();
    }
  }

  @override
  void dispose() {
    _originalDocument?.dispose();
    _modifiedDocument?.dispose();
    _ownedScroll?.dispose();
    super.dispose();
  }

  void _measure() {
    final String family = widget.fontFamily ?? _defaultMonospaceFamily;
    final List<String>? fallback = widget.fontFamily == null
        ? _defaultMonospaceFallback
        : null;

    _textStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: widget.fontSize,
      height: 1.0,
      color: widget.theme.colors.foreground,
    );

    _metrics = EditorLineMetrics.resolve(
      fontSize: widget.fontSize,
      lineHeight: widget.lineHeight,
      measuredCharWidth: measureCharWidth(
        fontSize: widget.fontSize,
        fontFamily: family,
        fontFamilyFallback: fallback,
      ),
    );
  }

  void _rebuild() {
    _model = DiffModel.compute(
      originalLines: _toLines(widget.originalText),
      modifiedLines: _toLines(widget.modifiedText),
      ignoreTrimWhitespace: widget.ignoreTrimWhitespace,
      maxComputationTimeMs: widget.maxComputationTimeMs,
    );
    _expanded.clear();
    _applyRender();
  }

  void _applyRender() {
    _render = _model.render(
      theme: _diffTheme,
      hideUnchangedRegions: widget.hideUnchangedRegions,
      contextLineCount: widget.contextLineCount,
      minimumLineCount: widget.minimumLineCount,
      expanded: _expanded,
    );

    _originalDocument?.dispose();
    _modifiedDocument?.dispose();
    _originalDocument = Document.create(_render.originalText.join('\n'));
    _modifiedDocument = Document.create(_render.modifiedText.join('\n'));
  }

  /// 1:1: the model normalises every line ending to `\n`.
  static List<String> _toLines(String text) =>
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

  double _gutterWidth() {
    final int lines = math.max(
      _model.originalSource.length,
      _model.modifiedSource.length,
    );
    final int digits = math.max(1, lines.toString().length);
    final double perDigit = measureDigitWidth(
      fontSize: widget.fontSize,
      fontFamily: widget.fontFamily ?? _defaultMonospaceFamily,
      fontFamilyFallback: widget.fontFamily == null
          ? _defaultMonospaceFallback
          : null,
    );
    final double width =
        digits * perDigit + _lineNumberPadding * 2 + diffSignColumnWidth;
    return math.max(width, _minGutterWidth);
  }

  void _expand(int id) {
    setState(() {
      _expanded.add(id);
      _applyRender();
    });
  }

  @override
  Widget build(BuildContext context) {
    final Document? original = _originalDocument;
    final Document? modified = _modifiedDocument;
    if (original == null || modified == null) {
      return const SizedBox.shrink();
    }

    final SemiDiffTheme diffTheme = _diffTheme;
    final double gutterWidth = _gutterWidth();
    final double rulerWidth = widget.showOverviewRuler ? _overviewWidth : 0;

    return Semantics(
      label:
          widget.semanticLabel ??
          'Diff, ${widget.languageId}, '
              '${_model.originalSource.length} lines to '
              '${_model.modifiedSource.length} lines',
      child: MouseRegion(
        // The whole diff surface behaves like a text input: the I-beam cursor,
        // including over the gutters and the unchanged-region band. The panes'
        // own `MouseRegion` already uses the same cursor; this makes the
        // non-text parts match instead of falling back to the arrow.
        cursor: SystemMouseCursors.text,
        child: ColoredBox(
          color: widget.theme.colors.background,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              return Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: DiffPane(
                            document: original,
                            metrics: _metrics,
                            textStyle: _textStyle,
                            colors: widget.theme.colors,
                            scroll: _scroll,
                            gutterWidth: gutterWidth,
                            decorations: _render.originalDecorations,
                            lineNumbers: _render.originalLineNumbers,
                            rows: _render.rows,
                            isOriginal: true,
                            theme: diffTheme,
                            showLineNumbers: widget.showLineNumbers,
                            showIndentGuides: widget.showIndentGuides,
                            showScrollbars: widget.showScrollbars,
                            highlighter: widget.originalHighlighter,
                          ),
                        ),
                        Container(width: 1, color: diffTheme.border),
                        Expanded(
                          child: DiffPane(
                            document: modified,
                            metrics: _metrics,
                            textStyle: _textStyle,
                            colors: widget.theme.colors,
                            scroll: _scroll,
                            gutterWidth: gutterWidth,
                            decorations: _render.modifiedDecorations,
                            lineNumbers: _render.modifiedLineNumbers,
                            rows: _render.rows,
                            isOriginal: false,
                            theme: diffTheme,
                            showLineNumbers: widget.showLineNumbers,
                            showIndentGuides: widget.showIndentGuides,
                            showScrollbars: widget.showScrollbars,
                            highlighter: widget.modifiedHighlighter,
                          ),
                        ),
                        if (rulerWidth > 0)
                          SizedBox(
                            width: rulerWidth,
                            child: DiffOverviewRuler(
                              rows: _render.rows,
                              metrics: _metrics,
                              scroll: _scroll,
                              theme: diffTheme,
                              background: widget.theme.colors.background,
                              foreground: widget.theme.colors.foreground,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: _scroll,
                      builder: (BuildContext context, Widget? child) {
                        final double scrollTop = _scroll.scrollTop;
                        final double contentWidth = math.max(
                          0,
                          constraints.maxWidth - rulerWidth - 1,
                        );
                        final double paneWidth = contentWidth / 2;
                        return Stack(
                          children: <Widget>[
                            for (final DiffCollapsedBand band
                                in _render.collapsedBands) ...<Widget>[
                              _buildBand(
                                band,
                                diffTheme,
                                scrollTop,
                                constraints.maxHeight,
                                left: 0,
                                width: paneWidth,
                                gutterWidth: gutterWidth,
                                side: 'original',
                              ),
                              _buildBand(
                                band,
                                diffTheme,
                                scrollTop,
                                constraints.maxHeight,
                                left: paneWidth + 1,
                                width: paneWidth,
                                gutterWidth: gutterWidth,
                                side: 'modified',
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBand(
    DiffCollapsedBand band,
    SemiDiffTheme diffTheme,
    double scrollTop,
    double viewportHeight, {
    required double left,
    required double width,
    required double gutterWidth,
    required String side,
  }) {
    final double top = band.displayRowIndex * _metrics.lineHeight - scrollTop;
    if (top + _metrics.lineHeight < 0 || top > viewportHeight) {
      return const SizedBox.shrink();
    }

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: _metrics.lineHeight,
      child: Listener(
        onPointerSignal: (PointerSignalEvent event) {
          if (event is PointerScrollEvent) {
            _scroll.scrollBy(dy: event.scrollDelta.dy);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _expand(band.expandId),
          child: Container(
            key: ValueKey<String>('diff-unchanged-band-$side'),
            decoration: BoxDecoration(
              color: diffTheme.unchangedRegionBackground,
              border: Border.symmetric(
                horizontal: BorderSide(color: diffTheme.border),
              ),
            ),
            alignment: Alignment.center,
            // Monaco centres the label in the editor's *content* area: the
            // margin column is reserved for the fold control. Without the left
            // inset the label would drift left by half a gutter.
            child: Padding(
              padding: EdgeInsets.only(left: gutterWidth),
              child: Builder(
                builder: (BuildContext context) {
                  final double labelFontSize = math.max(
                    10,
                    _metrics.fontSize - 1,
                  );
                  final TextStyle labelStyle = _textStyle.copyWith(
                    color: diffTheme.unchangedRegionForeground,
                    fontSize: labelFontSize,
                  );
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        '${band.hiddenLineCount} unchanged lines',
                        style: labelStyle,
                      ),
                      const SizedBox(width: 6),
                      // The old implementation used the text glyph "⌄". Its
                      // baseline differs from the label's, so the arrow sat a
                      // couple of pixels high. A painted chevron in a square the
                      // same height as the label is geometrically centred instead.
                      SizedBox(
                        width: labelFontSize,
                        height: labelFontSize,
                        child: CustomPaint(
                          key: ValueKey<String>('diff-unchanged-chevron-$side'),
                          painter: _ChevronPainter(
                            diffTheme.unchangedRegionForeground,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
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
