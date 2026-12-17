// Moved-blocks lines: layout + geometry for `movedBlocksLinesFeature.ts`.
//
// 1:1 reference: VS Code `bfbf12b35b9`
// `src/vs/editor/browser/widget/diffEditor/features/movedBlocksLinesFeature.ts`.
//
// Upstream renders, between the two inner editors, one SVG connector per
// `MovedText`: a polyline from the middle of the moved range on one side to the
// middle of its new location on the other side, a rectangle in the other
// editor's gutter and an arrow head. Several connectors are spread over up to
// six horizontal *tracks* so overlapping lines stay readable (`LinesLayout`),
// and the connector of the move the cursor currently sits in is highlighted
// (`.currentMove`).
//
// The port keeps the exact same numbers; only the drawing technology differs
// (Flutter `CustomPainter` instead of an SVG element), so this file is the pure,
// widget-free half: `MovedBlocksLayout` (track assignment) and
// `MovedBlocksGeometry` (the polyline/arrow coordinates + the overlay text).
//
// Documented deviations:
//  * upstream reads each editor's `getTopForLineNumber(line, includeViewZones)`
//    plus the editor's own `scrollTop`; the port is given the already resolved
//    per-side line tops and scroll offsets by the widget (`SemiDiffEditor` owns
//    the shared scroll state), which is the same arithmetic.
//  * upstream's `MovedBlockOverlayWidget` is a `ViewZoneOverlayWidget` inside an
//    18px `PlaceholderViewZone`; the port declares the same 18px zone
//    (`DiffMovedBlockZone` / `DiffEditorProjection.movedBlockZones`) and renders
//    the caption from the zone's own builder (`_DiffMovedBlockCaption`), which
//    needs no pointer input. The `Compare` action upstream pushes next to the
//    caption is still a gap (`diffEditor.exitCompareMove`).
//  * upstream paints the moved range with a `blockClassName` block decoration
//    (`BlockDecorations`); the port's decoration layer has no block primitive, so
//    `MovedBlockDecoration` exposes the same geometry (`rect`) and outline colour
//    (`movedBlockOutlineColor`) for the pane's overlay painter.
//  * the upstream `mouseenter`/`mouseleave` hover hooks are commented out
//    upstream too (`TODO@hediet`), so no hover state exists in either port.

import 'dart:math' as math;
import 'dart:ui' show Color, Rect;

import '../line_range.dart';
import '../lines_diff_computer.dart' show MovedText;
import '../offset_range.dart';

/// 1:1: `MovedBlocksLinesFeature.movedCodeBlockPadding`.
const double movedCodeBlockPadding = 4;

/// Horizontal distance between two connector tracks (`movedBlocksLinesFeature.ts`
/// uses `track * 10`).
const double movedBlockTrackSpacing = 10;

/// Padding on both sides of the track area (`const padding = 10`).
const double movedBlockTrackPadding = 10;

/// Maximum number of tracks before connectors start sharing one
/// (`const maxTrackCount = 6`).
const int movedBlockMaxTracks = 6;

/// Height of the gutter rectangle (`const rectHeight = 18`).
const double movedBlockRectHeight = 18;

/// Size of the arrow head (`const arrowHeight = 15` / `arrowWidth = 15`).
const double movedBlockArrowSize = 15;

/// Height of the moved-block placeholder view zone
/// (`new PlaceholderViewZone(..., 18)`).
const double movedBlockZoneHeight = 18;

/// Width of the moved-block outline (`style.css`: `.movedOriginal` /
/// `.movedModified` are `border: 2px solid var(--vscode-diffEditor-move-border)`).
const double movedBlockBorderWidth = 2;

