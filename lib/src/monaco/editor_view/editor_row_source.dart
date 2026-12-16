// The row source: what the viewport renders, decoupled from where rows come from.
//
// Before this file the viewport read `document.getLineContent(line)` directly, which
// silently asserted "model line number == view line number". That holds only when
// nothing is folded and nothing is wrapped. Once a `ViewModel` exists, the two spaces
// diverge and every consumer of a row number has to say which space it means.
//
// So the viewport stops asking the document and asks a source instead:
//
//   `_ModelLineSource`    one row per model line   (no ViewModel; today's behaviour)
//   `_ViewModelLineSource` one row per *view* line (folding, wrapping)
//
// The second is the interesting one. For a folded document a view line's content is a
// slice of a model line, and its `spans` must be *re-sliced* too — otherwise a wrapped
// row would paint the colours of the row's start over the wrong characters. That
// re-slicing is the only non-obvious part of this file.
//
// Why an abstract class rather than a nullable `ViewModel` field: the two sources have
// different line counts, different text, and different spans, and a null check at each
// of those three points is exactly the kind of duplication that drifts.

import 'bracket_pair_colorizer.dart';
import 'syntax_highlighter.dart';
import 'view_model.dart';

/// Supplies the rows a viewport should render.
abstract class EditorRowSource {
  /// Number of rows, i.e. the length of the scrollable content.
  int get rowCount;

  /// The text of row [rowNumber] (1-based), without any terminator.
  String textOf(int rowNumber);

  /// Syntax spans for row [rowNumber], in row-local offsets.
  List<SyntaxSpan> spansOf(int rowNumber);

  /// 括号颜色槽位（row-local 字符偏移 → colorIndex），没有括号着色时为空。
  Map<int, int> bracketColorsOf(int rowNumber);

  /// The model line this row came from, for a line-number gutter and for hit-testing.
  int modelLineOf(int rowNumber);

  /// Visual indentation columns prepended to this row (`wrappingIndent`).
  int indentOf(int rowNumber);

  /// 1-based model column where this row's text starts.
  int startColumnOf(int rowNumber);

  /// Whether the row begins a wrapped continuation of the previous row.
  bool isContinuation(int rowNumber);

  /// Whether the row is the visible head of a collapsed fold.
  bool isFoldStart(int rowNumber);

  /// Whether row numbers are view-space (`true`) or model-space (`false`).
  bool get isViewSpace;

  /// Called for each row the viewport materialises, so a lazily-tokenizing source can
  /// observe how far it had to run.
  ///
  /// An abstract member with a documented contract rather than a default no-op: Dart's
  /// `implements` does not inherit bodies, so a default here would silently be missing
  /// from both sources anyway.
  void onRowMaterialised(int rowNumber);
}

/// One row per **model** line — the source used when no `ViewModel` is supplied.
///
/// This is the pre-folding behaviour, kept as a distinct class so the common case does
/// not pay for the view-space indirection.
class ModelLineRowSource implements EditorRowSource {
  ModelLineRowSource({
    required this.lineCount,
    required this.lineText,
    this.highlighter,
    this.bracketColorizer,
  });

  final int lineCount;

  /// Reads a model line's text. Typically `document.getLineContent`.
  final String Function(int lineNumber) lineText;

  final SyntaxHighlighter? highlighter;

  final BracketColorizer? bracketColorizer;

  @override
  int get rowCount => lineCount;

  @override
  String textOf(int rowNumber) => lineText(rowNumber);

  @override
  List<SyntaxSpan> spansOf(int rowNumber) {
    final SyntaxHighlighter? h = highlighter;
    if (h == null) return const <SyntaxSpan>[];
    return h.spansFor(rowNumber, lineText, totalLines: lineCount);
  }

  @override
  Map<int, int> bracketColorsOf(int rowNumber) {
    final BracketColorizer? c = bracketColorizer;
    if (c == null) return const <int, int>{};
    return c.colorsFor(rowNumber, lineText, totalLines: lineCount);
  }

  @override
  int modelLineOf(int rowNumber) => rowNumber;

  @override
  int indentOf(int rowNumber) => 0;

  @override
  int startColumnOf(int rowNumber) => 1;

  @override
  bool isContinuation(int rowNumber) => false;

  @override
  bool isFoldStart(int rowNumber) => false;

  /// Model space and view space coincide here by construction.
  @override
  bool get isViewSpace => false;

  @override
  void onRowMaterialised(int rowNumber) {}
}

/// One row per **view** line — folding and wrapping become visible.
class ViewModelRowSource implements EditorRowSource {
  ViewModelRowSource({
    required this.viewModel,
    this.highlighter,
    this.bracketColorizer,
  });

  final ViewModel viewModel;
  final SyntaxHighlighter? highlighter;
  final BracketColorizer? bracketColorizer;

  @override
  int get rowCount => viewModel.viewLineCount;

