// Indent guides layer: the vertical rules that mark indentation levels.
//
// 1:1 reference: `viewParts/indentGuides` (`IndentGuidesOverlay`), the third
// dynamic overlay of `contentViewOverlays` — above selections, below the glyphs.
//
// `IndentGuidesOverlay` is one of the more involved overlays upstream: it reads
// `ViewLineRenderingData` for the active indent guide, honours
// `bracketPairGuides`, and draws highlighted guides for the cursor's scope. This
// skeleton keeps the geometry and the option surface; the guide *computation*
// (which levels exist, which line is the active scope) is a separate concern that
// the document/view-model layer will supply.

import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show Offset, Paint, PaintingStyle;

import '../editor_layer.dart';
import '../view_model.dart';

/// The indent guides for one painted row.
///
/// Kept as plain data so the layer stays stateless: whoever computes guides (the
/// view model, later) hands them in with the context.
class IndentGuideRow {
  const IndentGuideRow({
    required this.lineNumber,
    required this.levels,
    this.activeLevel,
  });

  /// 1-based model line.
  final int lineNumber;

  /// The 1-based *column* of each guide on this line.
  ///
  /// Columns rather than pixel offsets: a guide follows the line's own tab
  /// expansion, so the layer converts with the row's metrics.
  final List<int> levels;

  /// The level the cursor currently sits in (drawn brighter), or null.
  final int? activeLevel;
}

/// Paints indent guides.
class EditorIndentGuidesLayer extends EditorLayer {
  const EditorIndentGuidesLayer({
    this.guideColor,
    this.activeGuideColor,
    this.lineWidth = 1,
    this.tabSize = 4,
  });

  /// 1:1: `editorIndentGuide.background1`.
  final Color? guideColor;

  /// 1:1: `editorIndentGuide.activeBackground1`.
  final Color? activeGuideColor;

  /// 1:1: `editorIndentGuide.background1`'s width, in logical pixels.
  final double lineWidth;

  /// Indentation width used when no host-provided guide rows exist.
  final int tabSize;

  @override
  EditorLayerKind get kind => EditorLayerKind.indentGuides;

  @override
  String get debugName => 'indentGuides';

  @override
  void paint(EditorLayerContext context) {
    final Color? base = guideColor;
    if (base == null) return;

    final List<IndentGuideRow> rows = _rowsOf(context);
    if (rows.isEmpty) return;

    final Paint plain = Paint()
      ..color = base
      ..style = PaintingStyle.stroke
      ..strokeWidth = lineWidth;
    final Paint active = Paint()
      ..color = activeGuideColor ?? base
      ..style = PaintingStyle.stroke
      ..strokeWidth = lineWidth;

    final EditorLayerGeometry g = context.geometry;
    for (final IndentGuideRow row in rows) {
      if (!g.isLineVisible(row.lineNumber)) continue;
      final double top = g.lineTop(row.lineNumber);
      final double bottom = top + g.lineHeight;
      for (final int column in row.levels) {
        final double x = g.columnLeft(column);
        context.canvas.drawLine(
          Offset(x + lineWidth / 2, top),
          Offset(x + lineWidth / 2, bottom),
          column == row.activeLevel ? active : plain,
        );
      }
    }
  }

  /// The rows to paint.
  ///
  /// Overridden by the caller-provided [rows] when set; otherwise empty. The
  /// indirection exists so the layer can be driven from a view model later
  /// without changing this file.
  List<IndentGuideRow> _rowsOf(EditorLayerContext context) =>
      indentGuideRowsForContext?.call(context) ??
      computeSimpleIndentGuides(context, tabSize: tabSize);
}

/// Supplies indent guides for a frame.
///
/// A function rather than a field on the layer so `EditorIndentGuidesLayer` stays
/// `const`-constructible and free of per-editor state.
List<IndentGuideRow> Function(EditorLayerContext context)?
indentGuideRowsForContext;

/// Computes guides from the document, for the common "indent every N columns"
/// case.
///
/// 1:1: `IndentGuidesOverlay`'s default path (no bracket-pair guides, no
/// highlighter): a guide at every `tabSize` columns that the line indents past.
List<IndentGuideRow> computeSimpleIndentGuides(
  EditorLayerContext context, {
  required int tabSize,
  bool highlightActiveIndentGuide = true,
}) {
  final EditorLayerGeometry g = context.geometry;
  final List<IndentGuideRow> rows = <IndentGuideRow>[];

  final int caretLine = context.selection.startLineNumber;
  final int caretColumn = context.selection.startColumn;

  final ViewModel? viewModel = context.viewModel;
  for (int row = g.firstVisibleLine; row <= g.lastVisibleLine; row++) {
    final int line;
    if (viewModel != null) {
      if (row > viewModel.viewLineCount) break;
      final int modelLine = viewModel.getLine(row).modelLineNumber;
      // Wrapped continuation rows do not repeat the indent guides.
      if (row > 1 && viewModel.getLine(row - 1).modelLineNumber == modelLine) {
        continue;
      }
      line = modelLine;
    } else {
      line = row;
    }
    if (line > context.document.getLineCount()) break;
    final String content = context.document.getLineContent(line);
    final int indent = _leadingWhitespaceLength(content);
    if (indent < tabSize) continue;

    // A guide marks the *start* of each indent level: level 1 begins at
    // column tabSize+1, level 2 at 2*tabSize+1, and so on. The last guide
    // therefore sits at `indent + 1` when `indent` is a multiple of tabSize.
    final List<int> levels = <int>[];
    for (int column = tabSize + 1; column <= indent + 1; column += tabSize) {
      levels.add(column);
    }

    int? activeLevel;
    if (highlightActiveIndentGuide && line == caretLine) {
      // The caret's own indent level, if it sits past the first guide.
      final int caretIndent = _leadingWhitespaceLength(content);
      if (caretColumn > tabSize + 1 && caretIndent >= tabSize) {
        activeLevel =
            tabSize + 1 + ((caretColumn - 1) ~/ tabSize - 1) * tabSize;
      }
    }

    rows.add(
      IndentGuideRow(lineNumber: row, levels: levels, activeLevel: activeLevel),
    );
  }

  return rows;
}

int _leadingWhitespaceLength(String line) {
  int i = 0;
  while (i < line.length) {
    final int c = line.codeUnitAt(i);
    if (c != 0x20 && c != 0x09) break;
    i++;
  }
  return i;
}
