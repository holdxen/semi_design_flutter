// Indent guides layer: the vertical rules that mark indentation levels.
//
// 1:1 reference: `viewParts/indentGuides` (`IndentGuidesOverlay`), the third
// dynamic overlay of `contentViewOverlays` — above selections, below the glyphs.
//
// `IndentGuidesOverlay` is one of the more involved overlays upstream: it reads
// `ViewLineRenderingData` for the active indent guide, honours
// `bracketPairGuides`, and draws highlighted guides for the cursor's scope. This
// layer mirrors the plain indentation guides (`editor.guides.indentation`):
// the per-line guide count comes from `TextModel.guides.getLinesIndentGuides`,
// the active scope from `TextModel.guides.getActiveIndentGuide`. Bracket-pair
// guides are a separate concern that is not wired yet.

import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show Offset, Paint, PaintingStyle;

import '../../textbuffer/document.dart';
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

  /// 1-based view line this row paints (a model line when not wrapped).
  final int lineNumber;

  /// The 1-based *column* of each guide on this line.
  ///
  /// Columns rather than pixel offsets: a guide follows the line's own tab
  /// expansion, so the layer converts with the row's metrics.
  final List<int> levels;

  /// The 1-based guide level the cursor's scope highlights (drawn brighter), or
  /// null. This is a level index into [levels], not a column.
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
      // Guides span the row's resolved height: a custom-height row (for example a
      // taller decorated line) or a line shifted by a view zone above it must not
      // stop at the default row height.
      final double bottom = top + g.lineHeightFor(row.lineNumber);
      for (int i = 0; i < row.levels.length; i++) {
        final int column = row.levels[i];
        final double x = g.columnLeft(column, lineNumber: row.lineNumber);
        final bool isActive = row.activeLevel == i + 1;
        context.canvas.drawLine(
          Offset(x + lineWidth / 2, top),
          Offset(x + lineWidth / 2, bottom),
          isActive ? active : plain,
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

/// Computes guides from the document, mirroring Monaco's
/// `TextModel.guides.getLinesIndentGuides` + `getActiveIndentGuide`.
///
/// 1:1: a content line gets `ceil(indent / tabSize)` guides, placed at visible
/// columns `(level - 1) * tabSize + 1` (so level 1 sits at the start of the
/// line). Whitespace-only lines inherit their guide count from the nearest
/// content lines above and below. The active guide covers the whole indent
/// scope of the primary cursor, not just the cursor's own line.
///
/// The per-line indent itself is the upstream `common/model/utils.ts` export
/// [computeIndentLevel]; this row list only exposes its tab-stop-rounded guide
/// counts.
List<IndentGuideRow> computeSimpleIndentGuides(
  EditorLayerContext context, {
  required int tabSize,
  bool highlightActiveIndentGuide = true,
}) {
  final int indentSize = tabSize < 1 ? 1 : tabSize;
  final EditorLayerGeometry g = context.geometry;
  final Document document = context.document;
  final ViewModel? viewModel = context.viewModel;
  final _IndentGuidesData data = _IndentGuidesData(document, indentSize);

  // Visible rows may map onto wrapped or folded model lines: resolve the model
  // lines they cover once, for both guide rows and the active scope bounds.
  int modelLineOfRow(int row) {
    if (viewModel == null) return row;
    if (row > viewModel.viewLineCount) return document.getLineCount() + 1;
    return viewModel.getLine(row).modelLineNumber;
  }

  final int firstModelLine = modelLineOfRow(g.firstVisibleLine)
      .clamp(1, document.getLineCount());
  final int lastModelLine = modelLineOfRow(g.lastVisibleLine)
      .clamp(1, document.getLineCount());

  _ActiveIndentGuide? active;
  if (highlightActiveIndentGuide) {
    final int caretLine = context.selection.startLineNumber.clamp(
      1,
      document.getLineCount(),
    );
    active = data.activeGuide(caretLine, firstModelLine, lastModelLine);
  }

  final List<IndentGuideRow> rows = <IndentGuideRow>[];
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
    if (line < 1 || line > document.getLineCount()) break;

    final int count = data.guideCount(line);
    if (count <= 0) continue;

    final List<int> levels = <int>[
      for (int level = 1; level <= count; level++) (level - 1) * indentSize + 1,
    ];

    int? activeLevel;
    if (active != null &&
        active.indent > 0 &&
        line >= active.startLineNumber &&
        line <= active.endLineNumber) {
      activeLevel = active.indent;
    }

    rows.add(
      IndentGuideRow(lineNumber: row, levels: levels, activeLevel: activeLevel),
    );
  }

  return rows;
}

/// 1:1: `computeIndentLevel` — returns the visible indent in columns, or -1 for
/// a whitespace-only line. Tabs expand to the next `tabSize` stop.
///
/// Public because it is the upstream `common/model/utils.ts` export
/// `computeIndentLevel` that `model.line.test.ts` asserts directly (the row
/// list of [computeSimpleIndentGuides] only reveals the tab-stop-rounded guide
/// *counts*, not the raw indent columns).
int computeIndentLevel(String line, int tabSize) {
  int indent = 0;
  int i = 0;
  final int len = line.length;
  while (i < len) {
    final int c = line.codeUnitAt(i);
    if (c == 0x20) {
      indent++;
    } else if (c == 0x09) {
      indent = indent - indent % tabSize + tabSize;
    } else {
      break;
    }
    i++;
  }
  if (i == len) return -1;
  return indent;
}

/// Lazily resolved per-line indent data for one frame.
class _IndentGuidesData {
  _IndentGuidesData(this.document, this.indentSize);

  final Document document;
  final int indentSize;
  final Map<int, int> _indents = <int, int>{};

  int get lineCount => document.getLineCount();

  /// Visible indent columns, or -1 for a whitespace-only line.
  int indentOf(int line) => _indents.putIfAbsent(
    line,
    () => computeIndentLevel(document.getLineContent(line), indentSize),
  );

  /// Nearest content line above [line], or null.
  int? _aboveContentIndent(int line) {
    for (int l = line - 1; l >= 1; l--) {
      final int indent = indentOf(l);
      if (indent >= 0) return indent;
    }
    return null;
  }

  /// Nearest content line below [line], or null.
  int? _belowContentIndent(int line) {
    for (int l = line + 1; l <= lineCount; l++) {
      final int indent = indentOf(l);
      if (indent >= 0) return indent;
    }
    return null;
  }

  /// 1:1: `_getIndentLevelForWhitespaceLine` (offSide is false here; the port
  /// has no language folding rules yet).
  int _whitespaceLineLevel(int above, int below) {
    if (above < 0 || below < 0) return 0;
    if (above < below) return 1 + above ~/ indentSize;
    if (above == below) return (below + indentSize - 1) ~/ indentSize;
    return 1 + below ~/ indentSize;
  }

  /// 1:1: one entry of `getLinesIndentGuides`.
  int guideCount(int line) {
    final int indent = indentOf(line);
    if (indent >= 0) {
      return (indent + indentSize - 1) ~/ indentSize;
    }
    final int? above = _aboveContentIndent(line);
    final int? below = _belowContentIndent(line);
    if (above == null || below == null) return 0;
    return _whitespaceLineLevel(above, below);
  }

  /// 1:1: `getActiveIndentGuide` — the indent scope of [lineNumber], bounded
  /// by [minLineNumber] / [maxLineNumber].
  _ActiveIndentGuide activeGuide(
    int lineNumber,
    int minLineNumber,
    int maxLineNumber,
  ) {
    int startLineNumber = 0;
    bool goUp = true;
    int endLineNumber = 0;
    bool goDown = true;
    int indent = 0;
    int initialIndent = 0;

    int indentLevelAt(int line) {
      final int currentIndent = indentOf(line);
      if (currentIndent >= 0) {
        return (currentIndent + indentSize - 1) ~/ indentSize;
      }
      final int? above = _aboveContentIndent(line);
      final int? below = _belowContentIndent(line);
      return _whitespaceLineLevel(above ?? -1, below ?? -1);
    }

    for (int distance = 0; goUp || goDown; distance++) {
      final int upLineNumber = lineNumber - distance;
      final int downLineNumber = lineNumber + distance;

      if (distance > 1 && (upLineNumber < 1 || upLineNumber < minLineNumber)) {
        goUp = false;
      }
      if (distance > 1 &&
          (downLineNumber > lineCount || downLineNumber > maxLineNumber)) {
        goDown = false;
      }
      if (distance > 50000) {
        goUp = false;
        goDown = false;
      }

      int upLineIndentLevel = -1;
      if (goUp && upLineNumber >= 1) {
        upLineIndentLevel = indentLevelAt(upLineNumber);
      }

      int downLineIndentLevel = -1;
      if (goDown && downLineNumber <= lineCount) {
        downLineIndentLevel = indentLevelAt(downLineNumber);
      }

      if (distance == 0) {
        initialIndent = upLineIndentLevel;
        continue;
      }

      if (distance == 1) {
        if (downLineNumber <= lineCount &&
            downLineIndentLevel >= 0 &&
            initialIndent + 1 == downLineIndentLevel) {
          // This is the beginning of a scope: highlight the child scope, not
          // the parent scope.
          goUp = false;
          startLineNumber = downLineNumber;
          endLineNumber = downLineNumber;
          indent = downLineIndentLevel;
          continue;
        }

        if (upLineNumber >= 1 &&
            upLineIndentLevel >= 0 &&
            upLineIndentLevel - 1 == initialIndent) {
          // This is the end of a scope.
          goDown = false;
          startLineNumber = upLineNumber;
          endLineNumber = upLineNumber;
          indent = upLineIndentLevel;
          continue;
        }

        startLineNumber = lineNumber;
        endLineNumber = lineNumber;
        indent = initialIndent;
        if (indent == 0) {
          return _ActiveIndentGuide(
            startLineNumber: startLineNumber,
            endLineNumber: endLineNumber,
            indent: indent,
          );
        }
      }

      if (goUp) {
        if (upLineIndentLevel >= indent) {
          startLineNumber = upLineNumber;
        } else {
          goUp = false;
        }
      }
      if (goDown) {
        if (downLineIndentLevel >= indent) {
          endLineNumber = downLineNumber;
        } else {
          goDown = false;
        }
      }
    }

    return _ActiveIndentGuide(
      startLineNumber: startLineNumber,
      endLineNumber: endLineNumber,
      indent: indent,
    );
  }
}

class _ActiveIndentGuide {
  const _ActiveIndentGuide({
    required this.startLineNumber,
    required this.endLineNumber,
    required this.indent,
  });

  final int startLineNumber;
  final int endLineNumber;
  final int indent;
}
