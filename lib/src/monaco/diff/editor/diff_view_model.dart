// The view model behind the diff editor.
//
// Two jobs:
//
//   1. turn `LinesDiff.changes` into an **aligned row list** — every row is a
//      (original line | spacer, modified line | spacer) pair, so both panes have
//      the same number of rows and one shared scroll offset keeps them in sync;
//   2. turn that list (plus the unchanged-region collapse settings) into two
//      display documents, per-row line numbers, and the decoration ranges the
//      panes paint.
//
// 1:1 reference: `DiffEditorViewModel` + the view-zone creation in
// `diffEditorViewZones.ts`. Monaco inserts view zones for spacers and hidden
// regions; this port materialises them as empty lines in a display document,
// which lets the existing virtualised viewer do the rendering unchanged.

import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/painting.dart'
    show Rect, TextDirection, TextPainter, TextPosition, TextSpan, TextStyle;

import '../../editor_view/editor_decoration.dart';
import '../../textbuffer/range.dart';
import '../diff.dart';
import 'diff_editor_options.dart' show DiffAlgorithm;
import 'diff_text.dart' show diffTextInRange;
import 'diff_true_inline.dart' show allowsTrueInlineDiffRendering;
import 'diff_theme.dart';
import 'diff_unchanged_runs.dart';

/// Fully transparent fill used by the HC text-border outline decorations.
///
/// `EditorDecoration.bracketMatch` paints a fill plus a 1px outline; the diff
/// model already paints the text/line fill with `insertedText` / `removedText`,
/// so the outline pass uses this transparent fill to avoid double-alpha.
const Color transparentDiffDecoration = Color(0x00000000);

/// What a row represents.
enum DiffRowKind {
  unchanged,
  inserted,
  deleted,
  modified,

  /// A placeholder for a collapsed run of unchanged rows.
  collapsed,
}

/// One aligned row in the diff.
class DiffRow {
  const DiffRow(this.originalLine, this.modifiedLine, this.kind);

  /// 1-based model line, or null when this side is a spacer.
  final int? originalLine;
  final int? modifiedLine;
  final DiffRowKind kind;

  bool get isSpacer => originalLine == null || modifiedLine == null;

  @override
  String toString() =>
      'DiffRow(orig: $originalLine, mod: $modifiedLine, $kind)';
}

/// Where a collapsed unchanged region sits in the display document.
class DiffCollapsedBand {
  const DiffCollapsedBand({
    required this.displayRowIndex,
    required this.hiddenLineCount,
    required this.expandId,
    this.hiddenOriginalRange,
    this.hiddenModifiedRange,
    this.revealedTop = 0,
    this.revealedBottom = 0,
    this.fullyRevealed = false,
    this.compact = false,
  });

  /// 0-based display row covered by the band.
  final int displayRowIndex;

  /// Number of rows still hidden behind the band.
  ///
  /// With a partial reveal (see [DiffCollapseReveal]) this is the remaining
  /// middle, not the original run length: upstream's
  /// `getHiddenModifiedRange().length`, which the overlay labels "N hidden
  /// lines".
  final int hiddenLineCount;

  /// Key used by the editor's expanded-set.
  final int expandId;

  /// Model lines hidden by this band, as `[start, endExclusive)`.
  ///
  /// `null` only when a side has no model line among the hidden rows (not the
  /// case for the unchanged runs the view model collapses, but kept nullable so
  /// the band stays valid if future row kinds ever collapse). These ranges are
  /// what the diff breadcrumbs query: upstream calls
  /// `UnchangedRegion.getHiddenOriginalRange` / `getHiddenModifiedRange`.
  /// When the top or bottom of the run has been partially revealed, the ranges
  /// shrink to the rows still hidden behind the band.
  final LineRange? hiddenOriginalRange;
  final LineRange? hiddenModifiedRange;

  /// Rows revealed at the top of the hidden run while the band stays visible.
  ///
  /// Mirrors upstream `UnchangedRegion.visibleLineCountTop`.
  final int revealedTop;

  /// Rows revealed at the bottom of the hidden run while the band stays visible.
  ///
  /// Mirrors upstream `UnchangedRegion.visibleLineCountBottom`.
  final int revealedBottom;

  /// Whether this band is the persistent "Collapse unchanged lines" control
  /// rendered after the run was fully revealed (upstream `variant: 'compact'`
  /// disclosure control). When true [hiddenLineCount] is `0` and the band sits
  /// where the hidden window was.
  final bool fullyRevealed;

  /// Whether this band is a compact overlay (`diffEditor.compactMode`).
  ///
  /// 1:1: upstream `CompactCollapsedCodeOverlayWidget` — a small, non-
  /// interactive "N hidden lines" overlay with no disclosure toggle, no
  /// reveal strips and no breadcrumbs. Compact mode hides the first and last
  /// regions without displaying an overlay for them.
  final bool compact;
}

/// Partial reveal state for one collapsed unchanged run.
///
/// Mirrors upstream `UnchangedRegion.visibleLineCountTop` /
/// `visibleLineCountBottom`: [top] lines are shown above the band, [bottom]
/// lines below it, and the rest of the run remains hidden. Once `top + bottom`
/// reaches the run's hidden row count, the run is fully revealed and no band is
/// emitted. Values are clamped by [DiffModel.render].
class DiffCollapseReveal {
  const DiffCollapseReveal({this.top = 0, this.bottom = 0});

  /// Nothing revealed: the run collapses to its band.
  static const DiffCollapseReveal none = DiffCollapseReveal();

  /// Number of hidden rows shown at the top of the run.
  final int top;

  /// Number of hidden rows shown at the bottom of the run.
  final int bottom;

  int get total => top + bottom;

  DiffCollapseReveal copyWith({int? top, int? bottom}) =>
      DiffCollapseReveal(top: top ?? this.top, bottom: bottom ?? this.bottom);

  @override
  bool operator ==(Object other) =>
      other is DiffCollapseReveal && other.top == top && other.bottom == bottom;

  @override
  int get hashCode => Object.hash(top, bottom);

  @override
  String toString() => 'DiffCollapseReveal(top: $top, bottom: $bottom)';
}

/// One collapsible unchanged run together with the modified line ranges it
/// covers, as `UnchangedRegion` exposes them upstream.
///
/// 1:1 reference: `diffEditorViewModel.ts` `UnchangedRegion`:
///   * `modifiedUnchangedRange` — the whole run (context rows included);
///   * `getHiddenModifiedRange()` — the rows the band currently hides.
///
/// `DiffEditorViewModel.restoreSerializedState` scans the regions by
/// `modifiedUnchangedRange.intersect(range)` and then calls
/// `setHiddenModifiedRange(range)`; both ranges are needed for that.
class DiffHiddenRun {
  const DiffHiddenRun({
    required this.run,
    required this.modifiedUnchangedRange,
    required this.hiddenModifiedRange,
  });

  /// The run in the row coordinates of the layout it was computed for.
  final DiffUnchangedRun run;

  /// `UnchangedRegion.modifiedUnchangedRange`: the run's modified lines.
  final LineRange? modifiedUnchangedRange;

  /// `UnchangedRegion.getHiddenModifiedRange()`: the hidden modified lines.
  final LineRange? hiddenModifiedRange;

  @override
  String toString() =>
      'DiffHiddenRun(run: $run, modified: $modifiedUnchangedRange, '
      'hidden: $hiddenModifiedRange)';
}

/// Everything both panes need for one frame.
class DiffRender {
  const DiffRender({
    required this.rows,
    required this.originalText,
    required this.modifiedText,
    required this.originalLineNumbers,
    required this.modifiedLineNumbers,
    required this.originalDecorations,
    required this.modifiedDecorations,
    required this.collapsedBands,
  });

  final List<DiffRow> rows;
  final List<String> originalText;
  final List<String> modifiedText;

  /// 1-based model line per display row; `0` for spacers and collapsed rows.
  final List<int> originalLineNumbers;
  final List<int> modifiedLineNumbers;