/// `diffEditorDecorations.ts` `blockPadding` of a moved block.
///
/// ```ts
/// originalDecorations.push({ range: ..., options: {
///   description: 'moved',
///   blockClassName: 'movedOriginal' + (m === activeMovedText ? ' currentMove' : ''),
///   blockPadding: [MovedBlocksLinesFeature.movedCodeBlockPadding, 0,
///                  MovedBlocksLinesFeature.movedCodeBlockPadding,
///                  MovedBlocksLinesFeature.movedCodeBlockPadding],
/// }});
/// modifiedDecorations.push({ range: ..., options: {
///   description: 'moved',
///   blockClassName: 'movedModified' + (m === activeMovedText ? ' currentMove' : ''),
///   blockPadding: [4, 0, 4, 4],
/// }});
/// ```
///
/// Both sides are therefore `[top: 4, right: 0, bottom: 4, left: 4]`.
const List<double> movedBlockDecorationPadding = <double>[
  movedCodeBlockPadding,
  0,
  movedCodeBlockPadding,
  movedCodeBlockPadding,
];

/// One moved-block **block decoration** (`diffEditorDecorations.ts` moved branch).
///
/// Upstream decorates the moved range with a *block* decoration: a rectangle
/// that `BlockDecorations` (`viewParts/blockDecorations/blockDecorations.ts`)
/// paints from
///
/// ```ts
/// block.setLeft(this.contentLeft - paddingLeft);
/// block.setWidth(this.contentWidth + paddingLeft + paddingRight);
/// block.setTop(top - ctx.scrollTop - paddingTop);
/// block.setHeight(bottom - top + paddingTop + paddingBottom);
/// ```
///
/// with `top = getVerticalOffsetForLineNumber(startLineNumber, true)` and
/// `bottom = getVerticalOffsetAfterLineNumber(endLineNumber, true)`, and the
/// outline comes from `style.css`:
///
/// ```css
/// .monaco-editor .movedOriginal { border: 2px solid var(--vscode-diffEditor-move-border); }
/// .monaco-editor .movedModified { border: 2px solid var(--vscode-diffEditor-move-border); }
/// .monaco-editor .movedOriginal.currentMove,
/// .monaco-editor .movedModified.currentMove { border: 2px solid var(--vscode-diffEditor-moveActive-border); }
/// ```
///
/// There is **no** background rule for these classes, so a moved block is an
/// outline only — `diffEditor.move.border` is the sole colour key involved (plus
/// `diffEditor.moveActive.border` for the cursor's block). `diffEditorOverview.*`
/// and `diffEditor.unchangedRegion*` do not participate.
class MovedBlockDecoration {
  const MovedBlockDecoration({
    required this.move,
    required this.isOriginal,
  });

  final MovedText move;

  /// Which inner editor paints the block (`movedOriginal` / `movedModified`).
  final bool isOriginal;

  /// The decorated model range (`lineRangeMapping.original/modified`).
  LineRange get range => isOriginal
      ? move.lineRangeMapping.original
      : move.lineRangeMapping.modified;

  /// `blockClassName`: `movedOriginal` / `movedModified`, plus the `currentMove`
  /// class when this is the active move (`m === activeMovedText`).
  String blockClassName({required bool active}) =>
      '${isOriginal ? 'movedOriginal' : 'movedModified'}'
      '${active ? ' currentMove' : ''}';

  /// `blockPadding` = `[top, right, bottom, left]`.
  List<double> get blockPadding => movedBlockDecorationPadding;

