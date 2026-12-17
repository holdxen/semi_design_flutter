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
// Collapsed unchanged regions (when `hideUnchangedRegions` is on) are bands
// whose top/bottom strips reveal lines from the top/bottom of the hidden run
// while the middle stays collapsed (`DiffCollapseReveal`, mirroring upstream
// `UnchangedRegion.showMoreAbove` / `showMoreBelow`); tapping the band itself
// unfolds the whole run.
//
// 1:1 reference: `DiffEditorWidget` + `DiffEditorViewModel` in
// `src/vs/editor/browser/widget/diffEditor/`.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../controller/monaco_editor_controller.dart';
import '../../language/document_symbol.dart';
import '../../language/language_features.dart';
import '../../textbuffer/document.dart';
import 'diff_breadcrumbs.dart';
import 'diff_overview_ruler.dart';
import 'diff_pane.dart';
import 'diff_theme.dart';
import 'diff_view_model.dart';
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/lib_text_metrics.dart';
import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;
import '../../editor_view/syntax_highlighter.dart';

export 'diff_breadcrumbs.dart';
export 'diff_breadcrumb_icons.dart';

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
    this.revealLineCount = 20,
    this.showLineNumbers = true,
    this.showIndentGuides = true,
    this.showScrollbars = true,
    this.showOverviewRuler = true,
    this.renderSideBySide = true,
    this.scrollState,
    this.originalHighlighter,
    this.modifiedHighlighter,
    this.semanticLabel,
    this.breadcrumbsSource,
    this.symbolProvider,
    this.symbolService,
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

  /// How many lines one top/bottom band interaction reveals.
  ///
  /// 1:1: `diffEditor.hideUnchangedRegions.revealLineCount` (Monaco default
  /// `20`). Clicking the top strip of a collapsed band reveals this many lines
  /// from the top of the hidden run, the bottom strip from the bottom, while
  /// the remaining middle stays collapsed (`UnchangedRegion.showMoreAbove` /
  /// `showMoreBelow`). Clicking the band itself still unfolds the whole run.
  final int revealLineCount;

  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;
  final bool showOverviewRuler;

  /// 1:1: `diffEditor.renderSideBySide` (default `true`).
  ///
  /// `false` renders the inline / unified single-column variant.
  final bool renderSideBySide;

  final EditorScrollState? scrollState;
  final SyntaxHighlighter? originalHighlighter;
  final SyntaxHighlighter? modifiedHighlighter;
  final String? semanticLabel;

  /// Optional breadcrumb source for collapsed unchanged regions.
  ///
  /// When `null`, [symbolProvider] / [symbolService] are consulted; when those
  /// are also `null`, the bands show their "N unchanged lines" label only.
  final DiffEditorBreadcrumbsSource? breadcrumbsSource;

  /// Optional document-symbol provider for the modified document. The provider
  /// receives a normalized copy of [modifiedText] and its symbols feed the
  /// hidden-region breadcrumbs.
  final DocumentSymbolProvider? symbolProvider;

  /// Optional document-symbol service for the modified document. Takes
  /// precedence over [symbolProvider] when both are given.
  final DocumentSymbolService? symbolService;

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
  Document? _unifiedDocument;
  late EditorLineMetrics _metrics;
  late TextStyle _textStyle;
  late DiffModel _model;
  DiffRender? _sideRender;
  UnifiedDiffRender? _unifiedRender;

  final Set<int> _expanded = <int>{};

  /// Partial reveal state (top/bottom rows shown) per collapsed run, keyed by
  /// [DiffCollapsedBand.expandId]. A run fully revealed moves to [_expanded].
  final Map<int, DiffCollapseReveal> _revealed = <int, DiffCollapseReveal>{};

  /// Symbol-derived breadcrumbs loaded from [SemiDiffEditor.symbolProvider] /
  /// [SemiDiffEditor.symbolService]. Replaced asynchronously; `null` until the
  /// symbols arrive (or forever when no provider is configured).
  DiffEditorBreadcrumbsSource? _loadedBreadcrumbs;
  int _breadcrumbRequest = 0;
  CancellationTokenSource? _breadcrumbToken;
  MonacoEditorController? _symbolController;

  DiffEditorBreadcrumbsSource? get _breadcrumbs =>
      widget.breadcrumbsSource ?? _loadedBreadcrumbs;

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
    _resolveBreadcrumbs();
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
    final bool modeChanged =
        oldWidget.renderSideBySide != widget.renderSideBySide;
    final bool breadcrumbInputChanged =
        oldWidget.symbolProvider != widget.symbolProvider ||
        oldWidget.symbolService != widget.symbolService ||
        oldWidget.modifiedText != widget.modifiedText ||
        oldWidget.languageId != widget.languageId;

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
      if (themeChanged || collapseChanged || modeChanged) {
        if (collapseChanged || modeChanged) _clearCollapseState();
        _applyRender();
      }
    } else if (collapseChanged || themeChanged || modeChanged) {
      if (collapseChanged || modeChanged) _clearCollapseState();
      _applyRender();
    }

    if (breadcrumbInputChanged) _resolveBreadcrumbs();
  }

  @override
  void dispose() {
    _originalDocument?.dispose();
    _modifiedDocument?.dispose();
    _unifiedDocument?.dispose();
    _ownedScroll?.dispose();
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    _symbolController?.dispose();
    _symbolController = null;
    _loadedBreadcrumbs?.dispose();
    _loadedBreadcrumbs = null;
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
    _clearCollapseState();
    _applyRender();
  }

  void _clearCollapseState() {
    _expanded.clear();
    _revealed.clear();
  }

  void _applyRender() {
    _originalDocument?.dispose();
    _modifiedDocument?.dispose();
    _unifiedDocument?.dispose();
    _originalDocument = null;
    _modifiedDocument = null;
    _unifiedDocument = null;

    if (widget.renderSideBySide) {
      final DiffRender render = _model.render(
        theme: _diffTheme,
        hideUnchangedRegions: widget.hideUnchangedRegions,
        contextLineCount: widget.contextLineCount,
        minimumLineCount: widget.minimumLineCount,
        expanded: _expanded,
        revealed: _revealed,
      );
      _sideRender = render;
      _unifiedRender = null;
      _originalDocument = Document.create(render.originalText.join('\n'));
      _modifiedDocument = Document.create(render.modifiedText.join('\n'));
    } else {
      final UnifiedDiffRender render = _model.renderUnified(
        theme: _diffTheme,
        hideUnchangedRegions: widget.hideUnchangedRegions,
        contextLineCount: widget.contextLineCount,
        minimumLineCount: widget.minimumLineCount,
        expanded: _expanded,
        revealed: _revealed,
      );
      _unifiedRender = render;
      _sideRender = null;
      _unifiedDocument = Document.create(render.text.join('\n'));
    }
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
      _revealed.remove(id);
      _applyRender();
    });
  }

  /// 1:1-ish with `UnchangedRegion.showMoreAbove` / `showMoreBelow`: reveal up
  /// to [SemiDiffEditor.revealLineCount] more lines at the top or bottom of the
  /// hidden run while keeping the middle (and its band) collapsed. Once the
  /// remaining hidden count is consumed the run is fully expanded and the band
  /// disappears.
  void _revealMore(DiffCollapsedBand band, {required bool above}) {
    final int step = widget.revealLineCount;
    if (step <= 0 || band.hiddenLineCount <= 0) return;
    int revealed = 0;
    setState(() {
      final int remaining = band.hiddenLineCount;
      final int count = math.min(step, remaining);
      revealed = count;
      if (count >= remaining) {
        _expanded.add(band.expandId);
        _revealed.remove(band.expandId);
      } else {
        final DiffCollapseReveal current =
            _revealed[band.expandId] ?? DiffCollapseReveal.none;
        _revealed[band.expandId] = above
            ? current.copyWith(top: current.top + count)
            : current.copyWith(bottom: current.bottom + count);
      }
      _applyRender();
    });
    if (!above && revealed > 0) {
      // 1:1-ish with `_runWithLowerScrollAnchor`: rows inserted below the band
      // shift the rest of the document down, so move the shared scroll offset
      // down by the same amount to keep the content below the region steady.
      // Both panes share the offset, so their alignment is unaffected. Run
      // after layout so the new content height is already reflected.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scroll.setScrollPosition(
          top: _scroll.scrollTop + revealed * _metrics.lineHeight,
        );
      });
    }
  }

  String _normalizedModifiedText() => _toLines(widget.modifiedText).join('\n');

  /// Loads breadcrumbs for the modified document from the configured symbol
  /// provider/service. The visible source stays `null` until symbols arrive,
  /// matching upstream's `_currentModel` being `undefined` before the outline
  /// resolves.
  void _resolveBreadcrumbs() {
    final DocumentSymbolProvider? provider = widget.symbolProvider;
    final DocumentSymbolService? service = widget.symbolService;
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    final int request = ++_breadcrumbRequest;
    if (provider == null && service == null) {
      _loadedBreadcrumbs = null;
      _symbolController?.dispose();
      _symbolController = null;
      return;
    }
    _loadedBreadcrumbs = null;
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _breadcrumbToken = tokenSource;
    final Future<DiffEditorBreadcrumbsSource?> future;
    if (service != null) {
      final MonacoEditorController controller = _symbolController ??=
          MonacoEditorController(languageId: widget.languageId);
      controller
        ..languageId = widget.languageId
        ..value = _normalizedModifiedText();
      future = loadDiffBreadcrumbsFromService(
        service: service,
        controller: controller,
        token: tokenSource.token,
      );
    } else {
      final Document symbolsDocument = Document.create(
        _normalizedModifiedText(),
      );
      future = loadDiffBreadcrumbsFromProvider(
        provider: provider!,
        document: symbolsDocument,
        token: tokenSource.token,
      ).whenComplete(symbolsDocument.dispose);
    }
    future
        .then<void>((DiffEditorBreadcrumbsSource? source) {
          if (!mounted ||
              request != _breadcrumbRequest ||
              tokenSource.isCancelled) {
            source?.dispose();
            return;
          }
          setState(() => _loadedBreadcrumbs = source);
        })
        .catchError((Object _) {
          if (!mounted ||
              request != _breadcrumbRequest ||
              tokenSource.isCancelled) {
            return;
          }
          setState(() => _loadedBreadcrumbs = null);
        });
  }

  /// 1:1 with upstream breadcrumb reveal: clicking a breadcrumb calls
  /// `ensureModifiedLineIsVisible(line, RevealPreference.FromBottom)`, which
  /// runs `UnchangedRegion.showModifiedLine` and therefore reveals just enough
  /// hidden rows from the bottom of the region to show the target line.
  ///
  /// The breadcrumb item is in modified coordinates (the outline is always the
  /// modified one). `k` is the item's offset inside the *currently hidden*
  /// modified range; rows `k..hiddenCount-1` become visible, the rows before
  /// `k` stay collapsed and the band stays visible until the whole window is
  /// consumed. The original pane maps the same row offset to its paired
  /// original range, so both panes keep the same hidden row count.
  void _revealBreadcrumb(
    DiffCollapsedBand band,
    DiffBreadcrumbItem item, {
    required bool originalPane,
  }) {
    final LineRange? modifiedHidden = band.hiddenModifiedRange;
    if (modifiedHidden == null || band.hiddenLineCount <= 0) return;
    final int hiddenCount = band.hiddenLineCount;
    final int k = (item.startLineNumber - modifiedHidden.startLineNumber).clamp(
      0,
      hiddenCount - 1,
    );
    final int baseCount =
        band.revealedTop + hiddenCount + band.revealedBottom;
    final int top = band.revealedTop;
    final int bottom = band.revealedBottom + (hiddenCount - k);
    setState(() {
      if (top + bottom >= baseCount) {
        _expanded.add(band.expandId);
        _revealed.remove(band.expandId);
      } else {
        _revealed[band.expandId] = DiffCollapseReveal(
          top: top,
          bottom: bottom,
        );
      }
      _applyRender();
    });
    final LineRange? originalHidden = band.hiddenOriginalRange;
    final int targetOriginalLine =
        originalHidden != null && originalHidden.length == modifiedHidden.length
        ? originalHidden.startLineNumber + k
        : modifiedHidden.startLineNumber + k;
    final List<DiffRow> rows = widget.renderSideBySide
        ? (_sideRender?.rows ?? const <DiffRow>[])
        : (_unifiedRender?.rows ?? const <DiffRow>[]);
    int targetRow = -1;
    for (int i = 0; i < rows.length; i++) {
      final bool matches = originalPane && widget.renderSideBySide
          ? rows[i].originalLine == targetOriginalLine
          : rows[i].modifiedLine == item.startLineNumber;
      if (matches) {
        targetRow = i;
        break;
      }
    }
    if (targetRow < 0) return;
    final int displayLine = targetRow + 1;
    // Reveal after layout so scroll metrics reflect the new content height;
    // otherwise the clamp uses the pre-reveal maximum.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scroll.revealLineMinimal(displayLine, _metrics);
    });
  }

  @override
  Widget build(BuildContext context) {
    final SemiDiffTheme diffTheme = _diffTheme;
    final double gutterWidth = _gutterWidth();
    final double rulerWidth = widget.showOverviewRuler ? _overviewWidth : 0;

    final Widget body;
    if (widget.renderSideBySide) {
      final DiffRender? render = _sideRender;
      final Document? original = _originalDocument;
      final Document? modified = _modifiedDocument;
      if (render == null || original == null || modified == null) {
        return const SizedBox.shrink();
      }
      body = Row(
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
              decorations: render.originalDecorations,
              lineNumbers: render.originalLineNumbers,
              rows: render.rows,
              collapsedBands: render.collapsedBands,
              onExpand: _expand,
              onRevealAbove: (DiffCollapsedBand band) =>
                  _revealMore(band, above: true),
              onRevealBelow: (DiffCollapsedBand band) =>
                  _revealMore(band, above: false),
              breadcrumbsSource: _breadcrumbs,
              onBreadcrumbTap: (DiffCollapsedBand band, DiffBreadcrumbItem item) =>
                  _revealBreadcrumb(band, item, originalPane: true),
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
              decorations: render.modifiedDecorations,
              lineNumbers: render.modifiedLineNumbers,
              rows: render.rows,
              collapsedBands: render.collapsedBands,
              onExpand: _expand,
              onRevealAbove: (DiffCollapsedBand band) =>
                  _revealMore(band, above: true),
              onRevealBelow: (DiffCollapsedBand band) =>
                  _revealMore(band, above: false),
              breadcrumbsSource: _breadcrumbs,
              onBreadcrumbTap: (DiffCollapsedBand band, DiffBreadcrumbItem item) =>
                  _revealBreadcrumb(band, item, originalPane: false),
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
                rows: render.rows,
                metrics: _metrics,
                scroll: _scroll,
                theme: diffTheme,
                background: widget.theme.colors.background,
                foreground: widget.theme.colors.foreground,
              ),
            ),
        ],
      );
    } else {
      final UnifiedDiffRender? render = _unifiedRender;
      final Document? document = _unifiedDocument;
      if (render == null || document == null) {
        return const SizedBox.shrink();
      }
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: DiffPane(
              document: document,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: widget.theme.colors,
              scroll: _scroll,
              gutterWidth: gutterWidth,
              decorations: render.decorations,
              lineNumbers: render.lineNumbers,
              rows: render.rows,
              collapsedBands: render.collapsedBands,
              onExpand: _expand,
              onRevealAbove: (DiffCollapsedBand band) =>
                  _revealMore(band, above: true),
              onRevealBelow: (DiffCollapsedBand band) =>
                  _revealMore(band, above: false),
              breadcrumbsSource: _breadcrumbs,
              onBreadcrumbTap: (DiffCollapsedBand band, DiffBreadcrumbItem item) =>
                  _revealBreadcrumb(band, item, originalPane: false),
              isOriginal: true,
              unified: true,
              sideLabel: 'unified',
              theme: diffTheme,
              showLineNumbers: widget.showLineNumbers,
              showIndentGuides: widget.showIndentGuides,
              showScrollbars: widget.showScrollbars,
              highlighter:
                  widget.modifiedHighlighter ?? widget.originalHighlighter,
            ),
          ),
          if (rulerWidth > 0)
            SizedBox(
              width: rulerWidth,
              child: DiffOverviewRuler(
                rows: render.rows,
                metrics: _metrics,
                scroll: _scroll,
                theme: diffTheme,
                background: widget.theme.colors.background,
                foreground: widget.theme.colors.foreground,
              ),
            ),
        ],
      );
    }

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
          // Last-resort clip: a scroll thumb must never paint outside the
          // diff editor's box, whatever the surrounding layout does.
          child: ClipRect(child: body),
        ),
      ),
    );
  }
}
