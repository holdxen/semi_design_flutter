// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/oneCursor.ts @bfbf12b
// Translated 1:1. Do not refactor.
// CursorContext's member interfaces are opaque carriers; member calls are
// replayed dynamically to preserve the source call shape.
// ---------------------------------------------------------------------------

import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../cursor_common.dart'
    show CursorState, ICursorSimpleModel, SelectionStartKind, SingleCursorState;
import '../model.dart' show PositionAffinity, TrackedRangeStickiness;
import './cursor_context.dart' show CursorContext;

/// 1:1: `export class Cursor`
class Cursor {
  Cursor(CursorContext context) {
    _selTrackedRange = null;
    _trackSelection = true;
    final SingleCursorState initial = SingleCursorState(
      Range(1, 1, 1, 1),
      SelectionStartKind.Simple,
      0,
      Position(1, 1),
      0,
    );
    _setState(context, initial, initial);
  }

  late SingleCursorState modelState;
  late SingleCursorState viewState;

  String? _selTrackedRange;
  late bool _trackSelection;

  void dispose(CursorContext context) => _removeTrackedRange(context);

  void startTrackingSelection(CursorContext context) {
    _trackSelection = true;
    _updateTrackedRange(context);
  }

  void stopTrackingSelection(CursorContext context) {
    _trackSelection = false;
    _removeTrackedRange(context);
  }

  void _updateTrackedRange(CursorContext context) {
    if (!_trackSelection) return;
    _selTrackedRange = (context.model as dynamic).setTrackedRange(
        _selTrackedRange,
        modelState.selection,
        TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges) as String?;
  }

  void _removeTrackedRange(CursorContext context) {
    _selTrackedRange = (context.model as dynamic).setTrackedRange(
        _selTrackedRange,
        null,
        TrackedRangeStickiness.AlwaysGrowsWhenTypingAtEdges) as String?;
  }

  CursorState asCursorState() => CursorState(modelState, viewState);

  Selection readSelectionFromMarkers(CursorContext context) {
    final Range range =
        (context.model as dynamic).getTrackedRange(_selTrackedRange) as Range;
    if (modelState.selection.isEmpty() && !range.isEmpty()) {
      // Avoid selecting text when recovering from markers
      return Selection.fromRange(
          range.collapseToEnd(), modelState.selection.getDirection());
    }
    return Selection.fromRange(range, modelState.selection.getDirection());
  }

  void ensureValidState(CursorContext context) =>
      _setState(context, modelState, viewState);

  void setState(CursorContext context, SingleCursorState? modelState,
          SingleCursorState? viewState) =>
      _setState(context, modelState, viewState);

  static Position _validatePositionWithCache(ICursorSimpleModel viewModel,
          Position position, Position cacheInput, Position cacheOutput) =>
      position.equals(cacheInput)
          ? cacheOutput
          : viewModel.normalizePosition(position, PositionAffinity.None);

  static SingleCursorState _validateViewState(
      ICursorSimpleModel viewModel, SingleCursorState viewState) {
    final Position position = viewState.position;
    final Position sStartPosition = viewState.selectionStart.getStartPosition();
    final Position sEndPosition = viewState.selectionStart.getEndPosition();

    final Position validPosition =
        viewModel.normalizePosition(position, PositionAffinity.None);
    final Position validSStartPosition = _validatePositionWithCache(
        viewModel, sStartPosition, position, validPosition);
    final Position validSEndPosition = _validatePositionWithCache(
        viewModel, sEndPosition, sStartPosition, validSStartPosition);

    if (position.equals(validPosition) &&
        sStartPosition.equals(validSStartPosition) &&
        sEndPosition.equals(validSEndPosition)) {
      return viewState; // fast path: the state is valid
    }

    return SingleCursorState(
      Range.fromPositions(validSStartPosition, end: validSEndPosition),
      viewState.selectionStartKind,
      viewState.selectionStartLeftoverVisibleColumns +
          sStartPosition.column -
          validSStartPosition.column,
      validPosition,
      viewState.leftoverVisibleColumns +
          position.column -
          validPosition.column,
    );
  }

  void _setState(CursorContext context, SingleCursorState? modelStateArg,
      SingleCursorState? viewStateArg) {
    SingleCursorState? viewState = viewStateArg;
    SingleCursorState? modelState = modelStateArg;

    if (viewState != null) {
      viewState = Cursor._validateViewState(
          context.viewModel as ICursorSimpleModel, viewState);
    }

    if (modelState == null) {
      if (viewState == null) return;
      // We only have the view state => compute the model state
      final Range selectionStart = (context.model as dynamic).validateRange(
          (context.coordinatesConverter as dynamic)
              .convertViewRangeToModelRange(viewState.selectionStart)) as Range;
      final Position position = (context.model as dynamic).validatePosition(
          (context.coordinatesConverter as dynamic)
              .convertViewPositionToModelPosition(viewState.position)) as Position;
      modelState = SingleCursorState(
          selectionStart,
          viewState.selectionStartKind,
          viewState.selectionStartLeftoverVisibleColumns,
          position,
          viewState.leftoverVisibleColumns);
    } else {
      // Validate new model state
      final Range selectionStart =
          (context.model as dynamic).validateRange(modelState.selectionStart) as Range;
      final num selectionStartLeftoverVisibleColumns =
          modelState.selectionStart.equalsRange(selectionStart)
              ? modelState.selectionStartLeftoverVisibleColumns
              : 0;
      final Position position = (context.model as dynamic)
          .validatePosition(modelState.position) as Position;
      final num leftoverVisibleColumns =
          modelState.position.equals(position) ? modelState.leftoverVisibleColumns : 0;
      modelState = SingleCursorState(selectionStart, modelState.selectionStartKind,
          selectionStartLeftoverVisibleColumns, position, leftoverVisibleColumns);
    }

    if (viewState == null) {
      // We only have the model state => compute the view state
      final Position viewSelectionStart1 = (context.coordinatesConverter as dynamic)
          .convertModelPositionToViewPosition(
              Position(modelState.selectionStart.startLineNumber,
                  modelState.selectionStart.startColumn)) as Position;
      final Position viewSelectionStart2 = (context.coordinatesConverter as dynamic)
          .convertModelPositionToViewPosition(
              Position(modelState.selectionStart.endLineNumber,
                  modelState.selectionStart.endColumn)) as Position;
      final Range viewSelectionStart = Range(
          viewSelectionStart1.lineNumber,
          viewSelectionStart1.column,
          viewSelectionStart2.lineNumber,
          viewSelectionStart2.column);
      final Position viewPosition = (context.coordinatesConverter as dynamic)
          .convertModelPositionToViewPosition(modelState.position) as Position;
      viewState = SingleCursorState(
          viewSelectionStart,
          modelState.selectionStartKind,
          modelState.selectionStartLeftoverVisibleColumns,
          viewPosition,
          modelState.leftoverVisibleColumns);
    } else {
      // Validate new view state
      final Range viewSelectionStart = (context.coordinatesConverter as dynamic)
          .validateViewRange(viewState.selectionStart, modelState.selectionStart) as Range;
      final Position viewPosition = (context.coordinatesConverter as dynamic)
          .validateViewPosition(viewState.position, modelState.position) as Position;
      viewState = SingleCursorState(
          viewSelectionStart,
          modelState.selectionStartKind,
          modelState.selectionStartLeftoverVisibleColumns,
          viewPosition,
          modelState.leftoverVisibleColumns);
    }

    this.modelState = modelState;
    this.viewState = viewState;

    _updateTrackedRange(context);
  }
}
