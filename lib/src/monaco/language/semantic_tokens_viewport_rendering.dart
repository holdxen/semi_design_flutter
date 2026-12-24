// Viewport (range) semantic-token rendering state.
//
// 1:1 reference: VS Code `bfbf12b35b9`
//   `src/vs/editor/contrib/semanticTokens/browser/viewportSemanticTokens.ts`
//   (`ViewportSemanticTokensContribution`):
//
//     _tokenizeViewportNow():
//       if (!editor.hasModel()) return;
//       if (model.tokenization.hasCompleteSemanticTokens()) return;      // (1)
//       if (!isSemanticColoringEnabled(...)) { clear; return; }          // (2)
//       if (!hasDocumentRangeSemanticTokensProvider(...)) { clear; return; } // (3)
//       visibleRanges.forEach(range => _requestRange(model, range));
//
//     _requestRange(model, range):
//       requestVersionId = model.getVersionId();
//       getDocumentRangeSemanticTokens(...).then(r => {
//         if (!r || !r.tokens || model.isDisposed() ||
//             model.getVersionId() !== requestVersionId) return;         // (4)
//         model.tokenization.setPartialSemanticTokens(range,
//             toMultilineTokens2(r.tokens, styling, languageId));        // (5)
//       });
//
// and its scheduling: a 100ms `RunOnceScheduler` re-armed by scroll, model
// change, model language change, content change, provider `onDidChange`, theme
// change and the `editor.semanticHighlighting` setting change, cancelling every
// outstanding request first.
//
// The port keeps (1)–(5) and the cancellation, but injects the two collaborators
// instead of a services registry: a `requestRangeTokens` callback (the host wires
// `DocumentRangeSemanticTokensService.provideTokens`) and a
// `hasCompleteSemanticTokens` probe (the host wires the document-wide
// `SemanticTokenRendering`), so this file stays free of controller imports and is
// unit-testable without a widget.
//
// Per-provider styling: upstream (5) resolves the styling from the provider of
// *each* result (`getStyling(provider)` -> `provider.getLegend()`). The port's
// `DocumentRangeSemanticTokensService` stamps the winning provider's legend on
// its tokens, and `_setPartialTokens` restyles with that legend
// (`SemanticTokenStyling.withLegend`), so several providers with different
// legends can win different visible ranges.
//
// Visible ranges: `_tokenizeViewportNow` requests
// `getVisibleRangesPlusViewportAboveBelow()` — the completely-visible band
// plus `max(20, round(height / lineHeight))` view lines above and below,
// clamped and split around hidden areas. The helper of that name below
// implements it; the driver uses the callback supplied as
// `visibleRangesPlusViewportAboveBelow` when present, falling back to the older
// `visibleRanges` callback (the widget's one-row-overscan ranges).
import 'dart:async';
import 'dart:math' as math;

import '../editor_view/syntax_highlighter.dart' show SyntaxSpan;
import '../editor_view/text_model.dart' show TextModel;
import '../editor_view/view_layout.dart' show ViewLayout;
import '../editor_view/view_model.dart' show ViewModel;
import '../textbuffer/document.dart' show Document;
import '../textbuffer/range.dart';
import 'language_features.dart' show CancellationToken, CancellationTokenSource;
import 'semantic_token_merge.dart';
import 'semantic_token_styling.dart';
import 'semantic_tokens.dart';
import 'semantic_tokens_rendering.dart'
    show
        SemanticTokenLineTokens,
        SemanticTokensScheduler,
        SemanticTokensSchedulerFactory,
        TimerSemanticTokensScheduler,
        kSemanticTokensViewportDelay;

/// The per-line semantic tokens a viewport request produced, exposed so a host
/// can merge them over the grammar spans of the visible rows.
class SemanticTokensViewportRendering {
  SemanticTokensViewportRendering({
    required this.model,
    required this.languageId,
    required this.styling,
    required this.requestRangeTokens,
    this.visibleRanges,
    this.visibleRangesPlusViewportAboveBelow,
    this.isEnabled = true,
    this.hasProvider = _alwaysTrue,
    this.hasCompleteSemanticTokens = _alwaysFalse,
    this.delay = kSemanticTokensViewportDelay,
    this.onDidChange,
    this.schedulerFactory,
  }) {
    _scheduler = (schedulerFactory ?? TimerSemanticTokensScheduler.new)(
      () => refresh(),
    );
  }

