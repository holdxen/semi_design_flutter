// Basic editable side-by-side diff (M11 WP11.1 first slice).
//
// Two external controllers are edited independently; a diff is recomputed on
// value changes and changed model lines are tinted. This intentionally does not
// yet implement spacer rows, accept/reject hunks or hide-unchanged regions — the
// read-only SemiDiffEditor remains the full-featured comparison view.
//
// Hide-unchanged / breadcrumb semantics:
//   * Both panes query the *modified* outline using the region's *modified*
//     hidden range, like upstream `CollapsedCodeOverlayWidget`; the original
//     pane pairs its run with the modified run in the same change gap.
//   * Folds remain independent per pane (clicking a breadcrumb only unfolds
//     that pane), which differs from upstream's shared `UnchangedRegion`.
//   * Partial top/bottom reveal (`showMoreAbove` / `showMoreBelow`) is
//     implemented in the read-only `SemiDiffEditor` (`DiffModel` +
//     `DiffCollapseReveal`). EditableDiff folds through `SemiCodeEditor`'s
//     single-range `FoldingRegion`, and its two independent folds can already
//     hide different ranges; splitting them further would make the shared
//     modified hidden range ill-defined, so a click here always unfolds the
//     whole fold.
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyEvent, LogicalKeyboardKey;

import '../range_mapping.dart' show DetailedLineRangeMapping;

import '../../controller/editor_options.dart';
import '../../controller/monaco_editor_controller.dart';
import '../../editor_view/editor_decoration.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/semi_code_editor.dart';
import '../../editor_view/monaco_content_widget.dart';
import '../../editor_view/semi_code_view.dart' show SemiCodeTheme;
import '../../editor_view/view_zones.dart';
import '../../language/document_symbol.dart';
import '../../language/language_features.dart';
import '../../textbuffer/folding_model.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'diff_theme.dart';
import 'semi_diff_editor.dart';
import 'diff_view_model.dart';

export 'diff_breadcrumbs.dart';
export 'diff_breadcrumb_icons.dart';

class EditableDiffEditor extends StatefulWidget {
  const EditableDiffEditor({
    super.key,
    required this.originalController,
    required this.modifiedController,
    this.theme = SemiCodeTheme.vs,
    this.diffTheme,
    this.ignoreTrimWhitespace = true,
    this.maxComputationTimeMs = 5000,
    this.options,
    this.scrollState,
    this.hideUnchangedRegions = false,
    this.breadcrumbsSource,
    this.symbolProvider,
    this.symbolService,
  });

  final MonacoEditorController originalController;
  final MonacoEditorController modifiedController;
  final SemiCodeTheme theme;
  final SemiDiffTheme? diffTheme;
  final bool ignoreTrimWhitespace;
  final int maxComputationTimeMs;
  final MonacoEditorOptions? options;
  final EditorScrollState? scrollState;

  /// Collapse unchanged line runs in both panes (simplified hide-unchanged).
  final bool hideUnchangedRegions;

  /// Optional breadcrumb source for collapsed unchanged regions.
  final DiffEditorBreadcrumbsSource? breadcrumbsSource;

  /// Optional document-symbol provider for the modified controller's model.
  final DocumentSymbolProvider? symbolProvider;

  /// Optional document-symbol service for the modified controller. Takes
  /// precedence over [symbolProvider] when both are given.
  final DocumentSymbolService? symbolService;

  @override
  State<EditableDiffEditor> createState() => _EditableDiffEditorState();
}

class _EditableDiffEditorState extends State<EditableDiffEditor> {
  late EditorScrollState _scroll;
  bool _ownsScroll = false;
  String _lastOriginal = '';
  String _lastModified = '';
  List<EditorDecoration> _originalDecorations = const <EditorDecoration>[];
  List<EditorDecoration> _modifiedDecorations = const <EditorDecoration>[];
  List<DetailedLineRangeMapping> _changes = const <DetailedLineRangeMapping>[];
  int _hunkIndex = 0;
  late bool _hideUnchangedRegions;
  bool _alignedPreview = false;

  /// Fold starts the user expanded through a breadcrumb click, keyed by
  /// `<side>:<startLine>`. Cleared whenever the text or hide toggle changes.
  final Set<String> _expandedFoldKeys = <String>{};

  /// Breadcrumb source loaded from [EditableDiffEditor.symbolProvider] /
  /// [EditableDiffEditor.symbolService]; `null` until symbols arrive or when
  /// no provider is configured.
  DiffEditorBreadcrumbsSource? _loadedBreadcrumbs;
  int _breadcrumbRequest = 0;
  CancellationTokenSource? _breadcrumbToken;

