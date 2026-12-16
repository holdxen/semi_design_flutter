// Geometry for the selection layer.
//
// 1:1 reference: `SelectionsOverlay._getVisibleRangesWithStyle` +
// `_enrichVisibleRangesWithStyle` in
// `src/vs/editor/browser/viewParts/selections/selections.ts`, together with the
// range construction in `ViewLines.linesVisibleRangesForRange(..., includeNewLines: true)`.
//
// Two things are easy to get subtly wrong, and both are visible as soon as the
// selection colour is opaque:
//
//   * a line break is one *full* character wide, not a sliver;
//   * the corners are classified per side (convex / concave / flat) relative to the
//     neighbouring lines, so a stepped selection joins up with a fillet instead of a
//     hard notch.
//
// The classification is computed against the real neighbouring lines (including the
// ones just outside the viewport), which is what Monaco's previous-frame cache
// converges to. Doing it directly avoids a one-frame hiccup when scrolling into a
// selection.

import 'dart:math' as math;
import 'dart:ui' show Offset, Path, PathOperation, Radius, Rect, RRect;

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'editor_layer.dart';
import 'view_model.dart';

/// 1:1: `CornerStyle` in `selections.ts`.
enum SelectionCornerStyle {
  /// Render a normal, convex rounded corner.
  extern,

  /// Render a concave fillet (the selection steps outward on this side).
  intern,

  /// No rounding: the edge continues straight into the neighbouring line.
  flat,
}

/// One line's selection rectangle, with the style of each of its four corners.
class SelectionPiece {
  const SelectionPiece({
    required this.lineNumber,
    required this.rect,
    required this.topLeft,
    required this.topRight,
    required this.bottomLeft,
    required this.bottomRight,
  });

  final int lineNumber;
  final Rect rect;

  final SelectionCornerStyle topLeft;
  final SelectionCornerStyle topRight;
  final SelectionCornerStyle bottomLeft;
  final SelectionCornerStyle bottomRight;

  @override
  String toString() =>
      'SelectionPiece(line: $lineNumber, rect: $rect, '
      'tl: $topLeft, tr: $topRight, bl: $bottomLeft, br: $bottomRight)';
}