  static bool _alwaysTrue() => true;
  static bool _alwaysFalse() => false;

  /// The model whose visible rows are being painted.
  final TextModel model;
  final String languageId;

  /// Theme-derived styling (`getStyling(provider)` upstream).
  final SemanticTokenStyling styling;

  /// Requests the range tokens — upstream
  /// `getDocumentRangeSemanticTokens(provider, model, range, token)`.
  final Future<SemanticTokens?> Function(Range range, CancellationToken token)?
  requestRangeTokens;

  /// The visible model ranges, including the viewport above/below
  /// (`getVisibleRangesPlusViewportAboveBelow`).
  ///
  /// This is the older host callback (the widget's `visibleRanges` getter,
  /// which expands the viewport by its one-row overscan). When
  /// [visibleRangesPlusViewportAboveBelow] is supplied it takes precedence.
  final List<Range> Function()? visibleRanges;

  /// 1:1: `this._editor.getVisibleRangesPlusViewportAboveBelow()` — the
  /// completely-visible band expanded by `Math.max(20,
  /// Math.round(height / lineHeight))` view lines above and below and split
  /// around hidden areas. See [getVisibleRangesPlusViewportAboveBelow].
  ///
  /// Takes precedence over [visibleRanges]. Passing this callback (built with
  /// [getVisibleRangesPlusViewportAboveBelow]) from `SemiCodeEditor` is the
  /// remaining host wiring; until then the widget's one-row-overscan ranges
  /// are used.
  final List<Range> Function()? visibleRangesPlusViewportAboveBelow;

  /// `isSemanticColoringEnabled(model, themeService, configurationService)`.
  final bool isEnabled;

  /// `hasDocumentRangeSemanticTokensProvider(registry, model)`.
  final bool Function() hasProvider;

  /// `model.tokenization.hasCompleteSemanticTokens()` — when the document-wide
  /// provider already produced complete tokens, range requests are pointless.
  final bool Function() hasCompleteSemanticTokens;

  /// Upstream's 100ms viewport scheduler delay.
  final Duration delay;

  /// Called when the partial tokens changed so the host can repaint.
  final void Function()? onDidChange;

  /// Builds the debounce scheduler; null uses [TimerSemanticTokensScheduler].
  final SemanticTokensSchedulerFactory? schedulerFactory;

  late final SemanticTokensScheduler _scheduler;

  /// 1:1: `_outstandingRequests`.
  final List<CancellationTokenSource> _outstandingRequests =
      <CancellationTokenSource>[];

  /// Per-line tokens, 1-based (upstream `SparseTokensStore`'s partial pieces).
  final Map<int, SemanticTokenLineTokens> _lineTokens =
      <int, SemanticTokenLineTokens>{};

  /// Per-provider stylings derived from [styling]'s theme rules
  /// (`SemanticTokensStylingService.getStyling(provider)` upstream caches one
  /// styling per provider; the port's styling is legend-bound, so the key is
  /// the answering provider's legend attached to the result).
  final Map<SemanticTokensLegend, SemanticTokenStyling> _providerStylings =
      <SemanticTokensLegend, SemanticTokenStyling>{};

  /// Diagnostics collected while turning range results into line tokens.
  final SemanticTokenDiagnostics diagnostics = SemanticTokenDiagnostics();

  /// Whether a scheduler run is pending.
  bool get isScheduled => _scheduler.isScheduled;

  /// 1:1: `hasSomeSemanticTokens()`.
  bool get hasSomeSemanticTokens => _lineTokens.isNotEmpty;

  /// Per-line tokens, 1-based.
  Map<int, SemanticTokenLineTokens> get lineTokens => _lineTokens;

  /// The tokens of one 1-based line, or an empty list.
  List<SemanticTokenLineSpan> lineTokensFor(int lineNumber) =>
      _lineTokens[lineNumber]?.spans ?? const <SemanticTokenLineSpan>[];

  /// Merges this line's partial semantic tokens over [grammarSpans].
  List<SyntaxSpan> mergeIntoLine(
    int lineNumber,
    String lineText,
    List<SyntaxSpan> grammarSpans,
  ) {
    final List<SemanticTokenLineSpan> semantic = lineTokensFor(lineNumber);
    if (semantic.isEmpty) return grammarSpans;
    return mergeSemanticTokens(grammarSpans, semantic, lineText);
  }