  /// The rectangle `BlockDecorations.render` paints for this decoration.
  ///
  /// 1:1: `viewParts/blockDecorations/blockDecorations.ts`:
  ///
  /// ```ts
  /// top = ctx.getVerticalOffsetForLineNumber(decoration.range.startLineNumber, true);
  /// bottom = decoration.range.isEmpty() && !decoration.options.blockDoesNotCollapse
  ///   ? ctx.getVerticalOffsetForLineNumber(decoration.range.startLineNumber, false)
  ///   : ctx.getVerticalOffsetAfterLineNumber(decoration.range.endLineNumber, true);
  /// const [paddingTop, paddingRight, paddingBottom, paddingLeft] = blockPadding;
  /// block.setLeft(this.contentLeft - paddingLeft);
  /// block.setWidth(this.contentWidth + paddingLeft + paddingRight);
  /// block.setTop(top - ctx.scrollTop - paddingTop);
  /// block.setHeight(bottom - top + paddingTop + paddingBottom);
  /// ```
  ///
  /// [lineTop] is the port's `getVerticalOffsetForLineNumber(line, true)`
  /// (`ViewLayout.lineTop`) and [lineBottom] its
  /// `getVerticalOffsetAfterLineNumber(line, true)`
  /// (`ViewLayout.lineBottomIncludingAdjacentZone`); both are in content space,
  /// so [scrollTop] is subtracted like upstream's `ctx.scrollTop`.
  ///
  /// Returns `null` when the range is empty (upstream never decorates an empty
  /// moved range: `toInclusiveRange()` is `null` for one) or when the resulting
  /// rectangle has no area.
  Rect? rect({
    required double Function(int lineNumber) lineTop,
    required double Function(int lineNumber) lineBottom,
    required double scrollTop,
    required double contentLeft,
    required double contentWidth,
  }) {
    final LineRange side = range;
    if (side.isEmpty) return null;
    final List<double> padding = blockPadding;
    final double paddingTop = padding[0];
    final double paddingRight = padding[1];
    final double paddingBottom = padding[2];
    final double paddingLeft = padding[3];
    final double top = lineTop(side.startLineNumber) - scrollTop - paddingTop;
    final double bottom =
        lineBottom(side.endLineNumberExclusive - 1) - scrollTop + paddingBottom;
    final double left = contentLeft - paddingLeft;
    final double width = contentWidth + paddingLeft + paddingRight;
    if (width <= 0 || bottom <= top) return null;
    return Rect.fromLTRB(left, top, left + width, bottom);
  }

  @override
  String toString() =>
      'MovedBlockDecoration(${isOriginal ? 'original' : 'modified'}, $range)';
}

/// The outline colour of a moved block.
///
/// 1:1: `style.css`
///
/// ```css
/// .monaco-editor .movedOriginal { border: 2px solid var(--vscode-diffEditor-move-border); }
/// .monaco-editor .movedModified { border: 2px solid var(--vscode-diffEditor-move-border); }
/// .monaco-editor .movedOriginal.currentMove,
/// .monaco-editor .movedModified.currentMove { border: 2px solid var(--vscode-diffEditor-moveActive-border); }
/// ```
///
/// i.e. `diffEditor.move.border` normally and `diffEditor.moveActive.border` for
/// the move the cursor is inside (`.currentMove`). There is no background rule,
/// so this is the only colour involved.
Color movedBlockOutlineColor({
  required bool active,
  required Color moveBorder,
  required Color moveActiveBorder,
}) => active ? moveActiveBorder : moveBorder;

/// 1:1: `LinesLayout` (`movedBlocksLinesFeature.ts:260-295`).
///
/// Assigns every connector to the first track whose ranges do not strictly
/// intersect it, growing the track count up to [movedBlockMaxTracks]; once that
/// cap is reached the connector goes to the track it overlaps the least
/// (`findMaxIdx` over `intersectWithRangeLength`, so the *first* minimal track
/// wins because `findMaxIdx` keeps the earliest maximum).
class MovedBlocksLayout {
  MovedBlocksLayout._(this._trackCount, this._trackPerLineIdx);