  @override
  bool get isViewSpace => true;

  @override
  String textOf(int rowNumber) => viewModel.getLine(rowNumber).content;

  @override
  int modelLineOf(int rowNumber) =>
      viewModel.getLine(rowNumber).modelLineNumber;

  @override
  int indentOf(int rowNumber) => viewModel.getLine(rowNumber).indent;

  @override
  int startColumnOf(int rowNumber) => viewModel.getLine(rowNumber).startColumn;

  @override
  bool isContinuation(int rowNumber) =>
      rowNumber > 1 && viewModel.getLine(rowNumber - 1).continuesWrappedLine;

  @override
  bool isFoldStart(int rowNumber) =>
      viewModel.getLine(rowNumber).isCollapsedFoldStart;

  @override
  void onRowMaterialised(int rowNumber) {
    // Tokenizing happens inside `spansOf`, so there is nothing left to record. The hook
    // exists because a source that tokenized *lazily* (e.g. a background pass) would
    // need it, and adding it later would change the interface.
  }

  /// Spans for a view line, re-sliced from the model line's spans.
  ///
  /// The highlighter works in model coordinates: it tokenizes whole model lines. A view
  /// line covers model columns `[startColumn, endColumn]`, so its spans are whatever
  /// overlaps that window, clipped and shifted to start at 0.
  ///
  /// A clipped span keeps its original colour — a `string` that started before the wrap
  /// point is still a string on the continuation row. What changes is only the offset.
  ///
  /// For a fold head the row shows the head line's text, which is exactly the model
  /// line, so this is the identity mapping there. It goes through the same path anyway
  /// rather than special-casing, because a fold head and a wrap segment are both "a
  /// window onto a model line" and one implementation is easier to trust.
  @override
  List<SyntaxSpan> spansOf(int rowNumber) {
    final SyntaxHighlighter? h = highlighter;
    if (h == null) return const <SyntaxSpan>[];

    final ViewLine viewLine = viewModel.getLine(rowNumber);

    // Column range of this row, converted to model offsets. `startColumn` and
    // `endColumn` are inclusive character columns (see `ViewLine.endColumn`), while the
    // highlighter's spans are `[start, end)` offsets.
    final int windowStart = viewLine.startColumn - 1;
    final int windowEnd = viewLine.endColumn;

    // A full model line: no clipping needed, and returning the cached list avoids
    // re-allocating it on every frame for the overwhelmingly common unwrapped case.
    if (windowStart == 0 &&
        windowEnd >= _modelLineLength(viewLine.modelLineNumber)) {
      return h.spansFor(
        viewLine.modelLineNumber,
        _modelLineText,
        totalLines: _modelLineCount,
      );
    }

    final List<SyntaxSpan> modelSpans = h.spansFor(
      viewLine.modelLineNumber,
      _modelLineText,
      totalLines: _modelLineCount,
    );

    final List<SyntaxSpan> clipped = <SyntaxSpan>[];
    for (final SyntaxSpan span in modelSpans) {
      if (span.end <= windowStart) continue;
      if (span.start >= windowEnd) break;

      final int start = span.start < windowStart ? windowStart : span.start;
      final int end = span.end > windowEnd ? windowEnd : span.end;
      if (end <= start) continue;

      clipped.add(
        SyntaxSpan(
          start: start - windowStart,
          end: end - windowStart,
          foreground: span.foreground,
          background: span.background,
          fontStyle: span.fontStyle,
        ),
      );
    }
    return clipped;
  }

  @override
  Map<int, int> bracketColorsOf(int rowNumber) {
    final BracketColorizer? c = bracketColorizer;
    if (c == null) return const <int, int>{};
    final ViewLine viewLine = viewModel.getLine(rowNumber);
    final Map<int, int> modelColors = c.colorsFor(
      viewLine.modelLineNumber,
      _modelLineText,
      totalLines: _modelLineCount,
    );
    if (modelColors.isEmpty) return const <int, int>{};

    final int windowStart = viewLine.startColumn - 1;
    final int windowEnd = viewLine.endColumn;
    if (windowStart == 0 &&
        windowEnd >= _modelLineLength(viewLine.modelLineNumber)) {
      return modelColors;
    }
    final Map<int, int> clipped = <int, int>{};
    modelColors.forEach((int offset, int colorIndex) {
      if (offset >= windowStart && offset < windowEnd) {
        clipped[offset - windowStart] = colorIndex;
      }
    });
    return clipped;
  }

  // The highlighter's `spansFor` takes a text-reader over *model* lines. The view model
  // knows the document, so these delegate through it rather than duplicating the
  // document reference here.
  String _modelLineText(int lineNumber) =>
      viewModel.model.getLineContent(lineNumber);

  int get _modelLineCount => viewModel.model.getLineCount();

  int _modelLineLength(int lineNumber) =>
      viewModel.model.getLineContent(lineNumber).length;
}