/// Builds the visible pieces for [selection].
///
/// [geometry] supplies the scroll offsets, line height and column metrics;
/// [document] supplies the line contents (the last line's end column and the
/// newline width of lines that continue).
List<SelectionPiece> selectionPieces({
  required EditorLayerGeometry geometry,
  required Document document,
  required Range selection,
  ViewModel? viewModel,
}) {
  if (selection.isEmptyRange()) return const <SelectionPiece>[];

  // 1:1: `epsilon = typicalHalfwidthCharacterWidth / 4`. It absorbs sub-pixel
  // differences so a column that "lines up" is treated as the same edge.
  final double epsilon = geometry.charWidth / 4;

  final int selStartLine;
  final int selEndLine;
  late final _LineRange Function(int) rangeFor;

  if (viewModel == null) {
    selStartLine = selection.startLineNumber;
    selEndLine = selection.endLineNumber;
    rangeFor = (int lineNumber) {
      final bool isFirst = lineNumber == selection.startLineNumber;
      final bool continues = lineNumber < selection.endLineNumber;
      final int startColumn = isFirst ? selection.startColumn : 1;
      final int endColumn = continues
          ? document.getLineMaxColumn(lineNumber)
          : selection.endColumn;

      final double left = geometry.columnLeft(
        startColumn,
        lineNumber: lineNumber,
      );
      double right = geometry.columnLeft(endColumn, lineNumber: lineNumber);
      if (continues) {
        // The line break belongs to the selection and is one character wide.
        right += geometry.charWidth;
      }
      return _LineRange(left, right);
    };
  } else {
    final Position startView = viewModel.modelToViewPosition(
      Position(selection.startLineNumber, selection.startColumn),
    );
    final Position endView = viewModel.modelToViewPosition(
      Position(selection.endLineNumber, selection.endColumn),
    );
    selStartLine = startView.lineNumber;
    selEndLine = endView.lineNumber;
    rangeFor = (int viewLineNumber) {
      final ViewLine line = viewModel.getLine(viewLineNumber);
      final int modelLine = line.modelLineNumber;
      final int segmentStart = line.startColumn;
      final int segmentEndCursor = line.endColumn + 1;
      int startModel;
      int endModel;
      if (modelLine == selection.startLineNumber &&
          modelLine == selection.endLineNumber) {
        startModel = math.max(selection.startColumn, segmentStart);
        endModel = math.min(selection.endColumn, segmentEndCursor);
      } else if (modelLine == selection.startLineNumber) {
        startModel = math.max(selection.startColumn, segmentStart);
        endModel = segmentEndCursor;
      } else if (modelLine == selection.endLineNumber) {
        startModel = segmentStart;
        endModel = math.min(selection.endColumn, segmentEndCursor);
      } else if (modelLine > selection.startLineNumber &&
          modelLine < selection.endLineNumber) {
        startModel = segmentStart;
        endModel = segmentEndCursor;
      } else {
        return const _LineRange(0, 0);
      }
      if (endModel <= startModel) return const _LineRange(0, 0);
      final int viewStart = startModel - segmentStart + 1;
      final int viewEnd = endModel - segmentStart + 1;
      final double left = geometry.columnLeft(
        viewStart,
        lineNumber: viewLineNumber,
      );
      double right = geometry.columnLeft(viewEnd, lineNumber: viewLineNumber);
      final bool isLastSegment =
          viewLineNumber == viewModel.viewLineCount ||
          viewModel.getLine(viewLineNumber + 1).modelLineNumber != modelLine;
      if (isLastSegment && modelLine < selection.endLineNumber) {
        right += geometry.charWidth;
      }
      return _LineRange(left, right);
    };
  }

  final int firstVisibleLine = math.max(
    selStartLine,
    geometry.firstVisibleLine,
  );
  final int lastVisibleLine = math.min(selEndLine, geometry.lastVisibleLine);
  if (firstVisibleLine > lastVisibleLine) return const <SelectionPiece>[];

  final List<SelectionPiece> pieces = <SelectionPiece>[];

  for (
    int lineNumber = firstVisibleLine;
    lineNumber <= lastVisibleLine;
    lineNumber++
  ) {
    final _LineRange cur = rangeFor(lineNumber);

    SelectionCornerStyle topLeft = SelectionCornerStyle.extern;
    SelectionCornerStyle topRight = SelectionCornerStyle.extern;
    SelectionCornerStyle bottomLeft = SelectionCornerStyle.extern;
    SelectionCornerStyle bottomRight = SelectionCornerStyle.extern;

    // 1:1: look above.
    if (lineNumber > selStartLine) {
      final _LineRange prev = rangeFor(lineNumber - 1);
      if ((cur.left - prev.left).abs() < epsilon) {
        topLeft = SelectionCornerStyle.flat;
      } else if (cur.left > prev.left) {
        topLeft = SelectionCornerStyle.intern;
      }

      if ((cur.right - prev.right).abs() < epsilon) {
        topRight = SelectionCornerStyle.flat;
      } else if (prev.left < cur.right && cur.right < prev.right) {
        topRight = SelectionCornerStyle.intern;
      }
    }

    // 1:1: look below. Note the asymmetry: the left check requires the corner to
    // sit inside the next line's range, the right one only needs the next line to
    // extend further right. That is upstream's condition, not a transcription bug.
    if (lineNumber < selEndLine) {
      final _LineRange next = rangeFor(lineNumber + 1);
      if ((cur.left - next.left).abs() < epsilon) {
        bottomLeft = SelectionCornerStyle.flat;
      } else if (next.left < cur.left && cur.left < next.right) {
        bottomLeft = SelectionCornerStyle.intern;
      }

      if ((cur.right - next.right).abs() < epsilon) {
        bottomRight = SelectionCornerStyle.flat;
      } else if (cur.right < next.right) {
        bottomRight = SelectionCornerStyle.intern;
      }
    }

    final double top = geometry.lineTop(lineNumber);
    // The piece covers the row's resolved height, not the default line height:
    // custom row heights and view zones above the line both move/resize the box.
    final double rowHeight = geometry.lineHeightFor(lineNumber);
    pieces.add(
      SelectionPiece(
        lineNumber: lineNumber,
        rect: Rect.fromLTRB(
          cur.left,
          top,
          cur.right,
          top + rowHeight,
        ),
        topLeft: topLeft,
        topRight: topRight,
        bottomLeft: bottomLeft,
        bottomRight: bottomRight,
      ),
    );
  }

  return pieces;
}

