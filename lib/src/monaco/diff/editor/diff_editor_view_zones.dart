// The side-by-side diff editor's **editor-space projection**.
//
// 1:1 reference: VS Code `bfbf12b35b9` (1.148.0),
// `src/vs/editor/browser/widget/diffEditor/components/diffEditorViewZones/diffEditorViewZones.ts`
// and `features/hideUnchangedRegionsFeature.ts`.
//
// Upstream does **not** put both panes in one synthetic document. `DiffEditorWidget`
// composes two inner `CodeEditorWidget`s and keeps them aligned with:
//
//   * **alignment view zones** — for every diff mapping whose two sides have a
//     different height, a `diagonal-fill` placeholder zone is inserted on the
//     shorter side (`diffEditorViewZones.ts`):
//
//     ```ts
//     const delta = a.modifiedHeightInPx - a.originalHeightInPx;
//     if (delta > 0) {
//       origViewZones.push({ afterLineNumber: a.originalRange.endLineNumberExclusive - 1,
//                            domNode: createFakeLinesDiv(), heightInPx: delta,
//                            showInHiddenAreas: true, suppressMouseDown: true });
//     } else {
//       modViewZones.push({ afterLineNumber: a.modifiedRange.endLineNumberExclusive - 1,
//                           domNode: createFakeLinesDiv(), heightInPx: -delta, ... });
//     }
//     ```
//
//     (`createFakeLinesDiv` is a `diagonal-fill` div, i.e. `diffEditor.diagonalFill`);
//   * **hidden areas** — collapsed unchanged regions are removed from each editor's
//     projection (`hideUnchangedRegionsFeature.ts`:
//     `original.setHiddenAreas(regions.map(r => r.getHiddenOriginalRange()))`,
//     `modified.setHiddenAreas(regions.map(r => r.getHiddenModifiedRange()))`);
//   * **placeholder zones for the "N hidden lines" band** — a zone of height `24`
//     (band), `12` (compact overlay) or `40` (`compactControl` disclosure variant)
//     anchored after the line above the hidden window
//     (`new PlaceholderViewZone(d, compactControl ? 40 : 24)`);
//   * **model decorations** — `diffEditorDecorations.ts` decorates the mappings'
//     model ranges directly (`m.lineRangeMapping.original/modified`,
//     `m.lineRangeMapping.innerChanges`), never display rows.
//
// This file is the port's equivalent: it turns a [DiffModel] plus the collapse /
// reveal state into the per-pane data an editor-backed `DiffEditorPane` needs:
// spacer zones, hidden ranges, band zones, model-space decorations and the margin
// sign lines. It is pure data (no widgets), so it can be tested without a
// `WidgetTester`.
//
// Units note: upstream works in pixels (`modifiedHeightInPx`); the port's panes use
// one fixed [lineHeight] for every row (`allowVariableLineHeights: false` upstream
// and no wrap in the side-by-side layout), so a mapping's height is
// `lineCount * lineHeight` and the spacer height is `lineCountDelta * lineHeight`.

import 'dart:ui' show Color;

import '../../editor_view/editor_decoration.dart';
import '../../textbuffer/range.dart';
import '../line_range.dart';
import '../range_mapping.dart';
import 'diff_theme.dart';
import 'diff_unchanged_runs.dart';
import 'diff_view_model.dart';

// The predicates' upstream file is `diffEditorViewZones.ts`; they live in
// `diff_true_inline.dart` to keep the import graph acyclic (see that file).
export 'diff_true_inline.dart'
    show allowsTrueInlineDiffRendering, rangeIsSingleLine;

/// Height in px of a collapsed band's placeholder zone.
///
/// 1:1: `hideUnchangedRegionsFeature.ts` `new PlaceholderViewZone(d, compactControl ? 40 : 24)`.
const double diffCollapsedBandHeight = 24;

/// Height in px of the `compactControl` disclosure variant's placeholder zone
/// (`new PlaceholderViewZone(d, compactControl ? 40 : 24)`).
const double diffCollapsedControlBandHeight = 40;

