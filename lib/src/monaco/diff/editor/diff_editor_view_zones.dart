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
//     `m.lineRangeMapping.innerChanges`), never display rows;
//   * **moved-block data** (`features/movedBlocksLinesFeature.ts` +
//     `diffEditorDecorations.ts` moved branch) — one 18 px
//     `PlaceholderViewZone(startLineNumber - 1, 18)` per side per `MovedText`
//     carrying the `MovedBlockOverlayWidget` caption, plus one
//     `blockClassName: 'movedOriginal'/'movedModified'` block decoration per side
//     (see [DiffMovedBlockZone] and [MovedBlockDecoration]).
//   * **compare alignment padding** — while a moved block is selected for
//     comparison (`movedTextToCompare`), the pane whose compared segment starts
//     higher gets one `afterLineNumber: 0` zone of `deltaOrigToMod` px
//     (`diffEditorViewZones.ts:145-164` + `:425-454`), so both compared segments
//     start at the same document offset (see [DiffEditorProjection.topPadding]
//     and `compareAlignmentPadding` in `diff_moved_blocks.dart`).
//
// This file is the port's equivalent: it turns a [DiffModel] plus the collapse /
// reveal state into the per-pane data an editor-backed `DiffEditorPane` needs:
// spacer zones, hidden ranges, band zones, moved-block zones/decorations,
// model-space decorations and the margin sign lines. It is pure data (no
// widgets), so it can be tested without a `WidgetTester`.
//
// Units note: upstream works in pixels (`modifiedHeightInPx`); the port's panes use
// one fixed [lineHeight] for every row (`allowVariableLineHeights: false` upstream
// and no wrap in the side-by-side layout), so a mapping's height is
// `lineCount * lineHeight` and the spacer height is `lineCountDelta * lineHeight`.

import 'dart:math' as math;
import 'dart:ui' show Color;

import '../../editor_view/editor_decoration.dart';
import '../../textbuffer/range.dart';
import '../line_range.dart';
import '../lines_diff_computer.dart' show MovedText;
import '../range_mapping.dart';
import 'diff_moved_blocks.dart';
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

/// One moved-block placeholder zone plus the caption it renders.
///
/// 1:1: `movedBlocksLinesFeature.ts` adds one
/// `new PlaceholderViewZone(constObservable(startLineNumber - 1), 18)` per side
/// and hosts a `MovedBlockOverlayWidget` (`ViewZoneOverlayWidget`) inside it:
///
/// ```ts
/// const movedBlockViewZones = derived(reader => d.movedTexts.map(move => ({
///   move,
///   original: new PlaceholderViewZone(constObservable(move.lineRangeMapping.original.startLineNumber - 1), 18),
///   modified: new PlaceholderViewZone(constObservable(move.lineRangeMapping.modified.startLineNumber - 1), 18),
/// })));
/// ```
///
/// The port's `ViewZoneKind` lives in `editor_view/view_zones.dart` (outside this
/// task's write scope), so the zone is declared as [ViewZoneKind.custom] with the
/// stable id prefix [diffMovedBlockZoneIdPrefix] and this record as its payload;
/// `DiffEditorPane` builds the caption from it. Behaviour is identical: an 18 px
/// zone anchored after `startLineNumber - 1`, `showInHiddenAreas: true`
/// (`PlaceholderViewZone` sets it), no mouse capture (upstream's
/// `suppressMouseDown` is not set for this zone).
class DiffMovedBlockZone {
  const DiffMovedBlockZone({
    required this.index,
    required this.afterModelLine,
    required this.placeholder,
    required this.isOriginal,
  });

  /// Index of this placeholder in the projection's `movedBlocks` list.
  final int index;

  /// `startLineNumber - 1` on this side (`0` = before line 1).
  final int afterModelLine;

  /// The moved block whose overlay text the zone renders.
  final MovedBlockPlaceholder placeholder;

  /// Which inner editor hosts the zone (`MovedBlockOverlayWidget`'s `_kind`).
  final bool isOriginal;

  /// `new PlaceholderViewZone(..., 18)`.
  double get heightPx => movedBlockZoneHeight;