  final List<EditorDecoration> originalDecorations;
  final List<EditorDecoration> modifiedDecorations;
  final List<DiffCollapsedBand> collapsedBands;
}

/// A single-column (inline) rendering of the diff.
///
/// `deleted` rows are original lines shown above the `inserted` rows that
/// replace them; `unchanged` rows appear once. Monaco's `renderSideBySide:
/// false` shows the same information with deleted content in inline view zones.
class UnifiedDiffRender {
  const UnifiedDiffRender({
    required this.rows,
    required this.text,
    required this.lineNumbers,
    required this.decorations,
    required this.collapsedBands,
    required this.inlineDeletedCodeZones,
    this.hiddenModifiedRanges = const <LineRange>[],
  });

  final List<DiffRow> rows;
  final List<String> text;

  /// Source model line per display row; `0` for a collapsed row.
  final List<int> lineNumbers;
  final List<EditorDecoration> decorations;
  final List<DiffCollapsedBand> collapsedBands;

  /// Model ranges hidden in the modified pane, including those without a band.
  final List<LineRange> hiddenModifiedRanges;

  /// The inline deleted-code view zones of [rows].
  ///
  /// 1:1: `components/diffEditorViewZones/diffEditorViewZones.ts` pushes one
  /// `modViewZones` entry per change whose original range is non-empty and is
  /// *not* rendered as true inline text:
  ///
  /// ```ts
  /// if (a.diff && !renderSideBySide
  ///     && (!useTrueInlineDiffRendering || !allowsTrueInlineDiffRendering(a.diff))) {
  ///   if (!a.originalRange.isEmpty) {
  ///     modViewZones.push({
  ///       afterLineNumber: a.modifiedRange.startLineNumber - 1,
  ///       domNode: deletedCodeDomNode,          // `renderLines(original lines)`
  ///       heightInPx: result.heightInLines * modLineHeight,
  ///       marginDomNode,                        // `.inline-deleted-margin-view-zone`
  ///     });
  ///   }
  /// }
  /// ```
  ///
  /// The port materialises the zone's lines as ordinary display rows (see the
  /// class docs of [UnifiedDiffRender]); this list keeps the *zone* structure
  /// (anchor, height, margin line numbers, copy payload) that
  /// `inlineDiffDeletedCodeMargin.ts` and `copySelection.ts` operate on, so the
  /// pane can paint the margin from the zone and a real inner-editor inline
  /// layout can mount it without recomputing the grouping.
  final List<InlineDeletedCodeZone> inlineDeletedCodeZones;

  /// The inline deleted-code zone whose content row is the 1-based
  /// [displayLine], if any.
  ///
  /// 1:1: `inlineDiffDeletedCodeMargin.ts` resolves the zone (and the copy
  /// handler's `renderLinesResult`) from the view zone a DOM selection falls
  /// into; the port resolves it from the display line of the unified render.
  InlineDeletedCodeZone? inlineDeletedCodeZoneAt(int displayLine) {
    for (final InlineDeletedCodeZone zone in inlineDeletedCodeZones) {
      if (zone.containsDisplayRow(displayLine - 1)) return zone;
    }
    return null;
  }
}

/// One inline deleted-code view zone of the modified (single-column) pane.
///
/// 1:1: `components/diffEditorViewZones/diffEditorViewZones.ts` (the view-zone
/// spec) together with
/// `components/diffEditorViewZones/inlineDiffDeletedCodeMargin.ts` (the margin:
/// `−` icons, lightbulb actions, `copySelection.ts` copy handler).
///
/// The zone sits *between* modified lines: upstream anchors it after
/// `modifiedRange.startLineNumber - 1`, so it is rendered immediately above the
/// first modified line of the change that replaces the deleted content. Its
/// content lines are the original model's deleted lines, and its margin shows
/// those **original** line numbers (the inline layout's narrow original strip,
/// hidden by `inlineViewHideOriginalLineNumbers`).
class InlineDeletedCodeZone {
  const InlineDeletedCodeZone({
    required this.changeIndex,
    required this.afterModifiedLine,
    required this.afterDisplayLine,
    required this.displayRows,
    required this.originalStartLine,
    required this.originalLineNumbers,
    required this.lines,
    required this.isDeletion,
  });

  /// Index of the owning change in [DiffModel.changes].
  final int changeIndex;

  /// 1:1: the upstream `afterLineNumber` of the view zone, in *modified model*
  /// coordinates: `change.modified.startLineNumber - 1` (`0` = before the first
  /// modified line).
  final int afterModifiedLine;

  /// The same anchor in *display* coordinates: the number of display rows above
  /// the zone (`0` = the zone is the first display row).
  final int afterDisplayLine;

  /// The zone's display rows (0-based indices into `UnifiedDiffRender.rows`),
  /// in ascending order.
  ///
  /// Upstream renders the zone as one contiguous block above the change's
  /// modified lines. The port's display document pairs a deleted row with the
  /// inserted row that replaces it, so a change that deletes more lines than it
  /// inserts has its deleted rows at the beginning, in the middle and at the
  /// end of the change's display rows; the zone therefore lists the rows it
  /// covers instead of assuming one contiguous range.
  final List<int> displayRows;

  /// First original line number of the deleted content.
  final int originalStartLine;

  /// The original line numbers of the zone's content lines, in order.
  ///
  /// Upstream renders the original line numbers in the inline layout's narrow
  /// original strip; `hideOriginalLineNumbers` / compact mode hide them.
  final List<int> originalLineNumbers;

  /// The deleted original line texts, in order (the zone's content).
  final List<String> lines;

  /// 1:1: `inlineDiffDeletedCodeMargin.ts`'s `isDeletion = _diff.modified.isEmpty`
  /// — the owning change deletes lines without inserting any, which selects the
  /// `"Copy deleted ..."` labels instead of the `"Copy changed ..."` ones.
  final bool isDeletion;

  /// First display row of the zone; the anchor
  /// (`afterLineNumber`) of the upstream view zone.
  int get displayRowStart =>
      displayRows.isEmpty ? afterDisplayLine : displayRows.first;

  /// 1:1: `heightInPx: result.heightInLines * modLineHeight` — the zone's
  /// height in lines, i.e. the number of rendered deleted lines.
  int get heightInLines => lines.length;

  /// Whether display row [rowIndex] is one of the zone's content rows.
  bool containsDisplayRow(int rowIndex) {
    for (final int row in displayRows) {
      if (row == rowIndex) return true;
    }
    return false;
  }

  /// 1:1: `components/diffEditorViewZones/copySelection.ts`'s model-position
  /// remap.
  ///
  /// Upstream handles `copy` inside the deleted-code view-zone DOM node:
  ///
  /// ```ts
  /// const startPosition = renderLinesResult.getModelPositionAt(...);
  /// const adjustedStart = startPosition.delta(diffEntry.original.startLineNumber - 1);
  /// const range = adjustedEnd.isBefore(adjustedStart)
  ///   ? Range.fromPositions(adjustedEnd, adjustedStart)
  ///   : Range.fromPositions(adjustedStart, adjustedEnd);
  /// const selectedText = originalModel.getValueInRange(range);
  /// ```
  ///
  /// The port's zone lines are ordinary display rows, so a selection has
  /// display coordinates; [startDisplayLine] / [endDisplayLine] are **1-based**
  /// display lines of the unified render (the same numbering the pane and the
  /// decorations use) and the columns are the zone line's own columns (the zone
  /// renders the original line verbatim, so no column shift applies).
  ///
  /// A reversed selection is normalised like upstream's
  /// `adjustedEnd.isBefore(adjustedStart)` branch; columns are clamped to
  /// `[1, lineLength + 1]` like `getValueInRange`.
  String copySelectedText({
    required int startDisplayLine,
    required int startColumn,
    required int endDisplayLine,
    required int endColumn,
  }) {
    final int startIndex = _zoneLineIndexOf(
      startDisplayLine,
      'startDisplayLine',
    );
    final int endIndex = _zoneLineIndexOf(endDisplayLine, 'endDisplayLine');
    return copySelectionBetweenZoneLines(
      startLineIndex: startIndex,
      startColumn: startColumn,
      endLineIndex: endIndex,
      endColumn: endColumn,
    );
  }