  /// One-shot reveal targets set by a breadcrumb click and consumed by the
  /// next build; cleared by hunk navigation and text changes.
  int? _revealOriginalLine;
  int? _revealModifiedLine;

  /// Text last used to resolve breadcrumbs and reset fold/reveal state. Kept
  /// separate from [_lastOriginal] / [_lastModified] so a theme or option
  /// recompute (which does not change content) does not re-query the symbol
  /// provider or re-collapse a fold the user expanded.
  String _lastBreadcrumbOriginal = '\u0000';
  String _lastBreadcrumbModified = '\u0000';

  DiffEditorBreadcrumbsSource? get _breadcrumbs =>
      widget.breadcrumbsSource ?? _loadedBreadcrumbs;

  /// Per-pane view zones that keep the two sides aligned: a row where one side
  /// has no line is a spacer, materialised as a `diffSpacer` zone in the other
  /// pane instead of an empty line in a display document.
  final ViewZoneController _originalSpacerZones = ViewZoneController();
  final ViewZoneController _modifiedSpacerZones = ViewZoneController();

  @override
  void initState() {
    super.initState();
    _scroll = widget.scrollState ?? EditorScrollState();
    _ownsScroll = widget.scrollState == null;
    _hideUnchangedRegions = widget.hideUnchangedRegions;
    widget.originalController.addListener(_onControllerChanged);
    widget.modifiedController.addListener(_onControllerChanged);
    // Force the first recompute to run even when both documents are empty, so
    // the symbol provider is queried.
    _lastOriginal = '\u0000';
    _lastModified = '\u0000';
    _recompute();
  }