  /// 1:1: `_tokenizeViewport.schedule(delay)`.
  void schedule([Duration? delay]) => _scheduler.schedule(delay ?? this.delay);

  /// 1:1: `_tokenizeViewportNow()`.
  Future<void> refresh() async {
    // (1) the document-wide provider already covers the model.
    if (hasCompleteSemanticTokens()) return;
    // (2) colouring disabled: drop whatever partial tokens exist.
    if (!isEnabled) {
      if (hasSomeSemanticTokens) _clearTokens();
      return;
    }
    // (3) no range provider: same.
    if (!hasProvider()) {
      if (hasSomeSemanticTokens) _clearTokens();
      return;
    }
    final Future<SemanticTokens?> Function(Range, CancellationToken)? request =
        requestRangeTokens;
    if (request == null) return;
    final List<Range> Function()? rangesForViewport =
        visibleRangesPlusViewportAboveBelow ?? visibleRanges;
    if (rangesForViewport == null) return;
    // 1:1: `_cancelAll()` at the top of every scheduling trigger; a run starts
    // from a clean slate.
    _cancelAll();
    final List<Range> ranges = rangesForViewport();
    final List<Future<void>> pending = <Future<void>>[
      for (final Range range in ranges) _requestRange(range, request),
    ];
    await Future.wait(pending);
  }

  /// 1:1: `_requestRange(model, range)`.
  Future<void> _requestRange(
    Range range,
    Future<SemanticTokens?> Function(Range, CancellationToken) request,
  ) async {
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _outstandingRequests.add(tokenSource);
    final int requestVersionId = model.getVersionId();
    SemanticTokens? tokens;
    try {
      tokens = await request(range, tokenSource.token);
    } catch (_) {
      // `getDocumentRangeSemanticTokens` already isolates provider errors; a
      // remaining throw means the request is not usable.
      tokens = null;
    }
    _outstandingRequests.remove(tokenSource);
    if (tokenSource.isCancelled) return;
    // (4) no result, or the model moved on while the request was in flight.
    if (tokens == null || model.getVersionId() != requestVersionId) return;
    // (5) `setPartialSemanticTokens(range, ...)`: only the requested lines are
    // replaced, so tokens from an earlier visible range survive.
    _setPartialTokens(range, tokens);
  }

  /// 1:1: `SparseTokensStore.setPartial(range, pieces)`, narrowed to "replace
  /// the tokens of every line the range covers".
  void _setPartialTokens(Range range, SemanticTokens tokens) {
    // 1:1: `_requestRange`: `const styling =
    // this._semanticTokensStylingService.getStyling(provider);` — the styling
    // of the provider that answered *this* result, resolved from its legend
    // (`result.provider.getLegend()`), not from the driver's initial legend.
    final SemanticTokenStyling effectiveStyling = _stylingFor(tokens);
    final List<SemanticTokenLine> lines = toSemanticTokenLines(
      tokens,
      effectiveStyling,
      languageId,
      diagnostics: diagnostics,
    );
    final int firstLine = range.startLineNumber;
    final int lastLine = range.endLineNumber;
    for (int line = firstLine; line <= lastLine; line++) {
      _lineTokens.remove(line);
    }
    for (final SemanticTokenLine line in lines) {
      if (line.lineNumber < firstLine || line.lineNumber > lastLine) continue;
      _lineTokens[line.lineNumber] = SemanticTokenLineTokens(
        lineNumber: line.lineNumber,
        spans: line.spans,
      );
    }
    onDidChange?.call();
  }

  /// The provider styling for [tokens]: [styling] re-bound to the legend of
  /// the provider that produced the result. Results without an attached
  /// legend (custom callbacks constructing tokens directly) keep [styling].
  SemanticTokenStyling _stylingFor(SemanticTokens tokens) {
    final SemanticTokensLegend? legend = tokens.legend;
    if (legend == null) return styling;
    return _providerStylings.putIfAbsent(
      legend,
      () => styling.withLegend(legend),
    );
  }

  void _clearTokens() {
    if (_lineTokens.isEmpty) return;
    _lineTokens.clear();
    onDidChange?.call();
  }