  /// 1:1: `copySelection.ts`'s model-position remap
  /// (`renderLinesResult.getModelPositionAt`).
  ///
  /// ```ts
  /// const adjustedStart = startPosition.delta(
  ///   diffEntry.original.startLineNumber - 1);
  /// const adjustedEnd = endPosition.delta(
  ///   diffEntry.original.startLineNumber - 1);
  /// const range = adjustedEnd.isBefore(adjustedStart)
  ///   ? Range.fromPositions(adjustedEnd, adjustedStart)
  ///   : Range.fromPositions(adjustedStart, adjustedEnd);
  /// const selectedText = originalModel.getValueInRange(range);
  /// ```
  ///
  /// `renderLines` renders the deleted original lines into the zone, so the
  /// zone's own line index [lineIndex] (0-based) is original line
  /// `originalStartLine + lineIndex`; the column is the original line's own
  /// column (the zone renders the line verbatim, no column shift). This is the
  /// mapping `copySelectedText` uses for a display-row selection, exposed in the
  /// zone's own coordinates so a zone-local selection (the inline real-editor
  /// pane's zone content) can be remapped without display rows.
  ///
  /// [column] is clamped to `[1, lineLength + 1]` like `getValueInRange`.
  ({int lineNumber, int column}) getModelPositionAt({
    required int lineIndex,
    required int column,
  }) {
    final String line = lines[lineIndex];
    return (
      lineNumber: originalStartLine + lineIndex,
      column: math.min(math.max(column, 1), line.length + 1),
    );
  }