/// Height in px of the compact overlay (`new PlaceholderViewZone(d, 12)`).
const double diffCompactOverlayHeight = 12;

/// One alignment spacer zone (upstream `diffEditorViewZones.ts` side-by-side branch).
///
/// The zone sits *after* [afterModelLine] on the **shorter** pane and reserves
/// [heightPx], so the panes stay row-aligned. `afterModelLine == 0` places it before
/// view line 1 (`ViewZoneSpec.afterModelLine` semantics).
class DiffSpacerZone {
  const DiffSpacerZone({
    required this.afterModelLine,
    required this.heightPx,
    required this.changeIndex,
  });

  /// Model line the zone is anchored after; `0` means "before line 1".
  final int afterModelLine;

  /// Height of the missing rows (`|original - modified| * lineHeight`).
  final double heightPx;

  /// Index into `DiffModel.changes` that produced this spacer (diagnostics/tests).
  final int changeIndex;

  @override
  String toString() =>
      'DiffSpacerZone(after: $afterModelLine, height: $heightPx, change: $changeIndex)';
}

/// One collapsed-band placeholder zone plus the band data it renders.
class DiffBandZone {
  const DiffBandZone({
    required this.afterModelLine,
    required this.heightPx,
    required this.band,
  });

  /// Model line the zone is anchored after; `0` means "before line 1".
  final int afterModelLine;

  /// `24` (band), `40` (persistent control) or `12` (compact overlay).
  final double heightPx;

  /// The band's semantics (`UnchangedRegion` hidden ranges / counts / expansion id).
  final DiffCollapsedBand band;

  @override
  String toString() =>
      'DiffBandZone(after: $afterModelLine, height: $heightPx, band: $band)';
}

/// Everything one side-by-side pane needs from the diff model.
///
/// All ranges and decorations are in **model coordinates**, matching upstream:
/// the pane renders the real document through its inner editor, so there is no
/// display-row remapping.
class DiffEditorProjection {
  const DiffEditorProjection({
    required this.spacers,
    required this.bands,
    required this.hiddenRanges,
    required this.decorations,
    required this.signLines,
  });

  /// Alignment zones (`diagonal-fill` escape space) for the shorter side.
  final List<DiffSpacerZone> spacers;

  /// Placeholder zones for collapsed unchanged regions.
  final List<DiffBandZone> bands;

  /// Hidden model ranges (`setHiddenAreas` / `ViewModel.setCollapsedRegions`),
  /// `[start, endExclusive)` like [LineRange].
  final List<LineRange> hiddenRanges;

  /// Model-space decorations (`diffEditorDecorations.ts`).
  final List<EditorDecoration> decorations;

  /// Model lines that carry the margin sign (`+` / `−`, upstream
  /// `linesDecorationsClassName: 'add-sign'` / `'delete-sign'`).
  final Set<int> signLines;

  @override
  String toString() =>
      'DiffEditorProjection(spacers: ${spacers.length}, '
      'bands: ${bands.length}, hidden: ${hiddenRanges.length}, '
      'decorations: ${decorations.length}, signs: ${signLines.length})';
}