  /// Computes the track assignment for [ranges] (one per connector, in the order
  /// the connectors are rendered).
  static MovedBlocksLayout compute(List<OffsetRange> ranges) {
    final List<OffsetRangeSet> setsPerTrack = <OffsetRangeSet>[];
    final List<int> trackPerLineIdx = <int>[];
    for (final OffsetRange range in ranges) {
      int trackIdx = -1;
      for (int i = 0; i < setsPerTrack.length; i++) {
        if (!setsPerTrack[i].intersectsStrict(range)) {
          trackIdx = i;
          break;
        }
      }
      if (trackIdx == -1) {
        if (setsPerTrack.length >= movedBlockMaxTracks) {
          // `findMaxIdx(setsPerTrack, compareBy(set =>
          //   set.intersectWithRangeLength(line), numberComparator))`: the
          // earliest track with the smallest overlap.
          int best = 0;
          int bestLength = setsPerTrack[0].intersectWithRangeLength(range);
          for (int i = 1; i < setsPerTrack.length; i++) {
            final int length = setsPerTrack[i].intersectWithRangeLength(range);
            if (length < bestLength) {
              best = i;
              bestLength = length;
            }
          }
          trackIdx = best;
        } else {
          trackIdx = setsPerTrack.length;
          setsPerTrack.add(OffsetRangeSet());
        }
      }
      setsPerTrack[trackIdx].addRange(range);
      trackPerLineIdx.add(trackIdx);
    }
    return MovedBlocksLayout._(setsPerTrack.length, trackPerLineIdx);
  }

  final int _trackCount;
  final List<int> _trackPerLineIdx;

  /// 1:1: `getTrack(lineIdx)`.
  int getTrack(int lineIdx) => _trackPerLineIdx[lineIdx];

  /// 1:1: `getTrackCount()`.
  int getTrackCount() => _trackCount;

  /// `lineAreaWidth = (layout.getTrackCount() - 1) * 10 + padding * 2`.
  double get lineAreaWidth =>
      (_trackCount - 1) * movedBlockTrackSpacing + movedBlockTrackPadding * 2;

  /// Vertical centre of the connector track for connector [lineIdx]
  /// (`lineAreaLeft + padding + track * 10`).
  double trackVerticalY(int lineIdx) =>
      movedBlockTrackPadding + getTrack(lineIdx) * movedBlockTrackSpacing;
}

/// One rendered connector: the source/target centres and the resolved track.
///
/// 1:1: the `lines` array of `movedBlocksLinesFeature.ts`:
/// `{ range, from, to, fromWithoutScroll, toWithoutScroll, move }`.
class MovedBlockConnector {
  const MovedBlockConnector({
    required this.move,
    required this.from,
    required this.to,
    required this.fromWithoutScroll,
    required this.toWithoutScroll,
    required this.range,
    required this.track,
  });

  final MovedText move;

  /// Viewport-relative centre of the moved range on the original side
  /// (`start - startOffset`).
  final double from;

  /// Viewport-relative centre of the new location on the modified side
  /// (`end - endOffset`).
  final double to;

  /// Document-space centre on the original side (scroll not applied).
  final double fromWithoutScroll;

  /// Document-space centre on the modified side (scroll not applied).
  final double toWithoutScroll;

  /// `OffsetRange(min(from, to), max(from, to))`, the vertical extent used for
  /// track assignment.
  final OffsetRange range;

  /// Track index from [MovedBlocksLayout].
  final int track;

  /// `line.to - rectHeight / 2`: the gutter rectangle's top.
  double get rectTop => to - movedBlockRectHeight / 2;

  /// `line.to - arrowHeight / 2`.
  double get arrowTop => to - movedBlockArrowSize / 2;

  /// `line.to + arrowHeight / 2`.
  double get arrowBottom => to + movedBlockArrowSize / 2;
}

/// 1:1: `movedBlocksLinesFeature.ts` state computation (lines 60-125).
///
/// [originalLineTop] / [modifiedLineTop] map a 1-based model line to its
/// document-space top in the respective pane (upstream
/// `editor.getTopForLineNumber(line, true)`), and [originalScrollTop] /
/// [modifiedScrollTop] are the panes' scroll offsets.
///
/// The returned connectors are sorted with upstream's tie-break comparator and
/// carry their track; [width] is the SVG area width and [lineAreaWidth] the
/// track area width (both used by the painter).
class MovedBlocksGeometry {
  const MovedBlocksGeometry({
    required this.connectors,
    required this.layout,
    required this.width,
    required this.lineAreaWidth,
    required this.lineAreaLeft,
    this.rectWidth = 0,
  });