  /// The 1-based zone column of the pointer at [dx] px from the left edge of
  /// zone line [lineIndex]'s content, snapped to the nearest character boundary
  /// like the browser's caret placement (`caretRangeFromPoint`).
  ///
  /// This is the port's `domRange.startOffset` for `getModelPositionAt`: the
  /// source of the model column [getModelPositionAt] receives. The zone renders
  /// each original line verbatim (one row, no wrap), so the measured text
  /// advance of `line.substring(0, column - 1)` is the column boundary.
  ///
  /// [dx] already excludes the zone row's horizontal padding; the result is
  /// clamped to `[1, lineLength + 1]` like `getValueInRange`.
  int columnAtOffset({
    required int lineIndex,
    required double dx,
    required TextStyle style,
  }) {
    RangeError.checkValidIndex(lineIndex, lines, 'lineIndex');
    final String line = lines[lineIndex];
    if (dx <= 0 || line.isEmpty) return 1;
    final TextPainter textPainter = TextPainter(
      text: TextSpan(text: line, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    try {
      double boundary(int offset) => textPainter
          .getOffsetForCaret(TextPosition(offset: offset), Rect.zero)
          .dx;
      // Last boundary that is still left of the pointer (column 0..lineLength).
      int lower = 0;
      while (lower < line.length && boundary(lower + 1) <= dx) {
        lower++;
      }
      if (lower >= line.length) return line.length + 1;
      // Snap to the nearer of the two boundaries the pointer lies between.
      final double left = boundary(lower);
      final double right = boundary(lower + 1);
      return (dx - left <= right - dx ? lower : lower + 1) + 1;
    } finally {
      textPainter.dispose();
    }
  }

  /// The `getValueInRange` text of a zone-local selection, normalised like
  /// upstream (`adjustedEnd.isBefore(adjustedStart)` swaps the endpoints) and
  /// clamped to the line lengths like [copySelectedText].
  ///
  /// [startLineIndex] / [endLineIndex] are 0-based indices into [lines]; the
  /// mapping to the original model position is [getModelPositionAt].
  String copySelectionBetweenZoneLines({
    required int startLineIndex,
    required int startColumn,
    required int endLineIndex,
    required int endColumn,
  }) {
    RangeError.checkValidIndex(startLineIndex, lines, 'startLineIndex');
    RangeError.checkValidIndex(endLineIndex, lines, 'endLineIndex');
    int startIndex = startLineIndex;
    int endIndex = endLineIndex;
    int startCol = startColumn;
    int endCol = endColumn;
    if (endIndex < startIndex ||
        (endIndex == startIndex && endCol < startCol)) {
      final int index = startIndex;
      startIndex = endIndex;
      endIndex = index;
      final int column = startCol;
      startCol = endCol;
      endCol = column;
    }

    final List<String> selected = <String>[];
    for (int index = startIndex; index <= endIndex; index++) {
      final String line = lines[index];
      final int from = index == startIndex
          ? math.min(math.max(startCol - 1, 0), line.length)
          : 0;
      final int to = index == endIndex
          ? math.min(math.max(endCol - 1, 0), line.length)
          : line.length;
      selected.add(line.substring(from, to));
    }
    return selected.join('\n');
  }

  /// The zone line index of the 1-based display line [displayLine].
  int _zoneLineIndexOf(int displayLine, String name) {
    final int rowIndex = displayLine - 1;
    for (int index = 0; index < displayRows.length; index++) {
      if (displayRows[index] == rowIndex) return index;
    }
    throw ArgumentError.value(
      displayLine,
      name,
      'display line $displayLine is not a row of this deleted-code zone '
      '(${displayRows.map((int row) => row + 1).join(', ')})',
    );
  }

  /// The deleted code the zone displays, as `getValueInRange` would return it.
  String get text => lines.join('\n');

  /// 1:1: `inlineDiffDeletedCodeMargin.ts`'s `diff.clipboard.copyDeletedContent`
  /// action, `originalTextModel.getValueInRange(_diff.original.toExclusiveRange())`.
  String copyDeletedContent() => text;

  /// 1:1: `inlineDiffDeletedCodeMargin.ts`'s `diff.clipboard.copyDeletedLineContent`
  /// action, `getLineContent(_diff.original.startLineNumber + offset)` with an
  /// empty line copied as the model's EOL sequence.
  ///
  /// The port normalises every line ending to `\n`, so an empty line copies
  /// `'\n'` (upstream would use the model's `EndOfLineSequence`).
  String copyDeletedLine(int originalLineNumber) {
    final int offset = originalLineNumber - originalStartLine;
    if (offset < 0 || offset >= lines.length) {
      throw ArgumentError.value(
        originalLineNumber,
        'originalLineNumber',
        'not a line of this zone '
            '($originalStartLine..${originalStartLine + lines.length - 1})',
      );
    }
    final String content = lines[offset];
    return content.isEmpty ? '\n' : content;
  }

  @override
  String toString() =>
      'InlineDeletedCodeZone(change: $changeIndex, '
      'after: $afterModifiedLine, rows: $displayRows, original: '
      '$originalStartLine'
      '+${lines.length})';
}

/// The computed diff, before collapse/rendering.
class DiffModel {
  DiffModel._(
    this.originalSource,
    this.modifiedSource,
    this.rows,
    this.changes,
    this.moves,
  );

  final List<String> originalSource;
  final List<String> modifiedSource;
  final List<DiffRow> rows;
  final List<DetailedLineRangeMapping> changes;

  /// Moved text blocks (`DiffState.movedTexts` upstream), in original →
  /// modified direction.
  ///
  /// Empty unless [compute] was called with `computeMoves: true`, which mirrors
  /// `diffEditorOptions.ts`'s `showMoves` derived flag
  /// (`experimental.showMoves && renderSideBySide`) flowing into
  /// `diffEditorViewModel.ts`'s `computeMoves`.
  final List<MovedText> moves;

  /// Runs the diff algorithm and aligns the two sides.
  ///
  /// [diffAlgorithm] selects the lines-diff computer exactly like upstream
  /// `diffEditor.diffAlgorithm` (`resolveLinesDiffComputer` in
  /// `editorWebWorker.ts` over `linesDiffComputers`): `legacy` →
  /// `LegacyLinesDiffComputer`, `advanced` → `DefaultLinesDiffComputer`,
  /// `advanced-external` / `advanced-wasm` → the port's documented fallback to
  /// `DefaultLinesDiffComputer` (see `LinesDiffComputers`).
  ///
  /// [computeMoves] is upstream `diffEditorOptions.ts` `showMoves` (derived as
  /// `experimental.showMoves && renderSideBySide`): it feeds the lines diff
  /// computer's `computeMoves` option and fills [moves].
  factory DiffModel.compute({
    required List<String> originalLines,
    required List<String> modifiedLines,
    bool ignoreTrimWhitespace = true,
    int maxComputationTimeMs = 5000,
    DiffAlgorithm diffAlgorithm = DiffAlgorithm.advanced,
    bool computeMoves = false,
  }) {
    final LinesDiff diff = LinesDiffComputers.resolve(diffAlgorithm)
        .computeDiff(
          originalLines,
          modifiedLines,
          ILinesDiffComputerOptions(
            ignoreTrimWhitespace: ignoreTrimWhitespace,
            maxComputationTimeMs: maxComputationTimeMs,
            computeMoves: computeMoves,
            extendToSubwords: false,
          ),
        );

    final List<DiffRow> rows = <DiffRow>[];
    int original = 1;
    int modified = 1;

    for (final DetailedLineRangeMapping change in diff.changes) {
      final int originalStart = change.original.startLineNumber;
      final int modifiedStart = change.modified.startLineNumber;

      // Unchanged lines between changes. The diff guarantees equal counts, but
      // handling each side independently keeps a malformed diff from silently
      // dropping lines.
      while (original < originalStart || modified < modifiedStart) {
        final int? o = original < originalStart ? original : null;
        final int? m = modified < modifiedStart ? modified : null;
        rows.add(
          DiffRow(
            o,
            m,
            o != null && m != null
                ? DiffRowKind.unchanged
                : (o != null ? DiffRowKind.deleted : DiffRowKind.inserted),
          ),
        );
        if (o != null) original++;
        if (m != null) modified++;
      }

      final int originalCount = change.original.length;
      final int modifiedCount = change.modified.length;
      final int pairCount = math.max(originalCount, modifiedCount);
      for (int i = 0; i < pairCount; i++) {
        final int? o = i < originalCount ? originalStart + i : null;
        final int? m = i < modifiedCount ? modifiedStart + i : null;
        final DiffRowKind kind = o != null && m != null
            ? DiffRowKind.modified
            : (o != null ? DiffRowKind.deleted : DiffRowKind.inserted);
        rows.add(DiffRow(o, m, kind));
      }
      original = originalStart + originalCount;
      modified = modifiedStart + modifiedCount;
    }

    while (original <= originalLines.length ||
        modified <= modifiedLines.length) {
      final int? o = original <= originalLines.length ? original : null;
      final int? m = modified <= modifiedLines.length ? modified : null;
      rows.add(
        DiffRow(
          o,
          m,
          o != null && m != null
              ? DiffRowKind.unchanged
              : (o != null ? DiffRowKind.deleted : DiffRowKind.inserted),
        ),
      );
      if (o != null) original++;
      if (m != null) modified++;
    }

    return DiffModel._(
      originalLines,
      modifiedLines,
      rows,
      diff.changes,
      diff.moves,
    );
  }

  /// The collapsible unchanged runs of [rows] for the current collapse
  /// settings, in the same coordinates `DiffModel.render` collapses.
  ///
  /// Used by the view state serialization (`DiffEditorViewModel.serializeState`
  /// / `restoreSerializedState`) to map the serialized hidden modified ranges
  /// back to the runs they belong to.
  List<DiffUnchangedRun> unchangedRuns({
    int contextLineCount = 3,
    int minimumLineCount = 3,
  }) => computeDiffUnchangedRuns(
    rows,
    contextLineCount: contextLineCount,
    minimumLineCount: minimumLineCount,
  );

  /// The inline/unified row list: removed rows are shown above the modified
  /// rows that replace them (`renderUnified`).
  List<DiffRow> get unifiedRows {
    final List<DiffRow> base = <DiffRow>[];
    for (final DiffRow row in rows) {
      switch (row.kind) {
        case DiffRowKind.unchanged:
        case DiffRowKind.deleted:
        case DiffRowKind.inserted:
          base.add(row);
        case DiffRowKind.modified:
          base.add(DiffRow(row.originalLine, null, DiffRowKind.deleted));
          base.add(DiffRow(null, row.modifiedLine, DiffRowKind.inserted));
        case DiffRowKind.collapsed:
          break;
      }
    }
    return base;
  }

  /// The collapsible unchanged runs of the inline/unified row list.
  List<DiffUnchangedRun> unifiedUnchangedRuns({
    int contextLineCount = 3,
    int minimumLineCount = 3,
  }) => computeDiffUnchangedRuns(
    unifiedRows,
    contextLineCount: contextLineCount,
    minimumLineCount: minimumLineCount,
  );

  /// The unchanged runs of [unified] rows, each with the modified line ranges it
  /// covers (`UnchangedRegion.modifiedUnchangedRange`) and hides
  /// (`getHiddenModifiedRange`).
  ///
  /// Used to restore `DiffEditorViewModel.restoreSerializedState`: upstream maps
  /// the serialized hidden modified ranges onto the regions whose
  /// `modifiedUnchangedRange.intersect(range)` is non-empty.
  List<DiffHiddenRun> hiddenRuns({
    int contextLineCount = 3,
    int minimumLineCount = 3,
    bool unified = false,
  }) {
    final List<DiffRow> source = unified ? unifiedRows : rows;
    final List<DiffUnchangedRun> runs = computeDiffUnchangedRuns(
      source,
      contextLineCount: contextLineCount,
      minimumLineCount: minimumLineCount,
    );
    return <DiffHiddenRun>[
      for (final DiffUnchangedRun run in runs)
        DiffHiddenRun(
          run: run,
          modifiedUnchangedRange: _modifiedLineRangeOf(
            source,
            run.startRow,
            run.endRowExclusive,
          ),
          hiddenModifiedRange: _modifiedLineRangeOf(
            source,
            run.hiddenStartRow,
            run.hiddenEndRowExclusive,
          ),
        ),
    ];
  }

  /// The modified line range covered by rows `[startRow, endRowExclusive)`.
  static LineRange? _modifiedLineRangeOf(
    List<DiffRow> rows,
    int startRow,
    int endRowExclusive,
  ) {
    int? start;
    int? end;
    for (int index = startRow; index < endRowExclusive; index++) {
      if (index < 0 || index >= rows.length) continue;
      final int? line = rows[index].modifiedLine;
      if (line == null) continue;
      start ??= line;
      end = line;
    }
    return start == null || end == null ? null : LineRange(start, end + 1);
  }

  /// Applies the collapse settings and produces the frame data.
  DiffRender render({
    required SemiDiffTheme theme,
    bool hideUnchangedRegions = false,
    bool showEmptyDecorations = true,
    int contextLineCount = 3,
    int minimumLineCount = 3,
    Set<int> expanded = const <int>{},
    Map<int, DiffCollapseReveal> revealed = const <int, DiffCollapseReveal>{},
    bool persistentCollapseControl = false,
    bool compactMode = false,
  }) {
    final List<_UnchangedRun> runs = hideUnchangedRegions
        ? _unchangedRuns(rows, contextLineCount, minimumLineCount)
        : const <_UnchangedRun>[];

    final _CollapsedDisplay collapsed = _collapseRows(
      rows,
      runs,
      expanded,
      revealed,
      persistentCollapseControl: persistentCollapseControl,
      compactMode: compactMode,
    );
    final List<DiffRow> display = collapsed.rows;
    final List<DiffCollapsedBand> bands = collapsed.bands;

    final List<String> originalText = <String>[];
    final List<String> modifiedText = <String>[];
    final List<int> originalLineNumbers = <int>[];
    final List<int> modifiedLineNumbers = <int>[];
    final Map<int, int> originalToDisplay = <int, int>{};
    final Map<int, int> modifiedToDisplay = <int, int>{};

    for (int index = 0; index < display.length; index++) {
      final DiffRow row = display[index];
      final int displayLine = index + 1;
      originalText.add(
        row.originalLine == null ? '' : originalSource[row.originalLine! - 1],
      );
      modifiedText.add(
        row.modifiedLine == null ? '' : modifiedSource[row.modifiedLine! - 1],
      );
      originalLineNumbers.add(row.originalLine ?? 0);
      modifiedLineNumbers.add(row.modifiedLine ?? 0);
      if (row.originalLine != null) {
        originalToDisplay[row.originalLine!] = displayLine;
      }
      if (row.modifiedLine != null) {
        modifiedToDisplay[row.modifiedLine!] = displayLine;
      }
    }

    final List<EditorDecoration> originalDecorations = <EditorDecoration>[];
    final List<EditorDecoration> modifiedDecorations = <EditorDecoration>[];

    // Empty alignment rows get the diagonal fill.
    for (int index = 0; index < display.length; index++) {
      final DiffRow row = display[index];
      if (row.kind == DiffRowKind.collapsed) continue;
      final int line = index + 1;
      if (row.originalLine == null) {
        originalDecorations.add(
          EditorDecoration.spacer(
            range: Range(line, 1, line, 1),
            color: theme.diagonalFill,
          ),
        );
      }
      if (row.modifiedLine == null) {
        modifiedDecorations.add(
          EditorDecoration.spacer(
            range: Range(line, 1, line, 1),
            color: theme.diagonalFill,
          ),
        );
      }
    }

    for (final DetailedLineRangeMapping change in changes) {
      if (change.original.length > 0) {
        final int start =
            originalToDisplay[change.original.startLineNumber] ?? 0;
        final int end =
            originalToDisplay[change.original.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          originalDecorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.removedLine,
            ),
          );
          _addLineBorders(
            originalSource,
            originalToDisplay,
            change.original,
            theme.removedTextBorder,
            originalDecorations,
          );
        }
      }
      if (change.modified.length > 0) {
        final int start =
            modifiedToDisplay[change.modified.startLineNumber] ?? 0;
        final int end =
            modifiedToDisplay[change.modified.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          modifiedDecorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.insertedLine,
            ),
          );
          _addLineBorders(
            modifiedSource,
            modifiedToDisplay,
            change.modified,
            theme.insertedTextBorder,
            modifiedDecorations,
          );
        }
      }