/// Builds the side-by-side projections for both panes.
///
/// 1:1 reference: `diffEditorViewZones.ts` (`viewZones` derived) for the spacers
/// and `hideUnchangedRegionsFeature.ts` for the hidden ranges + band zones.
({DiffEditorProjection original, DiffEditorProjection modified})
buildDiffEditorSideProjections({
  required DiffModel model,
  required SemiDiffTheme theme,
  required double lineHeight,
  bool hideUnchangedRegions = false,
  int contextLineCount = 3,
  int minimumLineCount = 3,
  Set<int> expanded = const <int>{},
  Map<int, DiffCollapseReveal> revealed = const <int, DiffCollapseReveal>{},
  bool persistentCollapseControl = false,
  bool compactMode = false,
  bool showEmptyDecorations = true,
}) {
  final List<DiffSpacerZone> originalSpacers = <DiffSpacerZone>[];
  final List<DiffSpacerZone> modifiedSpacers = <DiffSpacerZone>[];

  // --- Alignment view zones (`diffEditorViewZones.ts`) ----------------------
  for (int index = 0; index < model.changes.length; index++) {
    final DetailedLineRangeMapping change = model.changes[index];
    final int originalLines = change.original.length;
    final int modifiedLines = change.modified.length;
    if (originalLines == modifiedLines) continue;
    if (modifiedLines > originalLines) {
      // The modified side is taller: pad the original pane.
      originalSpacers.add(
        DiffSpacerZone(
          afterModelLine: _zoneAnchor(change.original.endLineNumberExclusive),
          heightPx: (modifiedLines - originalLines) * lineHeight,
          changeIndex: index,
        ),
      );
    } else {
      modifiedSpacers.add(
        DiffSpacerZone(
          afterModelLine: _zoneAnchor(change.modified.endLineNumberExclusive),
          heightPx: (originalLines - modifiedLines) * lineHeight,
          changeIndex: index,
        ),
      );
    }
  }

  // --- Decorations (`diffEditorDecorations.ts`) -----------------------------
  final List<EditorDecoration> originalDecorations = <EditorDecoration>[];
  final List<EditorDecoration> modifiedDecorations = <EditorDecoration>[];
  final Set<int> originalSigns = <int>{};
  final Set<int> modifiedSigns = <int>{};

  for (final DetailedLineRangeMapping change in model.changes) {
    if (change.original.isEmpty == false) {
      originalDecorations.add(
        EditorDecoration.line(
          range: _wholeLineRange(change.original),
          color: theme.removedLine,
        ),
      );
      _addLineOutlines(
        model.originalSource,
        change.original,
        theme.removedTextBorder,
        originalDecorations,
      );
      for (final int line in _linesOf(change.original)) {
        originalSigns.add(line);
      }
    }
    if (change.modified.isEmpty == false) {
      modifiedDecorations.add(
        EditorDecoration.line(
          range: _wholeLineRange(change.modified),
          color: theme.insertedLine,
        ),
      );
      _addLineOutlines(
        model.modifiedSource,
        change.modified,
        theme.insertedTextBorder,
        modifiedDecorations,
      );
      for (final int line in _linesOf(change.modified)) {
        modifiedSigns.add(line);
      }
    }
    // 1:1: `diffEditorDecorations.ts` only decorates `innerChanges` in the
    // replacement branch (`if (m.modified.isEmpty || m.original.isEmpty)` is
    // the *whole-line* branch; pure insertions/deletions never reach the
    // per-character decorations).
    if (change.original.isEmpty || change.modified.isEmpty) continue;
    for (final RangeMapping mapping
        in change.innerChanges ?? const <RangeMapping>[]) {
      _addInnerChangeDecoration(
        mapping.originalRange,
        model.originalSource,
        theme.removedText,
        theme.removedTextBorder,
        showEmptyDecorations,
        originalDecorations,
      );
      _addInnerChangeDecoration(
        mapping.modifiedRange,
        model.modifiedSource,
        theme.insertedText,
        theme.insertedTextBorder,
        showEmptyDecorations,
        modifiedDecorations,
      );
    }
  }

  // --- Hidden areas + band placeholder zones -------------------------------
  final List<LineRange> hiddenOriginal = <LineRange>[];
  final List<LineRange> hiddenModified = <LineRange>[];
  final List<DiffBandZone> originalBands = <DiffBandZone>[];
  final List<DiffBandZone> modifiedBands = <DiffBandZone>[];

  if (hideUnchangedRegions) {
    final List<DiffUnchangedRun> runs = computeDiffUnchangedRuns(
      model.rows,
      contextLineCount: contextLineCount,
      minimumLineCount: minimumLineCount,
    );
    for (int index = 0; index < runs.length; index++) {
      final DiffUnchangedRun run = runs[index];
      // 1:1: `hideUnchangedRegionsFeature.ts` compact mode only collapses the
      // inner regions (`i === 0 || i === runs.length - 1` stay visible).
      if (compactMode && (index == 0 || index == runs.length - 1)) continue;

      final int hiddenCount = run.hiddenEndRowExclusive - run.hiddenStartRow;
      if (hiddenCount <= 0) continue;

      final DiffCollapseReveal? request = revealed[run.id];
      final int top = request == null
          ? 0
          : request.top.clamp(0, hiddenCount).toInt();
      final int bottom = request == null
          ? 0
          : request.bottom.clamp(0, hiddenCount - top).toInt();
      final bool fullyRevealed =
          expanded.contains(run.id) || top + bottom >= hiddenCount;

      final int hiddenStart = run.hiddenStartRow + top;
      final int hiddenEnd = run.hiddenEndRowExclusive - bottom;
      final double bandHeight = compactMode
          ? diffCompactOverlayHeight
          : (persistentCollapseControl
                ? diffCollapsedControlBandHeight
                : diffCollapsedBandHeight);

      if (fullyRevealed) {
        // The default variant removes the band once the run is fully revealed;
        // the `compactControl` variant keeps a disclosure control where the
        // hidden window was.
        if (!persistentCollapseControl) continue;
        final int? originalLine = _firstLine(
          model.rows,
          run.hiddenStartRow,
          run.hiddenEndRowExclusive,
          originalSide: true,
        );
        final int? modifiedLine = _firstLine(
          model.rows,
          run.hiddenStartRow,
          run.hiddenEndRowExclusive,
          originalSide: false,
        );
        final DiffCollapsedBand band = DiffCollapsedBand(
          displayRowIndex: run.hiddenStartRow,
          hiddenLineCount: 0,
          expandId: run.id,
          hiddenOriginalRange: originalLine == null
              ? null
              : LineRange(originalLine, originalLine),
          hiddenModifiedRange: modifiedLine == null
              ? null
              : LineRange(modifiedLine, modifiedLine),
          revealedTop: top,
          revealedBottom: bottom,
          fullyRevealed: true,
        );
        originalBands.add(
          DiffBandZone(
            afterModelLine: _bandAnchor(originalLine),
            heightPx: bandHeight,
            band: band,
          ),
        );
        modifiedBands.add(
          DiffBandZone(
            afterModelLine: _bandAnchor(modifiedLine),
            heightPx: bandHeight,
            band: band,
          ),
        );
        continue;
      }

      final LineRange? originalRange = _sideRange(
        model.rows,
        hiddenStart,
        hiddenEnd,
        originalSide: true,
      );
      final LineRange? modifiedRange = _sideRange(
        model.rows,
        hiddenStart,
        hiddenEnd,
        originalSide: false,
      );
      if (originalRange != null) hiddenOriginal.add(originalRange);
      if (modifiedRange != null) hiddenModified.add(modifiedRange);

      final DiffCollapsedBand band = DiffCollapsedBand(
        displayRowIndex: hiddenStart,
        hiddenLineCount: hiddenEnd - hiddenStart,
        expandId: run.id,
        hiddenOriginalRange: originalRange,
        hiddenModifiedRange: modifiedRange,
        revealedTop: top,
        revealedBottom: bottom,
        compact: compactMode,
      );
      originalBands.add(
        DiffBandZone(
          afterModelLine: _bandAnchor(originalRange?.startLineNumber),
          heightPx: bandHeight,
          band: band,
        ),
      );
      modifiedBands.add(
        DiffBandZone(
          afterModelLine: _bandAnchor(modifiedRange?.startLineNumber),
          heightPx: bandHeight,
          band: band,
        ),
      );
    }
  }

  return (
    original: DiffEditorProjection(
      spacers: originalSpacers,
      bands: originalBands,
      hiddenRanges: hiddenOriginal,
      decorations: originalDecorations,
      signLines: originalSigns,
    ),
    modified: DiffEditorProjection(
      spacers: modifiedSpacers,
      bands: modifiedBands,
      hiddenRanges: hiddenModified,
      decorations: modifiedDecorations,
      signLines: modifiedSigns,
    ),
  );
}

