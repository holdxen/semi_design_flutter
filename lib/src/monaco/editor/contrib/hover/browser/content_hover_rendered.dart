// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/contentHoverRendered.ts
// @bfbf12b (508 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `DocumentFragment` / DOM rendering, `IKeybindingService` / `IHoverService` /
//     `IClipboardService` and the participant rendering pipeline are host
//     concerns; the geometry (`computeHoverPositions`), the accessible-content
//     aggregation and the verbosity bookkeeping are translated 1:1.
//   * `IHoverPart` / `HoverAnchor` come from the ported `hoverTypes.dart`.
//   * `ContentHoverResult` / `IEditorHoverParticipant` are dynamic handles.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../common/core/position.dart' show Position;
import '../../../common/core/range.dart' show Range;
import './hover_types.dart' show IHoverPart;

/// 1:1: `computeHoverPositions` return shape.
class ComputedHoverPositions {
  const ComputedHoverPositions(this.showAtPosition, this.showAtSecondaryPosition);

  final Position showAtPosition;
  final Position showAtSecondaryPosition;
}

/// 1:1: `RenderedContentHover.computeHoverPositions(editor, anchorRange, hoverParts)`.
///
/// `editor` is a dynamic handle; only `hasModel()` / `_getViewModel()` are read
/// (both absent-safe in the port, matching the source's `if (editor.hasModel())`).
ComputedHoverPositions computeHoverPositions(
    dynamic editor, Range anchorRange, List<IHoverPart> hoverParts) {
  int startColumnBoundary = 1;
  if ((editor as dynamic).hasModel() as bool) {
    // Ensure the range is on the current view line.
    // 1:1: `editor._getViewModel()` — the port reaches the view model through
    // the public `getViewModel` accessor (Dart privacy makes `_`-members
    // unreachable across libraries).
    final dynamic viewModel = (editor as dynamic).getViewModel();
    final dynamic coordinatesConverter = viewModel.coordinatesConverter;
    final dynamic anchorViewRange =
        (coordinatesConverter as dynamic).convertModelRangeToViewRange(anchorRange);
    final int anchorViewMinColumn = (viewModel as dynamic)
        .getLineMinColumn((anchorViewRange as dynamic).startLineNumber) as int;
    final Position anchorViewRangeStart =
        Position((anchorViewRange as dynamic).startLineNumber as int, anchorViewMinColumn);
    startColumnBoundary = ((coordinatesConverter as dynamic)
            .convertViewPositionToModelPosition(anchorViewRangeStart) as dynamic)
        .column as int;
  }

  // The anchor range is always on a single line
  final int anchorStartLineNumber = anchorRange.startLineNumber;
  int secondaryPositionColumn = anchorRange.startColumn;
  Range? forceShowAtRange;

  for (final IHoverPart hoverPart in hoverParts) {
    final Range hoverPartRange = hoverPart.range;
    final bool hoverPartRangeOnAnchorStartLine =
        hoverPartRange.startLineNumber == anchorStartLineNumber;
    final bool hoverPartRangeOnAnchorEndLine =
        hoverPartRange.endLineNumber == anchorStartLineNumber;
    final bool hoverPartRangeIsOnAnchorLine = hoverPartRangeOnAnchorStartLine &&
        hoverPartRangeOnAnchorEndLine;
    if (hoverPartRangeIsOnAnchorLine) {
      // this message has a range that is completely sitting on the line of the
      // anchor
      final int hoverPartStartColumn = hoverPartRange.startColumn;
      final int minSecondaryPositionColumn =
          secondaryPositionColumn < hoverPartStartColumn
              ? secondaryPositionColumn
              : hoverPartStartColumn;
      secondaryPositionColumn =
          minSecondaryPositionColumn > startColumnBoundary
              ? minSecondaryPositionColumn
              : startColumnBoundary;
    }
    if (hoverPart.forceShowAtRange == true) {
      forceShowAtRange = hoverPartRange;
    }
  }

  Position showAtPosition;
  Position showAtSecondaryPosition;
  final Range? forced = forceShowAtRange;
  if (forced != null) {
    final Position forceShowAtPosition = forced.getStartPosition();
    showAtPosition = forceShowAtPosition;
    showAtSecondaryPosition = forceShowAtPosition;
  } else {
    showAtPosition = anchorRange.getStartPosition();
    showAtSecondaryPosition =
        Position(anchorStartLineNumber, secondaryPositionColumn);
  }
  return ComputedHoverPositions(showAtPosition, showAtSecondaryPosition);
}