      for (final RangeMapping mapping
          in change.innerChanges ?? const <RangeMapping>[]) {
        _addInline(
          mapping.originalRange,
          originalSource,
          originalToDisplay,
          theme.removedText,
          theme.removedTextBorder,
          originalDecorations,
          showEmptyDecorations: showEmptyDecorations,
        );
        _addInline(
          mapping.modifiedRange,
          modifiedSource,
          modifiedToDisplay,
          theme.insertedText,
          theme.insertedTextBorder,
          modifiedDecorations,
          showEmptyDecorations: showEmptyDecorations,
        );
      }
    }

    return DiffRender(
      rows: display,
      originalText: originalText,
      modifiedText: modifiedText,
      originalLineNumbers: originalLineNumbers,
      modifiedLineNumbers: modifiedLineNumbers,
      originalDecorations: originalDecorations,
      modifiedDecorations: modifiedDecorations,
      collapsedBands: bands,
    );
  }

  /// Renders the inline / unified variant: one column, with removed rows shown
  /// above the modified rows that replace them.
  ///
  /// With [useTrueInlineView] (`experimental.useTrueInlineView` while the
  /// layout is inline) the deleted content of a mapping that
  /// [allowsTrueInlineDiffRendering] is *not* rendered as separate deleted rows
  /// (upstream skips the deleted-code view zone for it,
  /// `diffEditorViewZones.ts`) but is injected into the modified row before the
  /// mapped modified range, mirroring `diffEditorDecorations.ts`'s
  /// `before: { content: deletedText, inlineClassName: 'inline-deleted-text' }`
  /// decoration. Two upstream details are not representable here and are
  /// deliberate, documented deviations:
  ///
  ///   * no `before` content slot — the port's inline pane is a synthetic
  ///     display document, so the deleted text becomes display-row text;
  ///   * no `text-decoration: line-through` — `EditorDecoration.inline` paints
  ///     the `diffEditor.removedTextBackground` fill only.
  UnifiedDiffRender renderUnified({
    required SemiDiffTheme theme,
    bool hideUnchangedRegions = false,
    bool showEmptyDecorations = true,
    int contextLineCount = 3,
    int minimumLineCount = 3,
    Set<int> expanded = const <int>{},
    Map<int, DiffCollapseReveal> revealed = const <int, DiffCollapseReveal>{},
    bool persistentCollapseControl = false,
    bool compactMode = false,
    bool hideOriginalLineNumbers = false,
    bool useTrueInlineView = false,
  }) {
    // 1:1: `diffEditorViewZones.ts` skips the inline delete view zone when
    // `useTrueInlineDiffRendering && allowsTrueInlineDiffRendering(a.diff)`.
    final Set<int> inlineOriginalLines = <int>{};
    final Map<int, _TrueInlineLineText> inlineTextByModifiedLine =
        <int, _TrueInlineLineText>{};
    final List<bool> inlineChange = List<bool>.filled(changes.length, false);
    if (useTrueInlineView) {
      final Map<int, List<_InlineDeletedChunk>> chunksByModifiedLine =
          <int, List<_InlineDeletedChunk>>{};
      for (int index = 0; index < changes.length; index++) {
        final DetailedLineRangeMapping change = changes[index];
        if (!allowsTrueInlineDiffRendering(change)) continue;
        inlineChange[index] = true;
        for (
          int line = change.original.startLineNumber;
          line < change.original.endLineNumberExclusive;
          line++
        ) {
          inlineOriginalLines.add(line);
        }
        // `diffEditorDecorations.ts` only emits the `deleted-text` decoration
        // in the both-sides-non-empty branch; pure insertions/deletions keep
        // the whole-line decorations (and their paint disappears with the
        // skipped deleted rows, like upstream's hidden original pane).
        if (change.original.isEmpty || change.modified.isEmpty) continue;
        for (final RangeMapping mapping
            in change.innerChanges ?? const <RangeMapping>[]) {
          final String deleted = diffTextInRange(
            originalSource,
            mapping.originalRange,
          );
          if (deleted.isEmpty) continue;
          chunksByModifiedLine
              .putIfAbsent(mapping.modifiedRange.startLineNumber, () {
                return <_InlineDeletedChunk>[];
              })
              .add(
                _InlineDeletedChunk(
                  column: mapping.modifiedRange.startColumn,
                  text: deleted,
                ),
              );
        }
      }
      for (final MapEntry<int, List<_InlineDeletedChunk>> entry
          in chunksByModifiedLine.entries) {
        final int line = entry.key;
        if (line < 1 || line > modifiedSource.length) continue;
        inlineTextByModifiedLine[line] = _TrueInlineLineText(
          modifiedSource[line - 1],
          chunks: entry.value,
        );
      }
    }

    final List<DiffRow> base = <DiffRow>[
      for (final DiffRow row in unifiedRows)
        if (!(row.kind == DiffRowKind.deleted &&
            row.originalLine != null &&
            inlineOriginalLines.contains(row.originalLine)))
          row,
    ];

    final List<_UnchangedRun> runs = hideUnchangedRegions
        ? _unchangedRuns(base, contextLineCount, minimumLineCount)
        : const <_UnchangedRun>[];
    final _CollapsedDisplay collapsed = _collapseRows(
      base,
      runs,
      expanded,
      revealed,
      persistentCollapseControl: persistentCollapseControl,
      compactMode: compactMode,
    );
    final List<DiffRow> display = collapsed.rows;
    final List<DiffCollapsedBand> bands = collapsed.bands;

    final List<InlineDeletedCodeZone> zones = _inlineDeletedCodeZones(
      display,
      inlineChange,
    );

    final List<String> text = <String>[];
    final List<int> lineNumbers = <int>[];
    final Map<int, int> originalToDisplay = <int, int>{};
    final Map<int, int> modifiedToDisplay = <int, int>{};

    for (int index = 0; index < display.length; index++) {
      final DiffRow row = display[index];
      final int displayLine = index + 1;
      if (row.originalLine != null) {
        text.add(originalSource[row.originalLine! - 1]);
      } else if (row.modifiedLine != null) {
        text.add(
          inlineTextByModifiedLine[row.modifiedLine!]?.text ??
              modifiedSource[row.modifiedLine! - 1],
        );
      } else {
        text.add('');
      }
      // `inlineViewHideOriginalLineNumbers` (upstream: the original editor has
      // width 0 in the inline layout): removed rows show original line numbers,
      // so hide those numbers. Modified/inserted rows keep their modified
      // numbers.
      final bool hideDeletedLineNumber =
          hideOriginalLineNumbers && row.kind == DiffRowKind.deleted;
      lineNumbers.add(
        hideDeletedLineNumber
            ? 0
            : row.kind == DiffRowKind.deleted
            ? (row.originalLine ?? 0)
            : (row.modifiedLine ?? row.originalLine ?? 0),
      );
      if (row.originalLine != null) {
        originalToDisplay[row.originalLine!] = displayLine;
      }
      if (row.modifiedLine != null) {
        modifiedToDisplay[row.modifiedLine!] = displayLine;
      }
    }

    final List<EditorDecoration> decorations = <EditorDecoration>[];
    int Function(int line, int column)? inlineColumnShift;
    if (inlineTextByModifiedLine.isNotEmpty) {
      inlineColumnShift = (int line, int column) =>
          inlineTextByModifiedLine[line]?.shift(column) ?? 0;
    }
    for (int changeIndex = 0; changeIndex < changes.length; changeIndex++) {
      final DetailedLineRangeMapping change = changes[changeIndex];
      final bool useInlineDiff = inlineChange[changeIndex];
      if (change.original.length > 0) {
        final int start =
            originalToDisplay[change.original.startLineNumber] ?? 0;
        final int end =
            originalToDisplay[change.original.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          decorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.removedLine,
            ),
          );
          _addLineBorders(
            originalSource,
            originalToDisplay,
            change.original,
            theme.removedTextBorder,
            decorations,
          );
        }
      }
      if (change.modified.length > 0) {
        final int start =
            modifiedToDisplay[change.modified.startLineNumber] ?? 0;
        final int end =
            modifiedToDisplay[change.modified.endLineNumberExclusive - 1] ?? 0;
        if (start > 0 && end > 0) {
          decorations.add(
            EditorDecoration.line(
              range: Range(start, 1, end, 1),
              color: theme.insertedLine,
            ),
          );
          _addLineBorders(
            modifiedSource,
            modifiedToDisplay,
            change.modified,
            theme.insertedTextBorder,
            decorations,
            columnShift: useInlineDiff ? inlineColumnShift : null,
          );
        }
      }
      for (final RangeMapping mapping
          in change.innerChanges ?? const <RangeMapping>[]) {
        _addInline(
          mapping.originalRange,
          originalSource,
          originalToDisplay,
          theme.removedText,
          theme.removedTextBorder,
          decorations,
          showEmptyDecorations: showEmptyDecorations,
        );
        _addInline(
          mapping.modifiedRange,
          modifiedSource,
          modifiedToDisplay,
          theme.insertedText,
          theme.insertedTextBorder,
          decorations,
          // 1:1: `diffEditorDecorations.ts` only paints the empty-range marker
          // while `!useInlineDiff`.
          showEmptyDecorations: showEmptyDecorations && !useInlineDiff,
          columnShift: useInlineDiff ? inlineColumnShift : null,
        );
      }
    }

    // The injected deleted text of the true-inline rendering carries the
    // upstream `inline-deleted-text` background (`diffEditorDecorations.ts`:
    // `inlineClassName: 'inline-deleted-text'`, whose stylesheet rule is
    // `background-color: diffEditor.removedTextBackground` plus
    // `text-decoration: line-through` — the fill is painted, the strike-through
    // is the documented deviation above).
    for (final MapEntry<int, _TrueInlineLineText> entry
        in inlineTextByModifiedLine.entries) {
      final int? displayLine = modifiedToDisplay[entry.key];
      if (displayLine == null) continue;
      for (final ({int startColumn, int endColumn}) segment
          in entry.value.removedSegments) {
        decorations.add(
          EditorDecoration.inline(
            range: Range(
              displayLine,
              segment.startColumn,
              displayLine,
              segment.endColumn,
            ),
            color: theme.removedText,
          ),
        );
      }
    }

    return UnifiedDiffRender(
      rows: display,
      text: text,
      lineNumbers: lineNumbers,
      decorations: decorations,
      collapsedBands: bands,
      inlineDeletedCodeZones: zones,
      hiddenModifiedRanges: collapsed.hiddenModifiedRanges,
    );
  }

  /// The inline deleted-code view zones of [display].
  ///
  /// 1:1: `diffEditorViewZones.ts` pushes one modified-pane view zone per
  /// alignment whose diff columns satisfy
  /// `!useTrueInlineDiffRendering || !allowsTrueInlineDiffRendering(a.diff)`
  /// *and* whose original range is non-empty (`if (!a.originalRange.isEmpty)`).
  /// The zone is anchored `afterLineNumber: a.modifiedRange.startLineNumber - 1`
  /// and its content is `renderLines` over the original model's deleted lines.
  ///
  /// The port materialises those lines as deleted display rows, so a zone
  /// groups the deleted rows of one change; it keeps the anchor, the height in
  /// lines, the margin's original line numbers and the copy payload.
  List<InlineDeletedCodeZone> _inlineDeletedCodeZones(
    List<DiffRow> display,
    List<bool> inlineChange,
  ) {
    final List<InlineDeletedCodeZone> zones = <InlineDeletedCodeZone>[];
    for (int changeIndex = 0; changeIndex < changes.length; changeIndex++) {
      final DetailedLineRangeMapping change = changes[changeIndex];
      // `useTrueInlineDiffRendering && allowsTrueInlineDiffRendering(a.diff)`
      // renders the deleted text inline instead of as a deleted-code zone.
      if (inlineChange[changeIndex]) continue;
      // A pure insertion has no deleted code: upstream skips the zone when
      // `a.originalRange.isEmpty`.
      if (change.original.isEmpty) continue;
      final int start = change.original.startLineNumber;
      final int endExclusive = change.original.endLineNumberExclusive;

      final List<int> rows = <int>[];
      final List<int> lineNumbers = <int>[];
      final List<String> lines = <String>[];
      for (int row = 0; row < display.length; row++) {
        final bool inZone =
            display[row].kind == DiffRowKind.deleted &&
            display[row].originalLine != null &&
            display[row].originalLine! >= start &&
            display[row].originalLine! < endExclusive;
        if (!inZone) continue;
        final int originalLine = display[row].originalLine!;
        if (originalLine > originalSource.length) continue;
        rows.add(row);
        lineNumbers.add(originalLine);
        lines.add(originalSource[originalLine - 1]);
      }
      if (rows.isEmpty) continue;
      zones.add(
        InlineDeletedCodeZone(
          changeIndex: changeIndex,
          // 1:1: `afterLineNumber: a.modifiedRange.startLineNumber - 1`.
          afterModifiedLine: change.modified.startLineNumber - 1,
          afterDisplayLine: rows.first,
          displayRows: rows,
          originalStartLine: lineNumbers.first,
          originalLineNumbers: lineNumbers,
          lines: lines,
          // 1:1: `inlineDiffDeletedCodeMargin.ts` `isDeletion = _diff.modified.isEmpty`.
          isDeletion: change.modified.isEmpty,
        ),
      );
    }
    return zones;
  }

  void _addInline(
    Range range,
    List<String> source,
    Map<int, int> lineToDisplay,
    Color color,
    Color? borderColor,
    List<EditorDecoration> out, {
    bool showEmptyDecorations = true,
    int Function(int line, int column)? columnShift,
  }) {
    // 1:1: `components/diffEditorDecorations.ts` picks the empty-decoration
    // options for an empty inner range:
    //
    // ```ts
    // options: (i.originalRange.isEmpty() && showEmptyDecorations)
    //   ? diffDeleteDecorationEmpty : diffDeleteDecoration
    // ```
    //
    // `diffDeleteDecorationEmpty` / `diffAddDecorationEmpty`
    // (`registrations.contribution.ts`) are the ordinary `char-delete` /
    // `char-insert` options plus the `diff-range-empty` class, whose stylesheet
    // rule (`style.css`) is a 3px `border-left` in the corresponding text
    // background colour (and `margin-left: -1px` for the deleted side). An
    // empty range with the *ordinary* decoration paints nothing, because a
    // zero-width range has no glyphs to fill.
    //
    // The port has no zero-width "border-left" decoration primitive; the
    // existing [EditorDecoration.anchor] kind (`selection-anchor`: a 2px
    // vertical bar at a collapsed position) is the closest available shape. The
    // port therefore paints a 2px bar at the change boundary instead of the
    // upstream 3px border (documented deviation: 3px → 2px, no -1px offset).
    if (range.isEmptyRange()) {
      if (!showEmptyDecorations) return;
      final int? emptyDisplayLine = lineToDisplay[range.startLineNumber];
      if (emptyDisplayLine == null) return;
      out.add(
        EditorDecoration.anchor(
          range: Range(
            emptyDisplayLine,
            range.startColumn,
            emptyDisplayLine,
            range.startColumn,
          ),
          color: color,
        ),
      );
      return;
    }

    final int startLine = range.startLineNumber;
    final int endLine = range.endLineNumber;

    for (int line = startLine; line <= endLine; line++) {
      final int? displayLine = lineToDisplay[line];
      if (displayLine == null) continue;

      final int max = source[line - 1].length + 1;
      final int startColumn = math.min(
        math.max(line == startLine ? range.startColumn : 1, 1),
        max,
      );
      final int endColumn = math.min(
        math.max(line == endLine ? range.endColumn : max, 1),
        max,
      );
      // `useTrueInlineView`: the deleted text injected before this range shifts
      // its display columns (upstream places the `before` content in front of
      // `i.modifiedRange`, so the modified text moves right).
      final int shift = columnShift?.call(line, startColumn) ?? 0;
      final int start = startColumn + shift;
      final int end = endColumn + shift;
      if (end <= start) continue;

      out.add(
        EditorDecoration.inline(
          range: Range(displayLine, start, displayLine, end),
          color: color,
        ),
      );
      if (borderColor != null) {
        // Upstream `.char-insert` / `.char-delete` carry
        // `border: 1px solid diffEditor.*TextBorder` in addition to the text
        // background (HC themes paint that outline). `EditorDecoration.inline`
        // has no outline, so the diff model emits a transparent-fill
        // `bracketMatch` (the existing fill + 1px outline primitive) over the
        // same range. See [SemiDiffTheme.insertedTextBorder].
        out.add(
          EditorDecoration.bracketMatch(
            range: Range(displayLine, start, displayLine, end),
            color: transparentDiffDecoration,
            borderColor: borderColor,
          ),
        );
      }
    }
  }

  /// Upstream `.line-insert` / `.line-delete` get
  /// `border: 1px solid diffEditor.*TextBorder` in HC themes. The diff model
  /// outlines the line's text (the content decoration layer cannot draw a
  /// full-width outline); `null` [borderColor] emits nothing.
  void _addLineBorders(
    List<String> source,
    Map<int, int> lineToDisplay,
    LineRange range,
    Color? borderColor,
    List<EditorDecoration> out, {
    int Function(int line, int column)? columnShift,
  }) {
    if (borderColor == null) return;
    for (
      int modelLine = range.startLineNumber;
      modelLine < range.endLineNumberExclusive;
      modelLine++
    ) {
      final int? displayLine = lineToDisplay[modelLine];
      if (displayLine == null) continue;
      // A whole-line range's end column is exclusive; an empty line has
      // `lineMaxColumn == 1`, so use 2 to keep a visible 1-character outline.
      final int rawEndColumn = math.max(2, source[modelLine - 1].length + 1);
      final int endColumn =
          rawEndColumn + (columnShift?.call(modelLine, rawEndColumn) ?? 0);
      out.add(
        EditorDecoration.bracketMatch(
          range: Range(displayLine, 1, displayLine, endColumn),
          color: transparentDiffDecoration,
          borderColor: borderColor,
        ),
      );
    }
  }

  /// Runs of unchanged rows that can be collapsed.
  ///
  /// 1:1: `UnchangedRegion.fromDiffs` — keep `context` rows at the ends that
  /// touch a change (or the document edge), and collapse the middle when it is at
  /// least `minimum` rows long.
  static List<_UnchangedRun> _unchangedRuns(
    List<DiffRow> rows,
    int context,
    int minimum,
  ) {
    return <_UnchangedRun>[
      for (final DiffUnchangedRun run in computeDiffUnchangedRuns(
        rows,
        contextLineCount: context,
        minimumLineCount: minimum,
      ))
        _UnchangedRun(
          run.id,
          run.hiddenStartRow,
          run.hiddenEndRowExclusive,
        ),
    ];
  }

  /// Builds a band, recording the source line ranges it hides.
  ///
  /// The rows of an unchanged run pair one original line with one modified
  /// line; the first and last still-hidden model lines of each side give the
  /// hidden ranges. This mirrors `UnchangedRegion.getHiddenOriginalRange` /
  /// `getHiddenModifiedRange` in upstream `diffEditorViewModel.ts`, including
  /// the way [DiffCollapseReveal] trims the top/bottom of the hidden range.
  ///
  /// [hiddenStart] / [hiddenEnd] are the row indices of the still-hidden middle
  /// (after a partial reveal); they default to the whole run.
  static DiffCollapsedBand _bandForRun(
    List<DiffRow> rows,
    _UnchangedRun run,
    int displayRowIndex, {
    int? hiddenStart,
    int? hiddenEnd,
    int revealedTop = 0,
    int revealedBottom = 0,
    bool fullyRevealed = false,
    bool compact = false,
  }) {
    final int middleStart = hiddenStart ?? run.hiddenStart;
    final int middleEnd = hiddenEnd ?? run.hiddenEnd;
    if (fullyRevealed) {
      // Persistent "Collapse unchanged lines" control (upstream compact
      // variant): no lines are hidden; the empty ranges are anchored at the
      // first previously-hidden row so breadcrumbs query nothing.
      int? originalLine;
      int? modifiedLine;
      if (middleStart < rows.length) {
        originalLine = rows[middleStart].originalLine;
        modifiedLine = rows[middleStart].modifiedLine;
      }
      return DiffCollapsedBand(
        displayRowIndex: displayRowIndex,
        hiddenLineCount: 0,
        expandId: run.id,
        hiddenOriginalRange: originalLine == null
            ? null
            : LineRange(originalLine, originalLine),
        hiddenModifiedRange: modifiedLine == null
            ? null
            : LineRange(modifiedLine, modifiedLine),
        revealedTop: revealedTop,
        revealedBottom: revealedBottom,
        fullyRevealed: true,
      );
    }
    int? originalStart;
    int? originalEnd;
    int? modifiedStart;
    int? modifiedEnd;
    for (int index = middleStart; index < middleEnd; index++) {
      final DiffRow row = rows[index];
      final int? originalLine = row.originalLine;
      if (originalLine != null) {
        originalStart ??= originalLine;
        originalEnd = originalLine;
      }
      final int? modifiedLine = row.modifiedLine;
      if (modifiedLine != null) {
        modifiedStart ??= modifiedLine;
        modifiedEnd = modifiedLine;
      }
    }
    return DiffCollapsedBand(
      displayRowIndex: displayRowIndex,
      hiddenLineCount: middleEnd - middleStart,
      expandId: run.id,
      hiddenOriginalRange: originalStart == null || originalEnd == null
          ? null
          : LineRange(originalStart, originalEnd + 1),
      hiddenModifiedRange: modifiedStart == null || modifiedEnd == null
          ? null
          : LineRange(modifiedStart, modifiedEnd + 1),
      revealedTop: revealedTop,
      revealedBottom: revealedBottom,
      compact: compact,
    );
  }

  /// Expands [rows] into display rows, replacing runs that are not fully
  /// revealed with their visible top, a band, and their visible bottom.
  ///
  /// Mirrors upstream `UnchangedRegion.getHiddenOriginalRange` /
  /// `getHiddenModifiedRange` + the `setHiddenAreas` view zones: the top and
  /// bottom revealed rows are ordinary rows around the band, so both panes
  /// keep the exact same row list and stay aligned.
  static _CollapsedDisplay _collapseRows(
    List<DiffRow> rows,
    List<_UnchangedRun> runs,
    Set<int> expanded,
    Map<int, DiffCollapseReveal> revealed, {
    bool persistentCollapseControl = false,
    bool compactMode = false,
  }) {
    final Map<int, _UnchangedRun> collapseAt = <int, _UnchangedRun>{};
    final Map<int, DiffCollapseReveal> windowAt = <int, DiffCollapseReveal>{};
    // Collapsed runs rendered as the compact overlay (`compactMode`).
    final bool compact = compactMode && !persistentCollapseControl;
    final Set<int> hiddenWithoutBand = <int>{};
    // Fully revealed runs that keep a "Collapse unchanged lines" control at
    // the start of where the hidden window was.
    final Map<int, _UnchangedRun> persistentAt = <int, _UnchangedRun>{};
    for (int index = 0; index < runs.length; index++) {
      final _UnchangedRun run = runs[index];
      final int hiddenCount = run.hiddenEnd - run.hiddenStart;
      if (expanded.contains(run.id)) {
        if (persistentCollapseControl) {
          persistentAt[run.hiddenStart] = run;
        }
        continue;
      }
      final DiffCollapseReveal? request = revealed[run.id];
      final int top = request == null ? 0 : request.top.clamp(0, hiddenCount);
      final int bottom = request == null
          ? 0
          : request.bottom.clamp(0, hiddenCount - top);
      if (top + bottom >= hiddenCount) {
        if (persistentCollapseControl) {
          persistentAt[run.hiddenStart] = run;
        }
        continue;
      }
      collapseAt[run.hiddenStart] = run;
      windowAt[run.hiddenStart] = DiffCollapseReveal(top: top, bottom: bottom);
      if (compact && (index == 0 || index == runs.length - 1)) {
        hiddenWithoutBand.add(run.hiddenStart);
      }
    }

    final List<DiffRow> display = <DiffRow>[];
    final List<DiffCollapsedBand> bands = <DiffCollapsedBand>[];
    final List<LineRange> hiddenModifiedRanges = <LineRange>[];
    int i = 0;
    while (i < rows.length) {
      final _UnchangedRun? expandedRun = persistentAt[i];
      if (expandedRun != null) {
        bands.add(
          _bandForRun(
            rows,
            expandedRun,
            display.length,
            hiddenStart: expandedRun.hiddenStart,
            hiddenEnd: expandedRun.hiddenStart,
            fullyRevealed: true,
          ),
        );
        display.add(rows[i]);
        i++;
        continue;
      }
      final _UnchangedRun? run = collapseAt[i];
      final DiffCollapseReveal? window = windowAt[i];
      if (run != null && window != null) {
        for (int k = 0; k < window.top; k++) {
          display.add(rows[run.hiddenStart + k]);
        }
        final int hiddenStart = run.hiddenStart + window.top;
        final int hiddenEnd = run.hiddenEnd - window.bottom;
        final DiffCollapsedBand band = _bandForRun(
          rows,
          run,
          display.length,
          hiddenStart: hiddenStart,
          hiddenEnd: hiddenEnd,
          revealedTop: window.top,
          revealedBottom: window.bottom,
          compact: compact,
        );
        if (band.hiddenModifiedRange case final LineRange range) {
          hiddenModifiedRanges.add(range);
        }
        if (!hiddenWithoutBand.contains(i)) {
          bands.add(band);
          display.add(const DiffRow(null, null, DiffRowKind.collapsed));
        }
        for (int k = hiddenEnd; k < run.hiddenEnd; k++) {
          display.add(rows[k]);
        }
        i = run.hiddenEnd;
      } else {
        display.add(rows[i]);
        i++;
      }
    }
    return _CollapsedDisplay(
      rows: display,
      bands: bands,
      hiddenModifiedRanges: hiddenModifiedRanges,
    );
  }
}