/// `afterLineNumber` for an alignment zone: the last line of the shorter side's
/// range, i.e. `endLineNumberExclusive - 1`; clamped to `0` = before line 1
/// (`diffEditorViewZones.ts` uses the raw value, and the editor treats `0` as
/// "above the first line").
int _zoneAnchor(int endLineNumberExclusive) {
  final int anchor = endLineNumberExclusive - 1;
  return anchor < 0 ? 0 : anchor;
}

/// `afterLineNumber` for a band zone: the visible line above the hidden window.
int _bandAnchor(int? hiddenStartLine) {
  if (hiddenStartLine == null) return 0;
  final int anchor = hiddenStartLine - 1;
  return anchor < 0 ? 0 : anchor;
}

int? _firstLine(
  List<DiffRow> rows,
  int startRow,
  int endRowExclusive, {
  required bool originalSide,
}) {
  for (int index = startRow; index < endRowExclusive; index++) {
    if (index < 0 || index >= rows.length) continue;
    final int? line = originalSide
        ? rows[index].originalLine
        : rows[index].modifiedLine;
    if (line != null) return line;
  }
  return null;
}

/// The model line range hidden on one side between rows `[startRow, endRowExclusive)`.
LineRange? _sideRange(
  List<DiffRow> rows,
  int startRow,
  int endRowExclusive, {
  required bool originalSide,
}) {
  int? start;
  int? end;
  for (int index = startRow; index < endRowExclusive; index++) {
    if (index < 0 || index >= rows.length) continue;
    final int? line = originalSide
        ? rows[index].originalLine
        : rows[index].modifiedLine;
    if (line == null) continue;
    start ??= line;
    end = line;
  }
  return start == null || end == null ? null : LineRange(start, end + 1);
}

