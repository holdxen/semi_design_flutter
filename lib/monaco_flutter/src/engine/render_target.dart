// P3 of docs/monaco_flutter_引擎接管方案.md §4: the render bridge.
//
// `RenderMonacoEditor` currently derives every row itself: it splits the model
// text, computes columns with monospace math, and asks a `SyntaxHighlighter` for
// tokens per line. The engine's `ViewModel.getViewLineRenderingData(viewLine)`
// already returns exactly the row a renderer needs — wrapped content slice,
// column bounds, tokens, and whether the line continues — including folding and
// soft wrapping, which the component layer cannot express.
//
// This seam is the whole of what the renderer has to consume. It is
// deliberately narrower than `ViewModel` so the render path cannot grow new
// engine dependencies by accident.

import 'package:semi_design_flutter/src/monaco/editor/common/view_model.dart'
    show ViewLineRenderingData;

/// One renderable row.
class EditorRenderLine {
  const EditorRenderLine({
    required this.viewLineNumber,
    required this.modelLineNumber,
    required this.content,
    required this.minColumn,
    required this.maxColumn,
    required this.continuesWithWrappedLine,
    required this.tokens,
    required this.startVisibleColumn,
  });

  /// 1-based view line (what the renderer paints, in order).
  final int viewLineNumber;

  /// 1-based model line this row came from.
  final int modelLineNumber;

  /// The text slice for this row.
  ///
  /// With wrapping on, a long model line arrives as several rows whose
  /// concatenation is the whole line.
  final String content;

  /// Model column range covered by this row.
  final int minColumn;
  final int maxColumn;

  /// Whether the next row continues this same model line (soft wrap marker).
  final bool continuesWithWrappedLine;

  /// `IViewLineTokens` — the engine's token array for this row.
  final Object? tokens;

  /// Visible column at which [content] starts, for indentation-dependent layers.
  final int startVisibleColumn;
}

/// The view-model surface the renderer paints from.
abstract class EditorRenderTarget {
  /// Number of rows to paint (view lines).
  int getLineCount();

  /// Builds the row for a 1-based view line.
  EditorRenderLine renderLine(int viewLineNumber);

  /// Character advance used to convert pixels to columns.
  ///
  /// The engine wraps in character units for monospace fonts, so the renderer's
  /// measured advance is the correct divisor. The render object pushes its
  /// measured value here whenever the text style changes.
  double get charWidth;
  set charWidth(double value);

  /// Maps a pixel inside a row to a model column.
  ///
  /// [rowLocalX] is measured from the row's text left edge. With wrapping on, a
  /// hit inside a wrapped row must resolve to a column *within that slice*, not
  /// from the start of the model line — which is why this cannot be done from
  /// the row's `content` alone.
  int modelColumnForRowOffset(int viewLineNumber, double rowLocalX);
}

/// [EditorRenderTarget] backed by the ported `ViewModel`.
class RealRenderTarget implements EditorRenderTarget {
  RealRenderTarget(this._viewModel, this._toModelLine);

  final dynamic _viewModel;

  /// Maps a view line to its model line (the view model's own converter).
  final int Function(int viewLineNumber) _toModelLine;

  @override
  int getLineCount() => _viewModel.getLineCount() as int;

  @override
  double charWidth = 8;

  @override
  int modelColumnForRowOffset(int viewLineNumber, double rowLocalX) {
    final ViewLineRenderingData data = _viewModel
        .getViewLineRenderingData(viewLineNumber) as ViewLineRenderingData;
    final int charsIntoSlice =
        rowLocalX <= 0 ? 0 : (rowLocalX / charWidth).round();
    // `minColumn` is where this slice starts in the model line; the slice's own
    // length bounds how far the hit can go.
    final int maxIntoSlice = data.content.length;
    final int clamped = charsIntoSlice.clamp(0, maxIntoSlice);
    final int column = data.minColumn + clamped;
    return column.clamp(data.minColumn, data.maxColumn);
  }

  @override
  EditorRenderLine renderLine(int viewLineNumber) {
    final ViewLineRenderingData data =
        _viewModel.getViewLineRenderingData(viewLineNumber) as ViewLineRenderingData;
    return EditorRenderLine(
      viewLineNumber: viewLineNumber,
      modelLineNumber: _toModelLine(viewLineNumber),
      content: data.content,
      minColumn: data.minColumn,
      maxColumn: data.maxColumn,
      continuesWithWrappedLine: data.continuesWithWrappedLine,
      tokens: data.tokens,
      startVisibleColumn: data.startVisibleColumn,
    );
  }
}