  /// 1:1: `setSemanticTokens(null, false)` — explicit clear (used when the
  /// document-wide provider takes over or colouring is switched off).
  void clear() => _clearTokens();

  /// 1:1: `_cancelAll()` as triggered by the model/content/language/provider
  /// events of `ViewportSemanticTokensContribution` — cancels the requests
  /// still in flight while keeping the partial tokens already applied, then
  /// the caller re-arms the scheduler.
  void cancelOutstandingRequests() => _cancelAll();

  /// 1:1: `_cancelAll()`.
  void _cancelAll() {
    for (final CancellationTokenSource request in _outstandingRequests) {
      request.cancel();
    }
    _outstandingRequests.clear();
  }

  /// 1:1: `dispose()` — cancels the scheduler and every outstanding request.
  void dispose() {
    _scheduler.cancel();
    _cancelAll();
    _lineTokens.clear();
    _providerStylings.clear();
  }
}

/// 1:1: `ViewModel.getVisibleRangesPlusViewportAboveBelow()`
/// (`viewModelImpl.ts:635-647`), the range list upstream's
/// `ViewportSemanticTokensContribution._tokenizeViewportNow` requests.
///
/// * `linesAround = Math.max(20, Math.round(layoutInfo.height / lineHeight))`
///   view lines above and below the completely-visible band;
/// * the completely-visible band is `getLinesViewportData()`'s
///   `completelyVisibleStartLineNumber` / `completelyVisibleEndLineNumber`:
///   the visible lines, trimmed by one at each edge when that edge line is
///   only partially inside the viewport (with upstream's "only when start <
///   end" guard);
/// * the resulting view-line span is clamped to the view line count and
///   converted to model ranges with hidden areas removed
///   (`_toModelVisibleRanges`): every gap in the view-line-to-model-line
///   mapping (a collapsed fold, a hidden zone) starts a new range, exactly
///   like the hidden-areas subtraction upstream.
///
/// Port note: like `SemiCodeEditorState.visibleRanges` this builds full-line
/// model ranges (`startColumn` 1, `endColumn` = line max column). Upstream's
/// converted range keeps the view line's min/max column; the viewport driver
/// only consumes the line span, so the two are equivalent there.
List<Range> getVisibleRangesPlusViewportAboveBelow({
  required ViewLayout layout,
  required ViewModel viewModel,
  required Document document,
}) {
  final int viewLineCount = viewModel.getLineCount();
  final int linesAround = math.max(
    20,
    (layout.viewportHeight / layout.lineHeight).round(),
  );
  // `partialData.completelyVisibleStartLineNumber/EndLineNumber` of
  // `viewLayout.getLinesViewportData()`.
  int startLine = layout.firstVisibleLine;
  int endLine = layout.lastVisibleLine;
  if (startLine < endLine) {
    if (layout.lineTop(startLine) < layout.viewportTop) startLine++;
  }
  if (startLine < endLine) {
    if (layout.lineBottom(endLine) > layout.viewportBottom) endLine--;
  }
  final int startViewLine = math.max(1, startLine - linesAround);
  final int endViewLine = math.min(viewLineCount, endLine + linesAround);
  final int modelLineCount = document.getLineCount();
  final List<Range> ranges = <Range>[];
  int? runStart;
  int? runEnd;
  for (int viewLine = startViewLine; viewLine <= endViewLine; viewLine++) {
    final int modelLine = viewModel.getModelLineNumber(viewLine);
    if (modelLine < 1 || modelLine > modelLineCount) continue;
    if (runStart == null) {
      runStart = modelLine;
      runEnd = modelLine;
    } else if (modelLine == runEnd! + 1) {
      runEnd = modelLine;
    } else {
      final int runStartLine = runStart;
      final int runEndLine = runEnd;
      ranges.add(
        Range(
          runStartLine,
          1,
          runEndLine,
          document.getLineMaxColumn(runEndLine),
        ),
      );
      runStart = modelLine;
      runEnd = modelLine;
    }
  }
  if (runStart != null) {
    final int runStartLine = runStart;
    final int runEndLine = runEnd!;
    ranges.add(
      Range(
        runStartLine,
        1,
        runEndLine,
        document.getLineMaxColumn(runEndLine),
      ),
    );
  }
  return ranges;
}