  /// The connectors, in upstream render order.
  final List<MovedBlockConnector> connectors;

  final MovedBlocksLayout layout;

  /// `lineAreaLeft + lineAreaWidth + (infoMod.contentLeft -
  /// movedCodeBlockPadding)`.
  final double width;

  /// `infoMod.glyphMarginWidth + infoMod.lineNumbersWidth`: the width of the
  /// gutter rectangle drawn at `x = right - rectWidth`.
  final double rectWidth;

  /// `(trackCount - 1) * 10 + padding * 2`.
  final double lineAreaWidth;

  /// `infoOrig.verticalScrollbarWidth` (the SVG starts after the original
  /// pane's scrollbar).
  final double lineAreaLeft;

  /// Computes the geometry, or `null` when there is nothing to draw.
  ///
  /// [originalLineTop] / [modifiedLineTop] are 1-based; a line beyond the
  /// document's last line resolves to the document end (upstream
  /// `getTopForLineNumber` clamps the same way).
  static MovedBlocksGeometry? compute({
    required List<MovedText> moves,
    required double Function(int lineNumber) originalLineTop,
    required double Function(int lineNumber) modifiedLineTop,
    required double originalScrollTop,
    required double modifiedScrollTop,
    required double originalVerticalScrollbarWidth,
    required double modifiedContentLeft,
    double rectWidth = 0,
  }) {
    if (moves.isEmpty) return null;

    // `computeLineStart(range, editor)`: the centre between the first and the
    // exclusive end line, i.e. the middle of the range's height.
    double lineStart(double Function(int) top, int start, int endExclusive) =>
        (top(start) + top(endExclusive)) / 2;

    final List<MovedBlockConnector> raw = <MovedBlockConnector>[];
    for (final MovedText move in moves) {
      final double start = lineStart(
        originalLineTop,
        move.lineRangeMapping.original.startLineNumber,
        move.lineRangeMapping.original.endLineNumberExclusive,
      );
      final double end = lineStart(
        modifiedLineTop,
        move.lineRangeMapping.modified.startLineNumber,
        move.lineRangeMapping.modified.endLineNumberExclusive,
      );
      final double from = start - originalScrollTop;
      final double to = end - modifiedScrollTop;
      raw.add(
        MovedBlockConnector(
          move: move,
          from: from,
          to: to,
          fromWithoutScroll: start,
          toWithoutScroll: end,
          range: OffsetRange(
            math.min(from, to).round(),
            math.max(from, to).round(),
          ),
          track: 0,
        ),
      );
    }

    // `lines.sort(tieBreakComparators(
    //   compareBy(l => l.fromWithoutScroll > l.toWithoutScroll, booleanComparator),
    //   compareBy(l => l.fromWithoutScroll > l.toWithoutScroll
    //       ? l.fromWithoutScroll : -l.toWithoutScroll, numberComparator)))`
    raw.sort((MovedBlockConnector a, MovedBlockConnector b) {
      final bool aDown = a.fromWithoutScroll > a.toWithoutScroll;
      final bool bDown = b.fromWithoutScroll > b.toWithoutScroll;
      // `booleanComparator`: false < true.
      if (aDown != bDown) return aDown ? 1 : -1;
      final double aKey =
          aDown ? a.fromWithoutScroll : -a.toWithoutScroll;
      final double bKey =
          bDown ? b.fromWithoutScroll : -b.toWithoutScroll;
      return aKey.compareTo(bKey);
    });

    final MovedBlocksLayout layout = MovedBlocksLayout.compute(
      <OffsetRange>[for (final MovedBlockConnector c in raw) c.range],
    );
    final List<MovedBlockConnector> connectors = <MovedBlockConnector>[
      for (int i = 0; i < raw.length; i++)
        MovedBlockConnector(
          move: raw[i].move,
          from: raw[i].from,
          to: raw[i].to,
          fromWithoutScroll: raw[i].fromWithoutScroll,
          toWithoutScroll: raw[i].toWithoutScroll,
          range: raw[i].range,
          track: layout.getTrack(i),
        ),
    ];

    final double lineAreaWidth = layout.lineAreaWidth;
    final double width = originalVerticalScrollbarWidth +
        lineAreaWidth +
        (modifiedContentLeft - movedCodeBlockPadding);
    return MovedBlocksGeometry(
      connectors: connectors,
      layout: layout,
      width: width,
      lineAreaWidth: lineAreaWidth,
      lineAreaLeft: originalVerticalScrollbarWidth,
      rectWidth: rectWidth,
    );
  }
}