  /// The `MovedBlockOverlayWidget` caption for this side
  /// (`'Code moved to line a-b'` / `'Code moved from line a-b'`, with
  /// `'with changes'` when `move.changes.isNotEmpty`).
  String get text => placeholder.textFor(isOriginal: isOriginal);

  /// Stable zone id, e.g. `diff-moved-block-original-0`.
  String get zoneId =>
      '$diffMovedBlockZoneIdPrefix${isOriginal ? 'original' : 'modified'}-$index';

  @override
  String toString() =>
      'DiffMovedBlockZone($zoneId, after: $afterModelLine, height: $heightPx, '
      'original: $isOriginal, text: $text)';
}

/// Id prefix of the moved-block placeholder zones; `DiffEditorPane` matches it
/// to render the overlay caption (see [DiffMovedBlockZone]).
const String diffMovedBlockZoneIdPrefix = 'diff-moved-block-';

/// One inline deleted-code view zone of the **modified** inner editor.
///
/// 1:1: `diffEditorViewZones.ts`'s `!renderSideBySide` branch pushes
///
/// ```ts
/// modViewZones.push({
///   afterLineNumber: a.modifiedRange.startLineNumber - 1,
///   domNode: deletedCodeDomNode,          // renderLines(original deleted lines)
///   heightInPx: result.heightInLines * modLineHeight,
///   marginDomNode,                        // `.inline-deleted-margin-view-zone`
///   showInHiddenAreas: true,
///   suppressMouseDown: false,
/// });
/// ```
///
/// onto the modified editor, so the inline layout is the modified document plus
/// these zones. [zone] carries the structure computed by
/// `DiffModel.renderUnified` (`UnifiedDiffRender.inlineDeletedCodeZones`); this
/// record adds the pane-side geometry (`heightPx`, zone id) and the
/// `diffDeleteDecoration` char ranges of the zone's lines
/// (`diffEditorViewZones.ts` pushes one `InlineDecoration(i.originalRange.delta(
/// -(a.diff.original.startLineNumber - 1)), diffDeleteDecoration.className)` per
/// inner change).
class DiffDeletedCodeZone {
  const DiffDeletedCodeZone({
    required this.zone,
    required this.lineHeight,
    required this.removedSegments,
    required this.isDeletion,
    this.hideOriginalLineNumbers = false,
  });

  /// The deleted-code zone structure (anchor, original lines, line numbers).
  final InlineDeletedCodeZone zone;

  /// Line height of the modified pane (`modLineHeight`): every zone line is one
  /// wrapped-free row, so `heightInPx = heightInLines * lineHeight`.
  final double lineHeight;

  /// `diffDeleteDecoration` char ranges of the zone's content, keyed by the
  /// zone line's 0-based index (`zone.lineOffset`): the original-side inner
  /// changes of the change that owns the zone, in the zone's own coordinates
  /// (upstream `i.originalRange.delta(-(original.startLineNumber - 1))`).
  final Map<int, List<({int startColumn, int endColumn})>> removedSegments;

  /// 1:1: `inlineDiffDeletedCodeMargin.ts` `const isDeletion =
  /// _diff.modified.isEmpty;` — this change deletes lines only, so the margin
  /// actions are labelled `Copy deleted ...` instead of `Copy changed ...`.
  final bool isDeletion;

  /// `inlineViewHideOriginalLineNumbers`: the port's inline view hides the
  /// deleted line numbers (upstream hides the original editor's strip instead;
  /// see `hideOriginalLineNumbers` on `SemiDiffEditor`).
  final bool hideOriginalLineNumbers;

  /// 1:1: `afterLineNumber: a.modifiedRange.startLineNumber - 1` (`0` = before
  /// the first modified line).
  int get afterModelLine => zone.afterModifiedLine;

  /// 1:1: `heightInPx: result.heightInLines * modLineHeight`.
  double get heightPx => zone.lines.length * lineHeight;

  /// Number of rendered deleted lines (`result.heightInLines`).
  int get heightInLines => zone.lines.length;

  /// Stable zone id, e.g. `diff-deleted-code-0`.
  String get zoneId => '$diffDeletedCodeZoneIdPrefix${zone.changeIndex}';

  @override
  String toString() =>
      'DiffDeletedCodeZone($zoneId, after: $afterModelLine, '
      'height: $heightPx, lines: ${zone.lines.length})';
}

