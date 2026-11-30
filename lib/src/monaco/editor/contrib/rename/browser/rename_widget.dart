// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/rename/browser/renameWidget.ts @bfbf12b
// (1067 lines). Translated 1:1 for the pure sizing/placement logic:
//   * `_computeLabelFontSize` (editor font size × 0.8)
//   * `getPosition`'s placement preference (available-below vs candidate × 6)
//   * `afterRender`'s height allocation
//   * `RenameCandidateView.getLayoutInfo` (lineHeight + 2 × padding)
//   * `_pickListHeight` (min of fit-all / available / 7 rows)
//   * `_pickListWidth` (min width vs longest candidate + decorations)
//   * `_nPxAvailableAbove` / `_nPxAvailableBelow` computation
//
// Adaptations (no algorithm/control-flow change):
//   * `ContentWidgetPositionPreference` is the port's int constant holder.
//   * `dom.getClientArea` / `dom.getDomNodePagePosition` / `dom.getTotalHeight`
//     / `dom.getTotalWidth` are injectable measurement seams.
//   * The list widget / candidate view DOM stays out of scope (unported list
//     stack).
// ---------------------------------------------------------------------------

/// 1:1: `ContentWidgetPositionPreference` (subset).
abstract final class RenamePositionPreference {
  static const int ABOVE = 0;
  static const int BELOW = 1;
  static const int EXACT = 2;
}

/// 1:1: `RenameCandidateView._PADDING`.
const int RENAME_CANDIDATE_VIEW_PADDING = 10;

/// 1:1: `IDimension`.
class RenameDimension {
  const RenameDimension({required this.width, required this.height});

  final num width;
  final num height;
}

/// 1:1: `RenameCandidateView.getLayoutInfo({ lineHeight })`.
({num totalHeight}) renameCandidateViewLayoutInfo({required num lineHeight}) {
  final num totalHeight =
      lineHeight + RENAME_CANDIDATE_VIEW_PADDING * 2 /* top & bottom padding */;
  return (totalHeight: totalHeight);
}

/// 1:1: `_computeLabelFontSize(editorFontSize)`.
num computeLabelFontSize(num editorFontSize) => editorFontSize * 0.8;

/// 1:1: the `_nPxAvailableAbove` / `_nPxAvailableBelow` computation from
/// `getPosition()`.
({num availableAbove, num availableBelow}) computeAvailableSpace({
  required num cursorBoxTop,
  required num editorBoxTop,
  required num bodyBoxHeight,
}) {
  final num nPxAvailableAbove = cursorBoxTop + editorBoxTop;
  final num nPxAvailableBelow = bodyBoxHeight - nPxAvailableAbove;
  return (availableAbove: nPxAvailableAbove, availableBelow: nPxAvailableBelow);
}

/// 1:1: `getPosition()`'s position preference.
List<int> computePositionPreference({
  required num availableBelow,
  required num candidateViewHeight,
}) {
  // Approximate # of candidates to fit in (inclusive of rename input box &
  // rename label).
  return availableBelow > candidateViewHeight * 6
      ? const <int>[
          RenamePositionPreference.BELOW,
          RenamePositionPreference.ABOVE,
        ]
      : const <int>[
          RenamePositionPreference.ABOVE,
          RenamePositionPreference.BELOW,
        ];
}

/// 1:1: `afterRender(position)`'s candidate-list height.
num computeCandidateListHeight({
  required int position,
  required num availableAbove,
  required num availableBelow,
  required num labelHeight,
  required num inputBoxHeight,
}) {
  final num totalHeightAvailable =
      position == RenamePositionPreference.BELOW
          ? availableBelow
          : availableAbove;
  return totalHeightAvailable - labelHeight - inputBoxHeight;
}

/// 1:1: `_pickListHeight(nCandidates)`.
num pickListHeight({
  required int nCandidates,
  required num candidateViewHeight,
  required num availableHeight,
}) {
  final num heightToFitAllCandidates = candidateViewHeight * nCandidates;
  const int MAX_N_CANDIDATES = 7; // max # of candidates we want to show at once
  return _min(
    _min(heightToFitAllCandidates, availableHeight),
    candidateViewHeight * MAX_N_CANDIDATES,
  );
}

/// 1:1: `_pickListWidth(candidates)`.
num pickListWidth({
  required List<String> candidateNames,
  required num typicalHalfwidthCharacterWidth,
  required num minimumWidth,
}) {
  num longest = 0;
  for (final String name in candidateNames) {
    if (name.length > longest) {
      longest = name.length.toDouble();
    }
  }
  final num longestCandidateWidth =
      _ceil(longest * typicalHalfwidthCharacterWidth);
  return _max(
    minimumWidth,
    4 /* padding */ +
        16 /* sparkle icon */ +
        5 /* margin-left */ +
        longestCandidateWidth +
        10 /* (possibly visible) scrollbar width */,
  );
}

/// 1:1: `findWidget`'s `stopPropagationForMultiLineUpwards`.
void stopPropagationForMultiLineUpwards({
  required String value,
  required int? selectionStart,
  required Object? textarea,
  required void Function() stopPropagation,
}) {
  final bool isMultiline = RegExp(r'\n').hasMatch(value);
  if (textarea != null && isMultiline && (selectionStart ?? 0) > 0) {
    stopPropagation();
    return;
  }
}

/// 1:1: `findWidget`'s `stopPropagationForMultiLineDownwards`.
void stopPropagationForMultiLineDownwards({
  required String value,
  required int? selectionEnd,
  required int? textareaValueLength,
  required Object? textarea,
  required void Function() stopPropagation,
}) {
  final bool isMultiline = RegExp(r'\n').hasMatch(value);
  if (textarea != null &&
      isMultiline &&
      (selectionEnd ?? 0) < (textareaValueLength ?? 0)) {
    stopPropagation();
    return;
  }
}

/// 1:1: `findWidget`'s size constants.
abstract final class FindWidgetConstants {
  static const int FIND_WIDGET_INITIAL_WIDTH = 419;
  static const int PART_WIDTH = 275;
  static const int FIND_INPUT_AREA_WIDTH = PART_WIDTH - 54;
  static const int FIND_INPUT_AREA_HEIGHT = 33;
}

num _min(num a, num b) => a < b ? a : b;
num _max(num a, num b) => a > b ? a : b;
num _ceil(num v) => v.ceil();