/// `MovedBlockOverlayWidget` text (`movedBlocksLinesFeature.ts:320-345`).
///
/// `original` describes where the block went ("Code moved to line a-b"), the
/// `modified` side where it came from, and a move that also changed lines says
/// "with changes".
String movedBlockText(MovedText move, {required bool isOriginal}) {
  final int start = isOriginal
      ? move.lineRangeMapping.modified.startLineNumber
      : move.lineRangeMapping.original.startLineNumber;
  final int end = (isOriginal
          ? move.lineRangeMapping.modified.endLineNumberExclusive
          : move.lineRangeMapping.original.endLineNumberExclusive) -
      1;
  final bool withChanges = move.changes.isNotEmpty;
  if (isOriginal) {
    return withChanges
        ? 'Code moved with changes to line $start-$end'
        : 'Code moved to line $start-$end';
  }
  return withChanges
      ? 'Code moved with changes from line $start-$end'
      : 'Code moved from line $start-$end';
}

/// 1:1: the `setActiveMovedTextFromCursor` lookup
/// (`movedBlocksLinesFeature.ts:215-245`): the move whose range on the focused
/// side contains [lineNumber], or `null`.
///
/// Upstream tracks which inner editor received focus last and looks the line up
/// in that side's `lineRangeMapping`.
MovedText? activeMovedTextAt({
  required List<MovedText> moves,
  required int lineNumber,
  required bool isOriginal,
}) {
  for (final MovedText move in moves) {
    final range = isOriginal
        ? move.lineRangeMapping.original
        : move.lineRangeMapping.modified;
    if (range.startLineNumber <= lineNumber &&
        lineNumber < range.endLineNumberExclusive) {
      return move;
    }
  }
  return null;
}

/// One moved-block placeholder: the 18px zone upstream inserts on both sides
/// right before the moved range (`movedBlocksLinesFeature.ts`
/// `new PlaceholderViewZone(constObservable(startLineNumber - 1), 18)`).
class MovedBlockPlaceholder {
  const MovedBlockPlaceholder({
    required this.move,
    required this.originalAfterModelLine,
    required this.modifiedAfterModelLine,
  });

  final MovedText move;

  /// `afterLineNumber` for the original pane (`startLineNumber - 1`; `0` means
  /// "before line 1").
  final int originalAfterModelLine;

  /// `afterLineNumber` for the modified pane.
  final int modifiedAfterModelLine;

  /// Height of the placeholder zone (`18`).
  double get heightPx => movedBlockZoneHeight;

  /// `afterLineNumber` on the requested side: upstream adds one
  /// `PlaceholderViewZone(startLineNumber - 1, 18)` per side.
  int afterModelLineFor({required bool isOriginal}) =>
      isOriginal ? originalAfterModelLine : modifiedAfterModelLine;

  /// The `MovedBlockOverlayWidget` caption on the requested side
  /// (`movedBlockText`, `movedBlocksLinesFeature.ts:320-345`).
  String textFor({required bool isOriginal}) =>
      movedBlockText(move, isOriginal: isOriginal);

  @override
  String toString() =>
      'MovedBlockPlaceholder(originalAfter: $originalAfterModelLine, '
      'modifiedAfter: $modifiedAfterModelLine)';
}