/// Id prefix of the inline deleted-code zones; `DiffEditorPane` matches it to
/// render the deleted lines and their margin (see [DiffDeletedCodeZone]).
const String diffDeletedCodeZoneIdPrefix = 'diff-deleted-code-';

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
    this.movedBlocks = const <MovedBlockPlaceholder>[],
    this.movedBlockZones = const <DiffMovedBlockZone>[],
    this.movedBlockDecorations = const <MovedBlockDecoration>[],
    this.deletedCodeZones = const <DiffDeletedCodeZone>[],
    this.movedTextToCompare,
    this.topPadding = 0,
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

  /// `movedBlocksLinesFeature.ts` `applyViewZones` placeholders: an 18px zone
  /// right before each moved range on this side.
  final List<MovedBlockPlaceholder> movedBlocks;

  /// The moved-block placeholder zones of this side, ready for the pane's zone
  /// builder (`MovedBlockOverlayWidget` caption included).
  ///
  /// 1:1: `movedBlocksLinesFeature.ts` adds one `PlaceholderViewZone` per side
  /// and hosts a `MovedBlockOverlayWidget` inside each; empty when `showMoves`
  /// is off (the widget then passes no placeholders at all).
  final List<DiffMovedBlockZone> movedBlockZones;

  /// `diffEditorDecorations.ts` moved-branch block decorations for this side.
  ///
  /// Upstream pushes one `blockClassName: 'movedOriginal'/'movedModified'`
  /// decoration per `diff.movedTexts` entry (plus `currentMove` for the active
  /// move); the port paints the same 2px outline as a pane overlay because the
  /// port's decoration layer has no block-decoration primitive. Empty when
  /// `showMoves` is off.
  final List<MovedBlockDecoration> movedBlockDecorations;

  /// The inline deleted-code view zones (`!renderSideBySide`,
  /// `diffEditorViewZones.ts`). Empty for a side-by-side pane.
  ///
  /// In the inline layout the projection is the **modified** pane's: the
  /// deleted lines of every change whose original range is non-empty and is not
  /// rendered as true inline text become one zone anchored before the change's
  /// modified lines (see [DiffDeletedCodeZone]).
  final List<DiffDeletedCodeZone> deletedCodeZones;

  /// The compare selection (`diffEditorViewModel.ts` `movedTextToCompare`) this
  /// projection was built for, or `null`.
  ///
  /// When set, `diffEditorDecorations.ts` decorates **only** this move's
  /// `changes` (see [buildDiffEditorSideProjections]); the pane also renders the
  /// `Compare` action of every moved block as checked when it belongs to this
  /// move.
  final MovedText? movedTextToCompare;

  /// Compare alignment padding of this pane in px
  /// (`diffEditorViewZones.ts` `_originalTopPadding` / `_modifiedTopPadding`).
  ///
  /// Non-zero only while a moved block is compared, and then only on the pane
  /// whose compared segment starts higher in the document; the value comes from
  /// `compareAlignmentPadding` (`diff_moved_blocks.dart`). The pane materialises
  /// it as an `afterLineNumber: 0` view zone (`showInHiddenAreas: true`,
  /// `suppressMouseDown: true`, empty content — upstream appends a bare
  /// `document.createElement('div')`, not a `diagonal-fill` placeholder), and
  /// [diffLineTopIncludingZones] counts it for every line ≥ 1, exactly like
  /// upstream's `getTopForLineNumber(line, true)`.
  final double topPadding;

  /// A copy with a different [topPadding]; every other field is shared.
  ///
  /// Used by [buildDiffEditorSideProjections], which measures the padding-free
  /// line tops first and then stamps the computed padding onto the projections.
  DiffEditorProjection copyWith({double? topPadding}) => DiffEditorProjection(
    spacers: spacers,
    bands: bands,
    hiddenRanges: hiddenRanges,
    decorations: decorations,
    signLines: signLines,
    movedBlocks: movedBlocks,
    movedBlockZones: movedBlockZones,
    movedBlockDecorations: movedBlockDecorations,
    deletedCodeZones: deletedCodeZones,
    movedTextToCompare: movedTextToCompare,
    topPadding: topPadding ?? this.topPadding,
  );

  @override
  String toString() =>
      'DiffEditorProjection(spacers: ${spacers.length}, '
      'bands: ${bands.length}, hidden: ${hiddenRanges.length}, '
      'decorations: ${decorations.length}, signs: ${signLines.length}, '
      'moved: ${movedBlockZones.length}, '
      'movedBlocks: ${movedBlockDecorations.length}, '
      'deletedCode: ${deletedCodeZones.length}, '
      'compare: ${movedTextToCompare != null}, topPadding: $topPadding)';
}

