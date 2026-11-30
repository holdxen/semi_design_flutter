// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/inlineEdits/
// inlineEditsViews/longDistanceHint/longDistnaceWidgetPlacement.ts (189 lines).
// Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../../../common/core/2d/size.dart' show Size2D;
import '../../../../../../../common/core/ranges/line_range.dart'
    show LineRange;
import '../../../../../../../common/core/ranges/offset_range.dart'
    show OffsetRange;
import '../../../../../../inlineCompletions/browser/view/inlineEdits/utils/towers_layout.dart'
    show getMaxTowerHeightInAvailableArea;

/// 1:1: `interface WidgetLayoutConstants`.
class WidgetLayoutConstants {
  WidgetLayoutConstants({
    required this.previewEditorMargin,
    required this.widgetPadding,
    required this.widgetBorder,
    required this.lowerBarHeight,
    required this.minWidgetWidth,
  });

  final int previewEditorMargin;
  final int widgetPadding;
  final int widgetBorder;
  final int lowerBarHeight;
  final int minWidgetWidth;
}

/// 1:1: `interface WidgetOutline`.
class WidgetOutline {
  WidgetOutline(this.horizontalWidgetRange, this.verticalWidgetRange);

  final OffsetRange horizontalWidgetRange;
  final OffsetRange verticalWidgetRange;
}

/// 1:1: `interface ContinuousLineSizes`.
class ContinuousLineSizes {
  ContinuousLineSizes(this.lineRange, this.top, this.sizes);

  final LineRange lineRange;
  final int top;
  final List<Size2D> sizes;
}

/// 1:1: `class WidgetPlacementContext`.
class WidgetPlacementContext {
  WidgetPlacementContext(
    this._lineRangeInfo,
    int editorTrueContentWidth,
    int Function(int lineNumber) endOfLinePadding,
  ) {
    availableSpaceSizes = _lineRangeInfo.sizes.asMap().entries.map((MapEntry<int, Size2D> e) {
      final int lineNumber = _lineRangeInfo.lineRange.startLineNumber + e.key;
      final int linePaddingLeft = endOfLinePadding(lineNumber);
      return Size2D(
        (editorTrueContentWidth - e.value.width - linePaddingLeft) < 0
            ? 0
            : editorTrueContentWidth - e.value.width - linePaddingLeft,
        e.value.height,
      );
    }).toList();
    availableSpaceHeightPrefixSums = _getSums<Size2D>(
        availableSpaceSizes, (Size2D s) => s.height);
    availableSpaceSizesTransposed =
        availableSpaceSizes.map((Size2D s) => s.transpose()).toList();
  }

  final ContinuousLineSizes _lineRangeInfo;

  late final List<Size2D> availableSpaceSizes;
  late final List<num> availableSpaceHeightPrefixSums;
  late final List<Size2D> availableSpaceSizesTransposed;

  OffsetRange getWidgetVerticalOutline(
    int lineNumber,
    int previewEditorHeight,
    WidgetLayoutConstants layoutConstants,
  ) {
    final int sizeIdx =
        lineNumber - _lineRangeInfo.lineRange.startLineNumber;
    final int prefix = sizeIdx >= 0 && sizeIdx < availableSpaceHeightPrefixSums.length
        ? availableSpaceHeightPrefixSums[sizeIdx].toInt()
        : 0;
    final int top = _lineRangeInfo.top + prefix;
    final OffsetRange editorRange =
        OffsetRange.ofStartAndLength(top, previewEditorHeight);
    return editorRange
        .withMargin(layoutConstants.previewEditorMargin +
            layoutConstants.widgetPadding +
            layoutConstants.widgetBorder)
        .withMargin(0, marginEnd: layoutConstants.lowerBarHeight);
  }

  WidgetOutline? tryFindWidgetOutline(
    int targetLineNumber,
    int previewEditorHeight,
    int editorTrueContentRight,
    WidgetLayoutConstants layoutConstants,
  ) {
    if (_lineRangeInfo.lineRange.length < 3) return null;
    return _findFirstMinimizeDistance(
      _lineRangeInfo.lineRange.addMargin(-1, -1),
      targetLineNumber,
      (int lineNumber) {
        final OffsetRange verticalWidgetRange = getWidgetVerticalOutline(
            lineNumber, previewEditorHeight, layoutConstants);
        final num maxWidth = getMaxTowerHeightInAvailableArea(
          verticalWidgetRange.delta(-_lineRangeInfo.top),
          availableSpaceSizesTransposed,
        );
        if (maxWidth < layoutConstants.minWidgetWidth) return null;
        final int width = maxWidth.toInt();
        return WidgetOutline(
          OffsetRange.ofStartAndLength(editorTrueContentRight - width, width),
          verticalWidgetRange,
        );
      },
    );
  }
}

/// 1:1: `splitIntoContinuousLineRanges`.
List<ContinuousLineSizes> splitIntoContinuousLineRanges(
  LineRange lineRange,
  List<Size2D> sizes,
  int top,
  Object editorObs,
  Object reader,
) {
  final List<ContinuousLineSizes> result = <ContinuousLineSizes>[];
  int currentRangeStart = lineRange.startLineNumber;
  int currentRangeTop = top;
  List<Size2D> currentSizes = <Size2D>[];

  for (int i = 0; i < sizes.length; i++) {
    final int lineNumber = lineRange.startLineNumber + i;
    final int expectedTop = (currentRangeTop +
        currentSizes.fold<num>(0, (num p, Size2D c) => p + c.height)).toInt();
    final int actualTop =
        (editorObs as dynamic).editor.getTopForLineNumber(lineNumber) as int;

    if (i > 0 && actualTop != expectedTop) {
      result.add(ContinuousLineSizes(
        LineRange.ofLength(currentRangeStart, lineNumber - currentRangeStart),
        currentRangeTop,
        currentSizes,
      ));
      currentRangeStart = lineNumber;
      currentRangeTop = actualTop;
      currentSizes = <Size2D>[];
    }
    currentSizes.add(sizes[i]);
  }

  result.add(ContinuousLineSizes(
    LineRange.ofLength(
        currentRangeStart, lineRange.endLineNumberExclusive - currentRangeStart),
    currentRangeTop,
    currentSizes,
  ));

  (editorObs as dynamic)
      .observeTopForLineNumber(lineRange.endLineNumberExclusive - 1)
      .read(reader);
  return result;
}

T? _findFirstMinimizeDistance<T>(
  LineRange range,
  int targetLine,
  T? Function(int lineNumber) predicate,
) {
  for (int offset = 0;; offset++) {
    final int down = targetLine + offset;
    if (down <= range.endLineNumberExclusive) {
      final T? result = predicate(down);
      if (result != null) return result;
    }
    final int up = targetLine - offset;
    if (up >= range.startLineNumber) {
      final T? result = predicate(up);
      if (result != null) return result;
    }
    if (up < range.startLineNumber && down > range.endLineNumberExclusive) {
      return null;
    }
  }
}

List<num> _getSums<T>(List<T> array, num Function(T item) fn) {
  final List<num> result = <num>[0];
  num sum = 0;
  for (final T item in array) {
    sum += fn(item);
    result.add(sum);
  }
  return result;
}