class _LineRange {
  const _LineRange(this.left, this.right);

  final double left;
  final double right;
}

/// Builds the filled shape for [piece].
///
/// [radius] is Monaco's 3px corner radius; `0` disables rounding.
///
/// 1:1: `SelectionsOverlay._actualRenderOneSelection`. A convex (`EXTERN`) corner
/// is the rectangle's corner rounded inwards. A concave (`INTERN`) corner is *not*
/// a disc glued to the corner: Monaco paints a selection strip past the edge and
/// then covers it with a background-coloured piece whose corner is rounded. What
/// survives is the corner of an r×r square with a quarter disc removed — a thin
/// fillet hugging the corner, with the arc facing the selection. Painting the disc
/// instead leaves a visible bump outside the selection, which is the bug this
/// shape avoids.
Path selectionPiecePath(SelectionPiece piece, {double radius = 3}) {
  final Path base = Path()
    ..addRRect(
      RRect.fromRectAndCorners(
        piece.rect,
        topLeft: _radiusFor(piece.topLeft, radius),
        topRight: _radiusFor(piece.topRight, radius),
        bottomLeft: _radiusFor(piece.bottomLeft, radius),
        bottomRight: _radiusFor(piece.bottomRight, radius),
      ),
    );
  if (radius <= 0) return base;

  Path path = base;
  if (piece.topLeft == SelectionCornerStyle.intern) {
    path = Path.combine(
      PathOperation.union,
      path,
      _fillet(piece.rect, _Corner.topLeft, radius),
    );
  }
  if (piece.topRight == SelectionCornerStyle.intern) {
    path = Path.combine(
      PathOperation.union,
      path,
      _fillet(piece.rect, _Corner.topRight, radius),
    );
  }
  if (piece.bottomLeft == SelectionCornerStyle.intern) {
    path = Path.combine(
      PathOperation.union,
      path,
      _fillet(piece.rect, _Corner.bottomLeft, radius),
    );
  }
  if (piece.bottomRight == SelectionCornerStyle.intern) {
    path = Path.combine(
      PathOperation.union,
      path,
      _fillet(piece.rect, _Corner.bottomRight, radius),
    );
  }
  return path;
}

Radius _radiusFor(SelectionCornerStyle style, double radius) =>
    style == SelectionCornerStyle.extern
    ? Radius.circular(radius)
    : Radius.zero;

/// The corner fillet: an r×r square at [corner], minus the quarter disc whose
/// centre is the square's corner furthest from the rectangle.
Path _fillet(Rect rect, _Corner corner, double radius) {
  final Rect square;
  final Offset farCorner;
  switch (corner) {
    case _Corner.topLeft:
      square = Rect.fromLTRB(
        rect.left - radius,
        rect.top,
        rect.left,
        rect.top + radius,
      );
      farCorner = Offset(rect.left - radius, rect.top + radius);
    case _Corner.topRight:
      square = Rect.fromLTRB(
        rect.right,
        rect.top,
        rect.right + radius,
        rect.top + radius,
      );
      farCorner = Offset(rect.right + radius, rect.top + radius);
    case _Corner.bottomLeft:
      square = Rect.fromLTRB(
        rect.left - radius,
        rect.bottom - radius,
        rect.left,
        rect.bottom,
      );
      farCorner = Offset(rect.left - radius, rect.bottom - radius);
    case _Corner.bottomRight:
      square = Rect.fromLTRB(
        rect.right,
        rect.bottom - radius,
        rect.right + radius,
        rect.bottom,
      );
      farCorner = Offset(rect.right + radius, rect.bottom - radius);
  }

  final Path circle = Path()
    ..addOval(Rect.fromCircle(center: farCorner, radius: radius));
  return Path.combine(
    PathOperation.difference,
    Path()..addRect(square),
    circle,
  );
}

enum _Corner { topLeft, topRight, bottomLeft, bottomRight }