class _UnchangedRun {
  const _UnchangedRun(this.id, this.hiddenStart, this.hiddenEnd);

  final int id;
  final int hiddenStart;
  final int hiddenEnd;
}

class _CollapsedDisplay {
  const _CollapsedDisplay({
    required this.rows,
    required this.bands,
    required this.hiddenModifiedRanges,
  });

  final List<DiffRow> rows;
  final List<DiffCollapsedBand> bands;
  final List<LineRange> hiddenModifiedRanges;
}

/// One deleted-text chunk of the true-inline rendering.
///
/// 1:1: `diffEditorDecorations.ts` pushes a `deleted-text` decoration per inner
/// change: `before: { content: model.original.getValueInRange(i.originalRange) }`
/// attached at `i.modifiedRange`. The chunk's [column] is that range's start
/// column on the modified line, i.e. the display column the deleted text is
/// inserted *before*.
class _InlineDeletedChunk {
  const _InlineDeletedChunk({required this.column, required this.text});

  final int column;
  final String text;
}

/// The true-inline rendering of one modified model line: the line text with
/// the deleted chunks injected, the injected display segments (painted with the
/// `inline-deleted-text` background) and the column mapping used to shift the
/// ordinary inserted-text decorations.
class _TrueInlineLineText {
  _TrueInlineLineText(
    this.modifiedLineText, {
    required List<_InlineDeletedChunk> chunks,
  }) {
    final List<_InlineDeletedChunk> ordered =
        List<_InlineDeletedChunk>.of(chunks)..sort(
          (_InlineDeletedChunk a, _InlineDeletedChunk b) =>
              a.column.compareTo(b.column),
        );
    final String source = modifiedLineText;
    final StringBuffer buffer = StringBuffer();
    int sourceCursor = 0;
    int injected = 0;
    for (final _InlineDeletedChunk chunk in ordered) {
      final int column = math.min(math.max(chunk.column - 1, 0), source.length);
      if (column > sourceCursor) {
        buffer.write(source.substring(sourceCursor, column));
        sourceCursor = column;
      }
      final int startColumn = sourceCursor + injected + 1;
      buffer.write(chunk.text);
      injected += chunk.text.length;
      _chunkLengths.add((column: chunk.column, length: chunk.text.length));
      _removedSegments.add((
        startColumn: startColumn,
        endColumn: startColumn + chunk.text.length,
      ));
    }
    buffer.write(source.substring(sourceCursor));
    text = buffer.toString();
  }

  /// The display-row text: modified source with the deleted chunks injected.
  late final String text;

  /// The injected chunks' display column ranges (1-based, end exclusive).
  final List<({int startColumn, int endColumn})> _removedSegments =
      <({int startColumn, int endColumn})>[];

  /// `(modelColumn, length)` for every injected chunk, used by [shift].
  final List<({int column, int length})> _chunkLengths =
      <({int column, int length})>[];

  /// The original (injected) modified line text.
  final String modifiedLineText;

  /// Display columns of the injected deleted chunks.
  List<({int startColumn, int endColumn})> get removedSegments =>
      _removedSegments;

  /// How many characters the display text is shifted at [column]: the total
  /// length of every chunk injected at or before that model column.
  int shift(int column) {
    int total = 0;
    for (final ({int column, int length}) chunk in _chunkLengths) {
      if (chunk.column <= column) total += chunk.length;
    }
    return total;
  }
}