  @override
  void didUpdateWidget(EditableDiffEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.originalController, widget.originalController)) {
      oldWidget.originalController.removeListener(_onControllerChanged);
      widget.originalController.addListener(_onControllerChanged);
      _lastOriginal = '\u0000';
      _lastBreadcrumbOriginal = '\u0000';
    }
    if (!identical(oldWidget.modifiedController, widget.modifiedController)) {
      oldWidget.modifiedController.removeListener(_onControllerChanged);
      widget.modifiedController.addListener(_onControllerChanged);
      _lastModified = '\u0000';
      _lastBreadcrumbModified = '\u0000';
    }
    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      if (_ownsScroll) _scroll.dispose();
      _scroll = widget.scrollState ?? EditorScrollState();
      _ownsScroll = widget.scrollState == null;
    }
    if (oldWidget.hideUnchangedRegions != widget.hideUnchangedRegions) {
      _hideUnchangedRegions = widget.hideUnchangedRegions;
      _expandedFoldKeys.clear();
      _revealOriginalLine = null;
      _revealModifiedLine = null;
    }
    if (oldWidget.ignoreTrimWhitespace != widget.ignoreTrimWhitespace ||
        oldWidget.maxComputationTimeMs != widget.maxComputationTimeMs ||
        oldWidget.theme != widget.theme ||
        oldWidget.diffTheme != widget.diffTheme) {
      _lastOriginal = '';
      _lastModified = '';
    }
    final bool breadcrumbConfigChanged =
        oldWidget.symbolProvider != widget.symbolProvider ||
        oldWidget.symbolService != widget.symbolService;
    final bool willRecomputeText =
        widget.originalController.value != _lastOriginal ||
        widget.modifiedController.value != _lastModified;
    if (breadcrumbConfigChanged && !willRecomputeText) {
      _resolveBreadcrumbs();
    }
    _recompute();
  }

  @override
  void dispose() {
    widget.originalController.removeListener(_onControllerChanged);
    widget.modifiedController.removeListener(_onControllerChanged);
    if (_ownsScroll) _scroll.dispose();
    _originalSpacerZones.dispose();
    _modifiedSpacerZones.dispose();
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    _loadedBreadcrumbs?.dispose();
    _loadedBreadcrumbs = null;
    super.dispose();
  }

  void _onControllerChanged(MonacoEditorChange change) {
    _recompute();
  }

  List<String> _lines(String value) => value.split(RegExp(r'\r\n|\r|\n'));

  void _recompute() {
    final String original = widget.originalController.value;
    final String modified = widget.modifiedController.value;
    if (original == _lastOriginal && modified == _lastModified) return;
    _lastOriginal = original;
    _lastModified = modified;
    final bool contentChanged =
        original != _lastBreadcrumbOriginal ||
        modified != _lastBreadcrumbModified;
    if (contentChanged) {
      _lastBreadcrumbOriginal = original;
      _lastBreadcrumbModified = modified;
      _expandedFoldKeys.clear();
      _revealOriginalLine = null;
      _revealModifiedLine = null;
      _resolveBreadcrumbs();
    }
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    final DiffModel diff = DiffModel.compute(
      originalLines: _lines(original),
      modifiedLines: _lines(modified),
      ignoreTrimWhitespace: widget.ignoreTrimWhitespace,
      maxComputationTimeMs: widget.maxComputationTimeMs,
    );
    _changes = diff.changes;
    if (_hunkIndex >= _changes.length)
      _hunkIndex = _changes.isEmpty ? 0 : _changes.length - 1;
    final List<EditorDecoration> originalDecorations = <EditorDecoration>[];
    final List<EditorDecoration> modifiedDecorations = <EditorDecoration>[];
    for (final DiffRow row in diff.rows) {
      if (row.originalLine != null &&
          (row.kind == DiffRowKind.deleted ||
              row.kind == DiffRowKind.modified)) {
        originalDecorations.add(
          EditorDecoration.line(
            range: Range(row.originalLine!, 1, row.originalLine!, 1),
            color: diffTheme.removedLine,
          ),
        );
      }
      if (row.modifiedLine != null &&
          (row.kind == DiffRowKind.inserted ||
              row.kind == DiffRowKind.modified)) {
        modifiedDecorations.add(
          EditorDecoration.line(
            range: Range(row.modifiedLine!, 1, row.modifiedLine!, 1),
            color: diffTheme.insertedLine,
          ),
        );
      }
    }
    if (!mounted) return;
    // Align the two panes: a row that only exists on the other side becomes a
    // spacer view zone anchored after the last real model line before it
    // (`afterModelLine: 0` for a leading spacer run). Height is expressed in
    // default line heights so both panes use the same `editor.lineHeight`
    // baseline; `showInHiddenAreas` keeps the spacer even when a fold sits on
    // the anchor (diff spacers are `suppressMouseDown` in upstream, so
    // hitPolicy is `capture`).
    _originalSpacerZones.setZones(_spacerZones(diff, originalSide: true));
    _modifiedSpacerZones.setZones(_spacerZones(diff, originalSide: false));
    setState(() {
      _originalDecorations = originalDecorations;
      _modifiedDecorations = modifiedDecorations;
    });
  }

  /// View zones for the rows where [originalSide] has no line.
  ///
  /// Consecutive spacer rows collapse into one zone of `heightInLines`, so a
  /// 3-line insertion on the other side costs one zone, not three. Zones carry
  /// no builder: they only reserve vertical space (the diagonal fill comes from
  /// the unchanged spacer decoration path) and `capture` clicks so a click on a
  /// spacer cannot move the caret.
  List<ViewZoneSpec> _spacerZones(
    DiffModel diff, {
    required bool originalSide,
  }) {
    final List<ViewZoneSpec> zones = <ViewZoneSpec>[];
    int? anchor;
    int runLength = 0;
    int runStartRow = 0;

    void flush() {
      if (runLength == 0) return;
      zones.add(
        ViewZoneSpec(
          id: 'diffSpacer:${originalSide ? 'original' : 'modified'}:$runStartRow',
          afterModelLine: anchor ?? 0,
          heightInLines: runLength,
          showInHiddenAreas: true,
          kind: ViewZoneKind.diffSpacer,
          hitPolicy: ViewZoneHitPolicy.capture,
        ),
      );
      runLength = 0;
    }

    for (int row = 0; row < diff.rows.length; row++) {
      final DiffRow diffRow = diff.rows[row];
      final int? line = originalSide
          ? diffRow.originalLine
          : diffRow.modifiedLine;
      if (line == null) {
        if (runLength == 0) runStartRow = row;
        runLength++;
      } else {
        flush();
        anchor = line;
      }
    }
    flush();
    return zones;
  }

  List<String> _splitText(String value) => value.split(RegExp(r'\r\n|\r|\n'));

  String _joinText(String originalValue, List<String> lines) {
    final String eol = originalValue.contains('\r\n') ? '\r\n' : '\n';
    return lines.join(eol);
  }

  void _applyHunk({required bool fromOriginal}) {
    _applyChangeAt(_hunkIndex, fromOriginal: fromOriginal);
  }

  void _applyChangeAt(int index, {required bool fromOriginal}) {
    if (index < 0 || index >= _changes.length) return;
    final DetailedLineRangeMapping change = _changes[index];
    final MonacoEditorController source = fromOriginal
        ? widget.originalController
        : widget.modifiedController;
    final MonacoEditorController destination = fromOriginal
        ? widget.modifiedController
        : widget.originalController;
    final LineRange sourceRange = fromOriginal
        ? change.original
        : change.modified;
    final LineRange destinationRange = fromOriginal
        ? change.modified
        : change.original;
    final List<String> sourceLines = _splitText(source.value);
    final List<String> destinationLines = _splitText(destination.value);
    final List<String> replacement = sourceLines.sublist(
      (sourceRange.startLineNumber - 1).clamp(0, sourceLines.length),
      (sourceRange.endLineNumberExclusive - 1).clamp(0, sourceLines.length),
    );
    final int start = (destinationRange.startLineNumber - 1).clamp(
      0,
      destinationLines.length,
    );
    final int end = (destinationRange.endLineNumberExclusive - 1).clamp(
      0,
      destinationLines.length,
    );
    final List<String> next = <String>[
      ...destinationLines.take(start),
      ...replacement,
      ...destinationLines.skip(end),
    ];
    destination.value = _joinText(destination.value, next);
  }

  /// Loads symbols for the modified controller from the configured provider /
  /// service. The visible source stays `null` until symbols arrive.
  void _resolveBreadcrumbs() {
    final DocumentSymbolProvider? provider = widget.symbolProvider;
    final DocumentSymbolService? service = widget.symbolService;
    _breadcrumbToken?.cancel();
    _breadcrumbToken = null;
    final int request = ++_breadcrumbRequest;
    if (provider == null && service == null) {
      _loadedBreadcrumbs = null;
      return;
    }
    _loadedBreadcrumbs = null;
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _breadcrumbToken = tokenSource;
    final Future<DiffEditorBreadcrumbsSource?> future;
    if (service != null) {
      future = loadDiffBreadcrumbsFromService(
        service: service,
        controller: widget.modifiedController,
        token: tokenSource.token,
      );
    } else {
      future = loadDiffBreadcrumbsFromProvider(
        provider: provider!,
        document: widget.modifiedController.model,
        token: tokenSource.token,
      );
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

  String _foldKey({required bool originalSide, required int startLine}) =>
      '${originalSide ? 'original' : 'modified'}:$startLine';

  /// Hidden unchanged runs for one side, in model coordinates.
  ///
  /// EditableDiff keeps the first unchanged line visible as the fold anchor
  /// (`FoldingRegion(startLine: line, endLine: end)` hides `line + 1 .. end`),
  /// so the breadcrumb range is `[line + 1, end + 1)`.
  List<_HiddenUnchangedRegion> _hiddenUnchangedRegions({
    required bool originalSide,
  }) {
    if (!_hideUnchangedRegions) {
      return const <_HiddenUnchangedRegion>[];
    }
    final List<String> lines = _splitText(
      originalSide
          ? widget.originalController.value
          : widget.modifiedController.value,
    );
    final Set<int> changed = <int>{};
    for (final DetailedLineRangeMapping change in _changes) {
      final LineRange range = originalSide ? change.original : change.modified;
      if (range.startLineNumber == range.endLineNumberExclusive) {
        changed.add(range.startLineNumber.clamp(1, lines.length));
        continue;
      }
      for (
        int line = range.startLineNumber;
        line < range.endLineNumberExclusive;
        line++
      ) {
        changed.add(line);
      }
    }
    final List<_HiddenUnchangedRegion> regions = <_HiddenUnchangedRegion>[];
    int line = 1;
    while (line <= lines.length) {
      if (changed.contains(line)) {
        line++;
        continue;
      }
      int end = line;
      while (end + 1 <= lines.length && !changed.contains(end + 1)) {
        end++;
      }
      if (end > line) {
        // The gap between two changes is the region's stable identity: the
        // same unchanged run on the original and modified sides sits between
        // the same pair of changes, so both sides compute the same gap index.
        // EditableDiff's fold heuristic can create a run on one side only
        // (zero-length changes mark an anchor line as "changed"); pairing by
        // gap index keeps later runs matched instead of shifting by one.
        final int gapIndex = _gapIndexFor(line, originalSide: originalSide);
        regions.add(
          _HiddenUnchangedRegion(
            startLine: line,
            endLine: end,
            hiddenRange: LineRange(line + 1, end + 1),
            gapIndex: gapIndex,
          ),
        );
      }
      line = end + 1;
    }
    return regions;
  }

  /// Number of diff changes that end at or before [line] on [originalSide].
  ///
  /// This identifies the unchanged gap between two changes. It matches the
  /// region scan above: a full change `[k, e)` leaves its following run
  /// starting at `e`, while a zero-length change at `k` keeps line `k` marked
  /// as "changed" so the following run starts at `k + 1`.
  int _gapIndexFor(int line, {required bool originalSide}) {
    int gapIndex = 0;
    for (final DetailedLineRangeMapping change in _changes) {
      final LineRange range = originalSide ? change.original : change.modified;
      if (range.endLineNumberExclusive <= line) gapIndex++;
    }
    return gapIndex;
  }

  List<FoldingRegion> _collapsedRegions(
    List<_HiddenUnchangedRegion> regions, {
    required bool originalSide,
  }) {
    return <FoldingRegion>[
      for (final _HiddenUnchangedRegion region in regions)
        if (!_expandedFoldKeys.contains(
          _foldKey(originalSide: originalSide, startLine: region.startLine),
        ))
          FoldingRegion(
            startLine: region.startLine,
            endLine: region.endLine,
            isCollapsed: true,
          ),
    ];
  }

  /// Compact breadcrumb label for each collapsed unchanged run.
  ///
  /// `SemiCodeEditor` folds do not render an overlay band, so the trail is a
  /// content widget anchored at the start of the fold's first visible line. Only
  /// runs that actually produce breadcrumb items get a label.
  ///
  /// The symbols come from the modified outline, and **both** panes query the
  /// modified hidden range, as in upstream (`CollapsedCodeOverlayWidget` always
  /// calls `getHiddenModifiedRange` on `_modifiedOutlineSource`, even for the
  /// original pane). EditableDiff folds each side independently, so the
  /// original pane's paired modified run is found by gap index; when the
  /// original side has a fold that the modified side does not (the zero-length
  /// change heuristic can shorten one side below the fold threshold), there is
  /// no modified hidden range to query and the original trail is omitted rather
  /// than falling back to original coordinates.
  ///
  /// The "N unchanged lines" label still reports the rows hidden by *that*
  /// pane's fold (`region.hiddenRange.length`). Because the folds are
  /// independent, that count can differ from the paired modified range used for
  /// the query; the label describes what the pane visually hides.
  List<MonacoContentWidget> _buildBreadcrumbWidgets({
    required bool originalSide,
    required List<_HiddenUnchangedRegion> regions,
    required Map<int, _HiddenUnchangedRegion> modifiedRegionsByGap,
    required SemiDiffTheme diffTheme,
  }) {
    final DiffEditorBreadcrumbsSource? source = _breadcrumbs;
    if (source == null || regions.isEmpty) {
      return const <MonacoContentWidget>[];
    }
    final String side = originalSide ? 'original' : 'modified';
    final Document model = originalSide
        ? widget.originalController.model
        : widget.modifiedController.model;
    final int lineCount = model.getLineCount();
    final TextStyle labelStyle = TextStyle(
      color: widget.theme.colors.foreground.withValues(alpha: 0.85),
      fontSize: 11,
    );
    final List<MonacoContentWidget> result = <MonacoContentWidget>[];
    for (final _HiddenUnchangedRegion region in regions) {
      if (_expandedFoldKeys.contains(
        _foldKey(originalSide: originalSide, startLine: region.startLine),
      )) {
        continue;
      }
      final LineRange? queryRange = originalSide
          ? modifiedRegionsByGap[region.gapIndex]?.hiddenRange
          : region.hiddenRange;
      if (queryRange == null) continue;
      final List<DiffBreadcrumbItem> items = source.getBreadcrumbItems(
        queryRange,
      );
      if (items.isEmpty) continue;
      final int anchorLine = region.startLine.clamp(1, lineCount);
      // Anchor at column 1 of the fold's first visible line. Anchoring at the
      // end of the line can push the overlay past the right edge of the text
      // area (gutter + minimap leave little room), which would clip the
      // breadcrumb trail and make it untappable. The overlay behaves like the
      // collapsed-region band: it sits where the hidden lines would start and
      // disappears once the fold is expanded.
      const int anchorColumn = 1;
      result.add(
        MonacoContentWidget(
          id: 'editable-diff-unchanged-breadcrumbs-$side-${region.startLine}',
          position: Position(anchorLine, anchorColumn),
          builder: (BuildContext context) => ConstrainedBox(
            // Keep the overlay inside the pane even when the breadcrumb names
            // are long: the label ellipsizes and the trail scrolls.
            constraints: const BoxConstraints(maxWidth: 220),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: widget.theme.colors.background.withValues(alpha: 0.92),
                border: Border.all(color: diffTheme.border),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      '${region.hiddenRange.length} unchanged lines',
                      style: labelStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text('|', style: labelStyle),
                  const SizedBox(width: 6),
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (int i = 0; i < items.length; i++) ...<Widget>[
                            _buildBreadcrumbTrailItem(
                              region: region,
                              item: items[i],
                              index: i,
                              side: side,
                              labelStyle: labelStyle,
                              originalSide: originalSide,
                            ),
                            if (i != items.length - 1)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: buildDiffBreadcrumbSeparator(
                                  size: (labelStyle.fontSize ?? 11) + 1,
                                  color: labelStyle.color,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return result;
  }

  /// One tappable breadcrumb item: upstream renders `SymbolKinds.toIcon(kind)`
  /// before the label; a missing/unknown kind degrades to the label alone.
  Widget _buildBreadcrumbTrailItem({
    required _HiddenUnchangedRegion region,
    required DiffBreadcrumbItem item,
    required int index,
    required String side,
    required TextStyle labelStyle,
    required bool originalSide,
  }) {
    final double iconSize = (labelStyle.fontSize ?? 11) + 2;
    final Widget? icon = buildDiffBreadcrumbKindIcon(
      item.kind,
      key: ValueKey<String>(
        'editable-diff-breadcrumb-icon-$side-${region.startLine}-$index',
      ),
      size: iconSize,
      color: labelStyle.color,
    );
    return GestureDetector(
      key: ValueKey<String>(
        'editable-diff-breadcrumb-$side-${region.startLine}-$index',
      ),
      behavior: HitTestBehavior.opaque,
      onTap: () => _revealBreadcrumb(region, item, originalSide: originalSide),
      child: Semantics(
        button: true,
        label: 'Go to ${item.name}',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[icon, const SizedBox(width: 3)],
              Text(item.name, style: labelStyle),
            ],
          ),
        ),
      ),
    );
  }

  /// Expands the fold hiding [item]'s line and asks the pane to reveal it.
  ///
  /// The breadcrumb item is in modified-model coordinates. Upstream reveals the
  /// modified hidden line via `ensureModifiedLineIsVisible`; EditableDiff's two
  /// panes fold independently, so for the original pane the modified line is
  /// mapped back through the diff changes to the corresponding original line,
  /// falling back to the top of the hidden original range when the item has no
  /// original counterpart (e.g. it starts inside an inserted block that happens
  /// to be hidden by the paired modified run).
  void _revealBreadcrumb(
    _HiddenUnchangedRegion region,
    DiffBreadcrumbItem item, {
    required bool originalSide,
  }) {
    final int fallbackLine = region.hiddenRange.startLineNumber;
    final int? revealedLine;
    if (originalSide) {
      final int? mapped = _originalLineForModifiedLine(item.startLineNumber);
      revealedLine =
          mapped != null &&
              mapped >= region.hiddenRange.startLineNumber &&
              mapped < region.hiddenRange.endLineNumberExclusive
          ? mapped
          : fallbackLine;
    } else {
      revealedLine = item.startLineNumber;
    }
    setState(() {
      _expandedFoldKeys.add(
        _foldKey(originalSide: originalSide, startLine: region.startLine),
      );
      if (originalSide) {
        _revealOriginalLine = revealedLine;
      } else {
        _revealModifiedLine = revealedLine;
      }
    });
  }

  /// Maps a modified-model line back to the original model through [_changes].
  ///
  /// Lines inside an unchanged gap shift by the accumulated
  /// `originalLength - modifiedLength` delta of the changes before them. A line
  /// inside a change maps positionally when the hunk has enough original lines;
  /// a line in an inserted block has no original counterpart and returns `null`.
  int? _originalLineForModifiedLine(int modifiedLine) {
    final int originalLineCount = widget.originalController.model
        .getLineCount();
    if (originalLineCount <= 0) return null;
    int delta = 0;
    for (final DetailedLineRangeMapping change in _changes) {
      final int start = change.modified.startLineNumber;
      final int endExclusive = change.modified.endLineNumberExclusive;
      if (modifiedLine >= endExclusive) {
        delta += change.original.length - change.modified.length;
        continue;
      }
      if (modifiedLine >= start) {
        final int offset = modifiedLine - start;
        if (offset < change.original.length) {
          return (change.original.startLineNumber + offset).clamp(
            1,
            originalLineCount,
          );
        }
        return null;
      }
      break;
    }
    return (modifiedLine + delta).clamp(1, originalLineCount);
  }

  List<MonacoContentWidget> _buildInlineHunkWidgets({
    required bool originalSide,
    required SemiDiffTheme diffTheme,
  }) {
    final List<MonacoContentWidget> result = <MonacoContentWidget>[];
    for (int i = 0; i < _changes.length; i++) {
      final DetailedLineRangeMapping change = _changes[i];
      final int line = originalSide
          ? change.original.startLineNumber
          : change.modified.startLineNumber;
      final Document document = originalSide
          ? widget.originalController.model
          : widget.modifiedController.model;
      final int column = document.getLineMaxColumn(line);
      result.add(
        MonacoContentWidget(
          id: 'editable-diff-inline-$i-${originalSide ? 'original' : 'modified'}',
          position: Position(line, column),
          builder: (BuildContext context) => GestureDetector(
            key: ValueKey<String>(
              'editable-diff-inline-${originalSide ? 'original' : 'modified'}-$i',
            ),
            behavior: HitTestBehavior.opaque,
            onTap: () => _applyChangeAt(i, fromOriginal: originalSide),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              color: widget.theme.colors.background.withValues(alpha: 0.9),
              child: Text(
                originalSide ? '→' : '←',
                style: TextStyle(
                  color: originalSide
                      ? diffTheme.removedText.withValues(alpha: 1)
                      : diffTheme.insertedText.withValues(alpha: 1),
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return result;
  }

  void _acceptAll({required bool fromOriginal}) {
    if (fromOriginal) {
      widget.modifiedController.value = widget.originalController.value;
    } else {
      widget.originalController.value = widget.modifiedController.value;
    }
  }

  void _stepHunk(int delta) {
    if (_changes.isEmpty) return;
    setState(() {
      _hunkIndex = (_hunkIndex + delta + _changes.length) % _changes.length;
      _revealOriginalLine = null;
      _revealModifiedLine = null;
    });
  }

  KeyEventResult _handleHunkKey(FocusNode node, KeyEvent event) {
    final bool shift = HardwareKeyboard.instance.isShiftPressed;
    if (event.logicalKey == LogicalKeyboardKey.f7) {
      _stepHunk(shift ? -1 : 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildHunkBar(SemiDiffTheme diffTheme) {
    final Color fg = widget.theme.colors.foreground;
    final TextStyle style = TextStyle(
      color: fg.withValues(alpha: 0.8),
      fontSize: 12,
    );
    Widget action(String key, String label, VoidCallback onTap) {
      return GestureDetector(
        key: ValueKey<String>(key),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(label, style: style),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: widget.theme.colors.background,
        border: Border(bottom: BorderSide(color: diffTheme.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              _changes.isEmpty
                  ? '无差异'
                  : '差异 ${_hunkIndex + 1}/${_changes.length}',
              key: const ValueKey<String>('editable-diff-hunk-count'),
              style: style,
            ),
          ),
          if (_changes.isNotEmpty) ...<Widget>[
            action('editable-diff-prev', '上一个', () => _stepHunk(-1)),
            action('editable-diff-next', '下一个', () => _stepHunk(1)),
            action(
              'editable-diff-accept-left',
              '采用左侧',
              () => _applyHunk(fromOriginal: true),
            ),
            action(
              'editable-diff-accept-right',
              '采用右侧',
              () => _applyHunk(fromOriginal: false),
            ),
            action(
              'editable-diff-all-left',
              '全部左侧',
              () => _acceptAll(fromOriginal: true),
            ),
            action(
              'editable-diff-all-right',
              '全部右侧',
              () => _acceptAll(fromOriginal: false),
            ),
          ],
          action(
            'editable-diff-toggle-unchanged',
            _hideUnchangedRegions ? '显示未变更' : '隐藏未变更',
            () => setState(() {
              _hideUnchangedRegions = !_hideUnchangedRegions;
              _expandedFoldKeys.clear();
              _revealOriginalLine = null;
              _revealModifiedLine = null;
            }),
          ),
          action(
            'editable-diff-toggle-aligned',
            _alignedPreview ? '返回编辑' : '对齐预览',
            () => setState(() => _alignedPreview = !_alignedPreview),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final SemiDiffTheme diffTheme =
        widget.diffTheme ?? SemiDiffTheme.of(widget.theme);
    final DetailedLineRangeMapping? currentHunk = _changes.isEmpty
        ? null
        : _changes[_hunkIndex.clamp(0, _changes.length - 1)];
    final List<_HiddenUnchangedRegion> originalHidden = _hiddenUnchangedRegions(
      originalSide: true,
    );
    final List<_HiddenUnchangedRegion> modifiedHidden = _hiddenUnchangedRegions(
      originalSide: false,
    );
    // Both panes query the modified outline with the modified hidden range
    // (upstream semantics); pair the original side's runs to the modified side
    // by the gap between changes they sit in.
    final Map<int, _HiddenUnchangedRegion> modifiedRegionsByGap =
        <int, _HiddenUnchangedRegion>{
          for (final _HiddenUnchangedRegion region in modifiedHidden)
            region.gapIndex: region,
        };
    final List<FoldingRegion> originalCollapsed = _collapsedRegions(
      originalHidden,
      originalSide: true,
    );
    final List<FoldingRegion> modifiedCollapsed = _collapsedRegions(
      modifiedHidden,
      originalSide: false,
    );
    final int? originalRevealLine =
        _revealOriginalLine ?? currentHunk?.original.startLineNumber;
    final int? modifiedRevealLine =
        _revealModifiedLine ?? currentHunk?.modified.startLineNumber;
    return Focus(
      onKeyEvent: _handleHunkKey,
      child: Column(
        children: <Widget>[
          _buildHunkBar(diffTheme),
          Expanded(
            child: _alignedPreview
                ? SemiDiffEditor(
                    originalText: widget.originalController.value,
                    modifiedText: widget.modifiedController.value,
                    theme: widget.theme,
                    diffTheme: widget.diffTheme,
                    hideUnchangedRegions: _hideUnchangedRegions,
                    ignoreTrimWhitespace: widget.ignoreTrimWhitespace,
                    maxComputationTimeMs: widget.maxComputationTimeMs,
                    scrollState: _scroll,
                    breadcrumbsSource: widget.breadcrumbsSource,
                    symbolProvider: widget.symbolProvider,
                    symbolService: widget.symbolService,
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: SemiCodeEditor(
                          controller: widget.originalController,
                          theme: widget.theme,
                          options: widget.options,
                          scrollState: _scroll,
                          viewZoneController: _originalSpacerZones,
                          revealLine: originalRevealLine,
                          decorations: _originalDecorations,
                          collapsedRegions: originalCollapsed,
                          contentWidgets: <MonacoContentWidget>[
                            ..._buildInlineHunkWidgets(
                              originalSide: true,
                              diffTheme: diffTheme,
                            ),
                            ..._buildBreadcrumbWidgets(
                              originalSide: true,
                              regions: originalHidden,
                              modifiedRegionsByGap: modifiedRegionsByGap,
                              diffTheme: diffTheme,
                            ),
                          ],
                        ),
                      ),
                      Container(width: 1, color: diffTheme.border),
                      Expanded(
                        child: SemiCodeEditor(
                          controller: widget.modifiedController,
                          theme: widget.theme,
                          options: widget.options,
                          scrollState: _scroll,
                          viewZoneController: _modifiedSpacerZones,
                          revealLine: modifiedRevealLine,
                          decorations: _modifiedDecorations,
                          collapsedRegions: modifiedCollapsed,
                          contentWidgets: <MonacoContentWidget>[
                            ..._buildInlineHunkWidgets(
                              originalSide: false,
                              diffTheme: diffTheme,
                            ),
                            ..._buildBreadcrumbWidgets(
                              originalSide: false,
                              regions: modifiedHidden,
                              modifiedRegionsByGap: modifiedRegionsByGap,
                              diffTheme: diffTheme,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// A run of unchanged lines that EditableDiff folds, plus the model range that
/// is actually hidden (`[startLine + 1, endLine + 1)`).
class _HiddenUnchangedRegion {
  const _HiddenUnchangedRegion({
    required this.startLine,
    required this.endLine,
    required this.hiddenRange,
    required this.gapIndex,
  });

  /// First unchanged line; stays visible as the fold anchor.
  final int startLine;

  /// Last unchanged line; hidden while folded.
  final int endLine;

  final LineRange hiddenRange;

  /// Index of the unchanged gap between diff changes that this run occupies;
  /// equal on the original and modified sides for corresponding runs.
  final int gapIndex;
}