/// Builds the side-by-side projections for both panes.
///
/// 1:1 reference: `diffEditorViewZones.ts` (`viewZones` derived) for the spacers
/// and `hideUnchangedRegionsFeature.ts` for the hidden ranges + band zones.
///
/// [alignComparedMove] / [viewportHeight] drive the compare alignment padding
/// (`diffEditorViewZones.ts:425-454`): the padding is computed only when the
/// caller allows it — upstream derives `showMoves = experimental.showMoves &&
/// renderSideBySide` and a compare selection can only be created through a moved
/// block's `Compare` action, which exists only while moves are shown — and
/// [viewportHeight] (the shared panes' measured viewport, `0` when unmeasured)
/// caps it (see the deviation note on `compareAlignmentPadding`).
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
  List<MovedBlockPlaceholder> movedBlocks = const <MovedBlockPlaceholder>[],
  MovedText? movedTextToCompare,
  bool alignComparedMove = true,
  double viewportHeight = 0,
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

  // 1:1: `diffEditorDecorations.ts` wraps the whole mapping loop in
  // `if (!movedTextToCompare) { ... }` — while a moved block is selected for
  // comparison the diff's own decorations disappear and only the compare move's
  // changes are highlighted:
  //
  // ```ts
  // if (movedTextToCompare) {
  //   for (const m of movedTextToCompare.changes) {
  //     const fullRangeOriginal = m.original.toInclusiveRange();
  //     if (fullRangeOriginal) {
  //       originalDecorations.push({ range: fullRangeOriginal,
  //         options: renderIndicators ? diffLineDeleteDecorationBackgroundWithIndicator
  //                                   : diffLineDeleteDecorationBackground });
  //     }
  //     const fullRangeModified = m.modified.toInclusiveRange();
  //     if (fullRangeModified) {
  //       modifiedDecorations.push({ range: fullRangeModified,
  //         options: renderIndicators ? diffLineAddDecorationBackgroundWithIndicator
  //                                   : diffLineAddDecorationBackground });
  //     }
  //     for (const i of m.innerChanges || []) {
  //       originalDecorations.push({ range: i.originalRange, options: diffDeleteDecoration });
  //       modifiedDecorations.push({ range: i.modifiedRange, options: diffAddDecoration });
  //     }
  //   }
  // }
  // ```
  //
  // (`diffLine*DecorationBackground[WithIndicator]` are the `line-delete` /
  // `line-insert` whole-line backgrounds; the indicator variant also carries the
  // `delete-sign` / `insert-sign` margin class, i.e. `renderIndicators`.
  // `diffDeleteDecoration` / `diffAddDecoration` are the plain `char-delete` /
  // `char-insert` classes — unlike the normal branch, the compare branch never
  // uses the `diff-range-empty` variant, so an empty inner range paints
  // nothing.)
  if (movedTextToCompare == null) {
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
  } else {
    for (final DetailedLineRangeMapping change in movedTextToCompare.changes) {
      if (!change.original.isEmpty) {
        originalDecorations.add(
          EditorDecoration.line(
            range: _wholeLineRange(change.original),
            color: theme.removedLine,
          ),
        );
        for (final int line in _linesOf(change.original)) {
          originalSigns.add(line);
        }
      }
      if (!change.modified.isEmpty) {
        modifiedDecorations.add(
          EditorDecoration.line(
            range: _wholeLineRange(change.modified),
            color: theme.insertedLine,
          ),
        );
        for (final int line in _linesOf(change.modified)) {
          modifiedSigns.add(line);
        }
      }
      for (final RangeMapping mapping
          in change.innerChanges ?? const <RangeMapping>[]) {
        // `diffDeleteDecoration` / `diffAddDecoration` (no empty variant).
        if (!mapping.originalRange.isEmptyRange()) {
          originalDecorations.add(
            EditorDecoration.inline(
              range: mapping.originalRange,
              color: theme.removedText,
            ),
          );
        }
        if (!mapping.modifiedRange.isEmptyRange()) {
          modifiedDecorations.add(
            EditorDecoration.inline(
              range: mapping.modifiedRange,
              color: theme.insertedText,
            ),
          );
        }
      }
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

  final DiffEditorProjection originalProjection = DiffEditorProjection(
    spacers: originalSpacers,
    bands: originalBands,
    hiddenRanges: hiddenOriginal,
    decorations: originalDecorations,
    signLines: originalSigns,
    movedBlocks: <MovedBlockPlaceholder>[
      for (final MovedBlockPlaceholder placeholder in movedBlocks) placeholder,
    ],
    movedBlockZones: <DiffMovedBlockZone>[
      for (int index = 0; index < movedBlocks.length; index++)
        DiffMovedBlockZone(
          index: index,
          afterModelLine: movedBlocks[index].afterModelLineFor(
            isOriginal: true,
          ),
          placeholder: movedBlocks[index],
          isOriginal: true,
        ),
    ],
    movedBlockDecorations: <MovedBlockDecoration>[
      for (final MovedBlockPlaceholder placeholder in movedBlocks)
        MovedBlockDecoration(move: placeholder.move, isOriginal: true),
    ],
    movedTextToCompare: movedTextToCompare,
  );
  final DiffEditorProjection modifiedProjection = DiffEditorProjection(
    spacers: modifiedSpacers,
    bands: modifiedBands,
    hiddenRanges: hiddenModified,
    decorations: modifiedDecorations,
    signLines: modifiedSigns,
    movedBlocks: movedBlocks,
    movedBlockZones: <DiffMovedBlockZone>[
      for (int index = 0; index < movedBlocks.length; index++)
        DiffMovedBlockZone(
          index: index,
          afterModelLine: movedBlocks[index].afterModelLineFor(
            isOriginal: false,
          ),
          placeholder: movedBlocks[index],
          isOriginal: false,
        ),
    ],
    movedBlockDecorations: <MovedBlockDecoration>[
      for (final MovedBlockPlaceholder placeholder in movedBlocks)
        MovedBlockDecoration(move: placeholder.move, isOriginal: false),
    ],
    movedTextToCompare: movedTextToCompare,
  );

  // --- Compare alignment padding (`diffEditorViewZones.ts:425-454`) ----------
  // Two passes: the padding-free tops of the compared segments decide the
  // padding (`compareAlignmentPadding`), then the padding is stamped onto the
  // projections, whose line tops (and therefore the moved-block connectors) then
  // include it. This is upstream's `- _originalTopPadding` / `- _modifiedTopPadding`
  // subtraction: the delta is measured on the padding-free geometry, so it is a
  // fixed point instead of reacting to the padding it emits.
  final MovedText? compared = alignComparedMove ? movedTextToCompare : null;
  final ({double originalTopPadding, double modifiedTopPadding}) padding =
      compareAlignmentPadding(
        compare: compared,
        originalLineTop: (int lineNumber) => diffLineTopIncludingZones(
          originalProjection,
          lineNumber,
          lineHeight: lineHeight,
        ),
        modifiedLineTop: (int lineNumber) => diffLineTopIncludingZones(
          modifiedProjection,
          lineNumber,
          lineHeight: lineHeight,
        ),
        lineHeight: lineHeight,
        viewportHeight: viewportHeight,
      );
  return (
    original: originalProjection.copyWith(
      topPadding: padding.originalTopPadding,
    ),
    modified: modifiedProjection.copyWith(
      topPadding: padding.modifiedTopPadding,
    ),
  );
}

/// Builds the **inline** (`renderSideBySide: false`) projection: the modified
/// inner editor's projection plus the deleted-code view zones.
///
/// 1:1 reference: `diffEditorViewZones.ts` — in the inline layout the modified
/// editor renders the real modified model; each change with a non-empty original
/// range contributes one deleted-code view zone instead of rows. The projection
/// therefore carries
///
///   * **no** alignment spacers (the modified document is the only document),
///   * **no** moved-block plumbing (`showMoves = experimental.showMoves &&
///     renderSideBySide`),
///   * the modified side's decorations and margin signs
///     (`diffEditorDecorations.ts`), in modified model coordinates,
///   * the hidden unchanged regions + band placeholder zones of
///     `hideUnchangedRegionsFeature.ts` (`modified.setHiddenAreas(...)`), derived
///     from the unified render's `DiffCollapsedBand`s so the collapse state and
///     every band interaction (`expandId`) are the same as the display-document
///     layout's, and
///   * [DiffDeletedCodeZone]s for `UnifiedDiffRender.inlineDeletedCodeZones`.
///
/// [modified] is the side-by-side modified projection: its `diffEditorDecorations.ts`
/// decorations and margin signs are layout-independent, so the inline pane reuses
/// them (the inline layout just does not materialise the original pane).
DiffEditorProjection buildDiffEditorInlineProjection({
  required DiffModel model,
  required UnifiedDiffRender unified,
  required DiffEditorProjection modified,
  required double lineHeight,
  bool persistentCollapseControl = false,
  bool compactMode = false,
  bool hideOriginalLineNumbers = false,
}) {
  final List<DiffDeletedCodeZone> deletedCodeZones = <DiffDeletedCodeZone>[];
  for (final InlineDeletedCodeZone zone in unified.inlineDeletedCodeZones) {
    final DetailedLineRangeMapping? change =
        zone.changeIndex >= 0 && zone.changeIndex < model.changes.length
        ? model.changes[zone.changeIndex]
        : null;
    deletedCodeZones.add(
      DiffDeletedCodeZone(
        zone: zone,
        lineHeight: lineHeight,
        removedSegments: change == null
            ? const <int, List<({int startColumn, int endColumn})>>{}
            : _deletedZoneSegments(change, zone),
        // 1:1: `isDeletion = _diff.modified.isEmpty`.
        isDeletion: change == null ? false : change.modified.isEmpty,
        hideOriginalLineNumbers: hideOriginalLineNumbers,
      ),
    );
  }
  // `hideUnchangedRegionsFeature.ts`: the inline layout hides the modified side's
  // unchanged ranges (`modified.setHiddenAreas(...)`) and hosts one
  // `PlaceholderViewZone` per region — 24 px (`compactControl ? 40 : 24`), 12 px
  // for the compact overlay. The bands come from the unified render so the
  // collapse/expansion state (`DiffCollapsedBand.expandId`) and every band
  // interaction stay identical to the display-document layout this replaces.
  final List<DiffBandZone> bands = <DiffBandZone>[];
  final List<LineRange> hiddenRanges = <LineRange>[];
  for (final DiffCollapsedBand band in unified.collapsedBands) {
    final LineRange? hidden = band.hiddenModifiedRange;
    final double bandHeight = band.compact
        ? diffCompactOverlayHeight
        : (persistentCollapseControl
              ? diffCollapsedControlBandHeight
              : diffCollapsedBandHeight);
    final int anchor = (hidden?.startLineNumber ?? 1) - 1;
    bands.add(
      DiffBandZone(
        afterModelLine: anchor < 0 ? 0 : anchor,
        heightPx: bandHeight,
        band: band,
      ),
    );
    if (!band.fullyRevealed && hidden != null && hidden.length > 0) {
      hiddenRanges.add(hidden);
    }
  }
  return DiffEditorProjection(
    spacers: const <DiffSpacerZone>[],
    bands: bands,
    hiddenRanges: hiddenRanges,
    decorations: modified.decorations,
    signLines: modified.signLines,
    movedBlocks: const <MovedBlockPlaceholder>[],
    movedBlockZones: const <DiffMovedBlockZone>[],
    movedBlockDecorations: const <MovedBlockDecoration>[],
    deletedCodeZones: deletedCodeZones,
  );
}

/// `diffEditorViewZones.ts`'s per-zone `InlineDecoration`s: every inner change of
/// the deleted change becomes a `char-delete` range on the zone's rendered
/// original lines.
///
/// Upstream computes `i.originalRange.delta(-(a.diff.original.startLineNumber -
/// 1))` against the rendered lines of the zone; the port keeps the same
/// line-relative coordinates, keyed by the zone line's 0-based index.
Map<int, List<({int startColumn, int endColumn})>> _deletedZoneSegments(
  DetailedLineRangeMapping change,
  InlineDeletedCodeZone zone,
) {
  final Map<int, List<({int startColumn, int endColumn})>> out =
      <int, List<({int startColumn, int endColumn})>>{};
  for (final RangeMapping mapping
      in change.innerChanges ?? const <RangeMapping>[]) {
    final Range range = mapping.originalRange;
    if (range.isEmptyRange() || range.startLineNumber > range.endLineNumber) {
      continue;
    }
    for (
      int line = range.startLineNumber;
      line <= range.endLineNumber;
      line++
    ) {
      final int lineOffset = line - zone.originalStartLine;
      if (lineOffset < 0 || lineOffset >= zone.lines.length) continue;
      final int lineLength = zone.lines[lineOffset].length;
      final int startColumn = line == range.startLineNumber
          ? range.startColumn
          : 1;
      final int endColumn = line == range.endLineNumber
          ? range.endColumn
          : lineLength + 1;
      if (endColumn <= startColumn) continue;
      out
          .putIfAbsent(lineOffset, () => <({int startColumn, int endColumn})>[])
          .add((startColumn: startColumn, endColumn: endColumn));
    }
  }
  return out;
}

/// `afterLineNumber` for an alignment zone: the last line of the shorter side's
/// range, i.e. `endLineNumberExclusive - 1`; clamped to `0` = before line 1
/// (`diffEditorViewZones.ts` uses the raw value, and the editor treats `0` as
/// "above the first line").
int _zoneAnchor(int endLineNumberExclusive) {
  final int anchor = endLineNumberExclusive - 1;
  return anchor < 0 ? 0 : anchor;
}

/// `editor.getTopForLineNumber(line, includeViewZones: true)`
/// (`codeEditorWidget.ts:593`) for one side-by-side projection.
///
/// 1:1: `movedBlocksLinesFeature.ts` resolves each connector end with
/// `computeLineStart(range, editor)` over
/// `editor.getTopForLineNumber(line, true)`, i.e. the document-space top of the
/// line **including every view zone anchored above it**. `includeViewZones` is
/// load-bearing here: the feature's own 18px moved-block placeholders (plus the
/// alignment spacers and the collapsed bands) sit above the moved ranges, so a
/// bare `(line - 1) * lineHeight` would drift each connector by the zones above
/// it.
///
/// Model lines removed by a collapsed unchanged region (`setHiddenAreas`) have
/// no row; they resolve to the row count of the visible lines above them, which
/// is the same clamping the editor's view-model-aware `getTopForLineNumber`
/// applies.
double diffLineTopIncludingZones(
  DiffEditorProjection projection,
  int line, {
  required double lineHeight,
}) {
  if (line <= 0) return 0;
  // Visible rows above `line`: every model line above it minus the hidden ones.
  int visibleRows = line - 1;
  for (final LineRange hidden in projection.hiddenRanges) {
    visibleRows -= math.max(
      0,
      math.min(hidden.endLineNumberExclusive, line) - hidden.startLineNumber,
    );
  }
  // The compare alignment padding is a zone anchored `afterLineNumber: 0`, so it
  // sits above line 1 and is part of every line's top (`getTopForLineNumber(line,
  // includeViewZones: true)`).
  double top = projection.topPadding + visibleRows * lineHeight;
  // A zone declared `afterModelLine: N` occupies height between line N and
  // line N + 1, so it counts for every line strictly after N (upstream's
  // `includeViewZones` adds all zones at or above the queried line).
  for (final DiffSpacerZone spacer in projection.spacers) {
    if (spacer.afterModelLine < line) top += spacer.heightPx;
  }
  for (final DiffBandZone band in projection.bands) {
    if (band.afterModelLine < line) top += band.heightPx;
  }
  for (final DiffMovedBlockZone zone in projection.movedBlockZones) {
    if (zone.afterModelLine < line) top += zone.heightPx;
  }
  return top;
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