Range _wholeLineRange(LineRange range) =>
    Range(range.startLineNumber, 1, range.endLineNumberExclusive - 1, 1);

Iterable<int> _linesOf(LineRange range) sync* {
  for (
    int line = range.startLineNumber;
    line < range.endLineNumberExclusive;
    line++
  ) {
    yield line;
  }
}

/// 1:1: `diffEditorDecorations.ts` inner-change decoration. An empty range gets
/// the `diff-range-empty` form (`(range.isEmpty() && showEmptyDecorations) ?
/// diffDeleteDecorationEmpty : diffDeleteDecoration`); the port paints it with the
/// existing `anchor` bar (3px `border-left` → 2px bar, documented deviation).
void _addInnerChangeDecoration(
  Range range,
  List<String> source,
  Color color,
  Color? borderColor,
  bool showEmptyDecorations,
  List<EditorDecoration> out,
) {
  if (range.isEmptyRange()) {
    if (!showEmptyDecorations) return;
    if (range.startLineNumber < 1 || range.startLineNumber > source.length) {
      return;
    }
    out.add(
      EditorDecoration.anchor(
        range: Range(
          range.startLineNumber,
          range.startColumn,
          range.startLineNumber,
          range.startColumn,
        ),
        color: color,
      ),
    );
    return;
  }
  out.add(EditorDecoration.inline(range: range, color: color));
  if (borderColor != null) {
    out.add(
      EditorDecoration.bracketMatch(
        range: range,
        color: transparentDiffDecoration,
        borderColor: borderColor,
      ),
    );
  }
}

/// 1:1: HC themes outline `.line-insert` / `.line-delete` with
/// `border: 1px solid diffEditor.*TextBorder`; the port outlines each line's text
/// with the shared `bracketMatch` primitive.
void _addLineOutlines(
  List<String> source,
  LineRange range,
  Color? borderColor,
  List<EditorDecoration> out,
) {
  if (borderColor == null) return;
  for (
    int line = range.startLineNumber;
    line < range.endLineNumberExclusive;
    line++
  ) {
    if (line < 1 || line > source.length) continue;
    final int endColumn = source[line - 1].length + 1;
    out.add(
      EditorDecoration.bracketMatch(
        range: Range(line, 1, line, endColumn < 2 ? 2 : endColumn),
        color: transparentDiffDecoration,
        borderColor: borderColor,
      ),
    );
  }
}