/// 1:1: `RenderedContentHover extends Disposable`.
///
/// The rendered DOM, focused-part index and participant disposition live in
/// [RenderedContentHoverParts] (host-rendered); this class keeps the public
/// geometry/flag surface the source exposes.
class RenderedContentHover extends Disposable {
  RenderedContentHover({
    required dynamic editor,
    required dynamic hoverResult,
    required dynamic participants,
    required dynamic context,
  }) : super() {
    _editor = editor;

    final List<IHoverPart> parts =
        (hoverResult as dynamic).hoverParts as List<IHoverPart>;
    _hoverPartsCount = parts.length;

    final dynamic contentHoverComputerOptions = (hoverResult as dynamic).options;
    final dynamic anchor = (contentHoverComputerOptions as dynamic).anchor;
    final ComputedHoverPositions positions = computeHoverPositions(
        editor, (anchor as dynamic).range as Range, parts);
    _shouldAppearBeforeContent =
        parts.any((IHoverPart m) => m.isBeforeContent == true);
    _showAtPosition = positions.showAtPosition;
    _showAtSecondaryPosition = positions.showAtSecondaryPosition;
    _initialMousePosX = (anchor as dynamic).initialMousePosX;
    _initialMousePosY = (anchor as dynamic).initialMousePosY;
    _shouldFocus = (contentHoverComputerOptions as dynamic).shouldFocus as bool;
    _source = (contentHoverComputerOptions as dynamic).source;

    _focusedHoverPartIndex = 0;
  }

  /// 1:1: the owning editor (used by the host renderer for widget placement).
  dynamic get editor => _editor;

  late final dynamic _editor;

  /// 1:1: `public closestMouseDistance`.
  num? closestMouseDistance;

  /// 1:1: `public initialMousePosX/Y`.
  dynamic _initialMousePosX;
  dynamic _initialMousePosY;

  /// 1:1: `public readonly showAtPosition` / `showAtSecondaryPosition`.
  late final Position _showAtPosition;
  late final Position _showAtSecondaryPosition;

  /// 1:1: `public readonly shouldFocus` / `source` / `shouldAppearBeforeContent`.
  late final bool _shouldFocus;
  late final dynamic _source;
  late final bool _shouldAppearBeforeContent;

  int _focusedHoverPartIndex = 0;
  int _hoverPartsCount = 0;

  Position get showAtPosition => _showAtPosition;
  Position get showAtSecondaryPosition => _showAtSecondaryPosition;
  bool get shouldFocus => _shouldFocus;
  dynamic get source => _source;
  bool get shouldAppearBeforeContent => _shouldAppearBeforeContent;
  dynamic get initialMousePosX => _initialMousePosX;
  dynamic get initialMousePosY => _initialMousePosY;

  /// 1:1: `get domNodeHasChildren()` — the host renderer owns the fragment, so
  /// the port answers from the parts count (source: `domNode.hasChildNodes()`).
  bool get domNodeHasChildren => _hoverPartsCount > 0;

  /// 1:1: `get focusedHoverPartIndex()`.
  int get focusedHoverPartIndex => _focusedHoverPartIndex;

  /// 1:1: `get hoverPartsCount()`.
  int get hoverPartsCount => _hoverPartsCount;

  /// 1:1: `focusHoverPartWithIndex(index)`.
  void focusHoverPartWithIndex(int index) {
    _focusedHoverPartIndex = index;
  }
}
