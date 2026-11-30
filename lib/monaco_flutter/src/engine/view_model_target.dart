// P2 of docs/monaco_flutter_引擎接管方案.md §4: the ViewModel takes over
// layout, coordinates, and (free) word wrap.
//
// The component layer used to compute line positions with `ViewportCoordinates`
// (fixed-pitch monospace math) and decide which lines were visible with a
// hand-rolled fold walk. The engine's `ViewModel` already models both — and,
// crucially, it projects soft-wrapped lines, which the monospace math cannot
// express at all.
//
// This adapter is the P2 seam: it owns the `ViewModel` and exposes exactly the
// questions the component layer asks, so the widget can switch sources without
// knowing what is underneath.

import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_model_impl.dart'
    show ViewModel;

/// The `ViewModel` questions P2 needs answered.
///
/// Mirrors the engine members listed under `EngineFeature.viewModel` in
/// `test/monaco_flutter_engine_contract_test.dart`.
abstract class EditorViewModelTarget {
  /// 1:1: `IViewModel.getLineCount` — **view** lines (after word wrap and
  /// folding), because that is what the renderer iterates.
  int getLineCount();

  /// 1:1: `IViewModel.getLineContent` (view coordinates).
  String getLineContent(int viewLineNumber);

  /// 1:1: `IViewModel.getLineMinColumn`.
  int getLineMinColumn(int viewLineNumber);

  /// 1:1: `IViewModel.getLineMaxColumn`.
  int getLineMaxColumn(int viewLineNumber);

  /// 1:1: `IViewModel.getVisibleRanges` (view coordinates).
  List<Range> getVisibleRanges();

  /// 1:1: `ICoordinatesConverter.convertViewPositionToModelPosition`.
  ///
  /// The component layer addresses lines in **model** coordinates, so folding
  /// and wrapping need this mapping to answer "which model line is view line N".
  ({int lineNumber, int column}) convertViewPositionToModelPosition(
      int viewLineNumber, int viewColumn);

  /// 1:1: `IViewModelLines.setHiddenAreas` — how folding reaches the view model.
  void setHiddenAreas(List<Range> ranges);

  /// 1:1: `IViewModel.dispose`.
  void dispose();
}

/// [EditorViewModelTarget] backed by the ported `ViewModel`.
class RealViewModelTarget implements EditorViewModelTarget {
  RealViewModelTarget(this._viewModel);

  final ViewModel _viewModel;

  /// The underlying engine view model, for callers that need a member this
  /// seam does not expose (the frozen contract governs those, not this class).
  ViewModel get viewModel => _viewModel;

  @override
  int getLineCount() => _viewModel.getLineCount();

  @override
  String getLineContent(int viewLineNumber) =>
      _viewModel.getLineContent(viewLineNumber);

  @override
  int getLineMinColumn(int viewLineNumber) =>
      _viewModel.getLineMinColumn(viewLineNumber);

  @override
  int getLineMaxColumn(int viewLineNumber) =>
      _viewModel.getLineMaxColumn(viewLineNumber);

  @override
  List<Range> getVisibleRanges() => _viewModel.getVisibleRanges();

  @override
  ({int lineNumber, int column}) convertViewPositionToModelPosition(
      int viewLineNumber, int viewColumn) {
    final dynamic position = _viewModel.coordinatesConverter
        .convertViewPositionToModelPosition(
            _position(viewLineNumber, viewColumn));
    return (
      lineNumber: position.lineNumber as int,
      column: position.column as int,
    );
  }

  @override
  void setHiddenAreas(List<Range> ranges) =>
      _viewModel.setHiddenAreas(ranges, null, true);

  @override
  void dispose() => _viewModel.dispose();

  Position _position(int lineNumber, int column) =>
      Position(lineNumber, column);
}
