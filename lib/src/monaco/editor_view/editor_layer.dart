// The layer contract every view part implements.
//
// Monaco's rendering is a stack of DOM elements appended in a fixed order (see
// `view.ts`), so "which layer covers which" comes from append order. Flutter has
// no z-index on a `Canvas`: the same guarantee comes from calling the layers in
// order. This file makes that order explicit and testable instead of implicit in
// a `paint()` body.
//
// 1:1 reference: `src/vs/editor/browser/view.ts` wires
//
//   contentViewOverlays:  CurrentLineHighlight → Selections → IndentGuides →
//                         Decorations → Whitespace → WordWrapIndicator
//   then:                 ViewLines
//   then:                 ViewContentWidgets
//   then:                 ViewCursors
//   then:                 ViewOverlayWidgets → Rulers → Minimap
//
// A pixel painted later wins. Anything that must sit *under* the text (selection
// background, indent guides, current-line highlight) therefore goes before
// [EditorLayerKind.viewLines], and the caret goes after it.

import 'dart:ui' show Canvas, Rect, Size;

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'view_layout.dart';
import 'view_model.dart';

/// The layers this editor paints, in ascending paint order.
///
/// The declaration order **is** the paint order — [EditorLayerStack] sorts by
/// index, so adding a layer in the wrong place is a visible bug rather than a
/// silent one.
enum EditorLayerKind {
  /// Editor background, line-number gutter background, current-line highlight.
  background,

  /// Selection rectangles (behind the glyphs).
  selections,

  /// Indent guide lines.
  indentGuides,

  /// Decoration backgrounds (diff line highlights, inline char highlights,
  /// diagonal spacers). Painted above indent guides and below the glyphs.
  contentDecorations,

  /// The text itself, one row per view line.
  viewLines,

  /// Carets and selection handles (above the text).
  viewCursors,

  /// Diagnostic squiggles and other in-line decorations.
  decorations,
}

/// Geometry the layers need, resolved once per frame.
///
/// Kept as a value object rather than a mutable context so a layer cannot
/// accidentally mutate what a later layer reads.
class EditorLayerGeometry {
  const EditorLayerGeometry({
    required this.viewport,
    required this.scrollTop,
    required this.scrollLeft,
    required this.lineHeight,
    required this.charWidth,
    required this.contentLeft,
    required this.paddingTop,
    required this.firstVisibleLine,
    required this.lastVisibleLine,
    this.columnOffset,
    this.layout,
  });

  /// The editor's box.
  final Size viewport;

  /// Vertical scroll position in pixels.
  final double scrollTop;

  /// Horizontal scroll position in pixels.
  final double scrollLeft;

  /// Default row height.
  ///
  /// With a per-frame [layout] the height of a specific row is
  /// [lineHeightFor]; this field remains the default (and the only height on
  /// the fixed-height fast path).
  final double lineHeight;
  final double charWidth;

  /// Left edge of the text area (gutter + padding). Layers that draw text use
  /// this; layers that draw full-width backgrounds do not.
  final double contentLeft;

  final double paddingTop;

  /// 1-based inclusive range of model lines to paint.
  final int firstVisibleLine;
  final int lastVisibleLine;

  /// Real glyph offset for a column, when the font is not strictly monospaced.
  ///
  /// `columnLeft` assumes every character advances by `charWidth`, which is exact for a
  /// monospace font and wrong for anything else — a proportional fallback, a ligature, a
  /// theme that swaps in a different family. When that assumption cannot be relied on, the
  /// host supplies this hook and the geometry queries the row's shaped text instead.
  ///
  /// Null means "monospace is exact", which is the common case and costs nothing.
  final double Function(int lineNumber, int column)? columnOffset;

  /// The vertical layout this geometry was derived from (WP3).
  ///
  /// When supplied, vertical queries delegate to it, so layers that ask
  /// [lineTop] / [lineHeightFor] see the same custom row heights and view zone
  /// offsets as the rows. Null keeps the legacy fixed-height arithmetic, which
  /// is what standalone `EditorLayerGeometry` constructions (tests, previews)
  /// rely on.
  final ViewLayout? layout;

  /// Vertical offset of a model line's top edge, in canvas coordinates.
  ///
  /// With a [layout] this is `ViewLayout.lineTop` (which includes padding,
  /// custom heights and any view zones above the line) minus the scroll offset.
  double lineTop(int lineNumber) {
    final ViewLayout? resolved = layout;
    if (resolved != null) return resolved.lineTop(lineNumber) - scrollTop;
    return paddingTop + (lineNumber - 1) * lineHeight - scrollTop;
  }

  /// 1:1: `getLineHeightForLineNumber` — the resolved height of [lineNumber].
  ///
  /// Delegates to [layout] when present; otherwise every row has [lineHeight].
  double lineHeightFor(int lineNumber) =>
      layout?.lineHeightFor(lineNumber) ?? lineHeight;

  /// Horizontal offset of a column's left edge, in canvas coordinates.
  ///
  /// [lineNumber] is optional but should be passed when the font may be proportional: with
  /// it the exact shaped offset is used, without it the monospace assumption is applied.
  double columnLeft(int column, {int? lineNumber}) {
    final double Function(int, int)? exact = columnOffset;
    if (exact != null && lineNumber != null) {
      return contentLeft + exact(lineNumber, column) - scrollLeft;
    }
    return contentLeft + (column - 1) * charWidth - scrollLeft;
  }

  /// Whether a line is inside the painted window.
  bool isLineVisible(int lineNumber) =>
      lineNumber >= firstVisibleLine && lineNumber <= lastVisibleLine;

  /// The text area rect (everything right of the gutter).
  Rect get textArea => Rect.fromLTWH(
    contentLeft,
    0,
    viewport.width - contentLeft,
    viewport.height,
  );

  /// The full editor rect.
  Rect get fullArea => Rect.fromLTWH(0, 0, viewport.width, viewport.height);
}

/// Everything a layer may read while painting.
class EditorLayerContext {
  const EditorLayerContext({
    required this.canvas,
    required this.document,
    required this.geometry,
    required this.selection,
    required this.selections,
    required this.focused,
    this.caretPositions = const <Position>[],
    this.viewModel,
  });

  final Canvas canvas;
  final Document document;
  final EditorLayerGeometry geometry;

  /// The primary selection (the caret when it is empty).
  final Range selection;

  /// All selections, primary first.
  final List<Range> selections;

  /// Active-end positions for each selection, in the same order as
  /// [selections]. A non-empty selection still draws a caret at its active
  /// end in Monaco; without these positions a normalized [Range] cannot tell
  /// which end is active.
  final List<Position> caretPositions;

  /// Model↔view line projection, when the view has one. Layers use it to put
  /// selections/cursors/decorations into the same view-line space as the rows.
  final ViewModel? viewModel;

  /// Whether the editor has focus (a caret is hidden when it does not).
  final bool focused;
}

/// One renderable layer.
///
/// A layer is stateless between frames: everything it needs arrives in the
/// context, so a layer can be reordered or reused by a different editor without
/// carrying stale state.
abstract class EditorLayer {
  const EditorLayer();

  /// Which slot this layer occupies. Determines paint order.
  EditorLayerKind get kind;

  /// Draws one frame.
  void paint(EditorLayerContext context);

  /// Whether this layer needs repainting when only the caret moved.
  ///
  /// Lets the stack skip the text layer (the expensive one) for caret blinks.
  bool get repaintsOnCaretOnly => false;

  /// A human-readable name, for tests and debug overlays.
  String get debugName => kind.name;
}
