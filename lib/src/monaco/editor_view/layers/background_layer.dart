// Background layers: the editor surface and the current-line highlight.
//
// 1:1 reference: `viewParts/viewBackground` + `viewParts/currentLineHighlight`
// (`CurrentLineHighlightOverlay`, the first dynamic overlay of
// `contentViewOverlays`).
//
// Both paint *under* everything else, so they live in [EditorLayerKind.background]
// — but the current-line strip must stay above the plain surface. Two layers, not
// one, so each stays replaceable on its own.

import 'dart:ui' as ui show Color;

import 'package:flutter/painting.dart' show Paint, PaintingStyle, Rect;

import '../../textbuffer/range.dart';
import '../editor_layer.dart';

/// The plain editor surface.
///
/// Paints the whole viewport once. Kept as a layer (rather than a canvas
/// `drawColor` before the stack runs) so the background is part of the snapshot,
/// which matters once layers are painted to an intermediate image for caching.
class EditorBackgroundLayer extends EditorLayer {
  const EditorBackgroundLayer({required this.color});

  /// 1:1: `editor.background`.
  final ui.Color color;

  @override
  EditorLayerKind get kind => EditorLayerKind.background;

  @override
  String get debugName => 'background';

  @override
  void paint(EditorLayerContext context) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    context.canvas.drawRect(context.geometry.fullArea, paint);
  }
}

/// The current line's highlight strip.
///
/// 1:1: `CurrentLineHighlightOverlay.prepareRender` +
/// `AbstractLineHighlightOverlay._shouldRenderInContent`
/// (`currentLineHighlight.ts:191-198`): painted when the option is `line`/
/// `all` (the layer is only added for those modes), the selection is empty,
/// the cursor line is visible, and — when `editor.renderLineHighlightOnlyWhenFocus`
/// is on — the editor is focused (`_shouldRenderInContent`'s
/// `!onlyWhenFocus || _focused`).
///
/// The fill colour follows the theming participant
/// (`currentLineHighlight.ts:237-263`): `.monaco-editor.focused .view-overlays
/// .current-line { background-color: editor.lineHighlightBackground }`,
/// `.monaco-editor .view-overlays .current-line { background-color:
/// editor.inactiveLineHighlightBackground }` — so an unfocused editor keeps
/// the highlight with the inactive colour (which defaults to the active one:
/// `editorColorRegistry.ts:15` registers it with `editorLineHighlight` as its
/// default).
class EditorCurrentLineLayer extends EditorLayer {
  const EditorCurrentLineLayer({
    required this.color,
    this.inactiveColor,
    this.renderOnFocus = false,
    this.borderColor,
  });

  /// `editor.lineHighlightBackground` while the editor is focused.
  final ui.Color color;

  /// 1:1: `editor.inactiveLineHighlightBackground` while the editor is
  /// unfocused; null falls back to [color], matching the registry default
  /// (`editorColorRegistry.ts:15` registers it with `editorLineHighlight`).
  final ui.Color? inactiveColor;

  /// 1:1: `editor.renderLineHighlightOnlyWhenFocus` (`currentLineHighlight.ts:
  /// 116-123,191-198`): when true, skip the layer while the editor is unfocused.
  final bool renderOnFocus;

  /// `editor.lineHighlightBorder`, when the theme sets one.
  final ui.Color? borderColor;

  @override
  EditorLayerKind get kind => EditorLayerKind.background;

  @override
  String get debugName => 'currentLine';

  @override
  bool get repaintsOnCaretOnly => true;

  @override
  void paint(EditorLayerContext context) {
    if (renderOnFocus && !context.focused) return;
    // The content-area highlight is hidden while a selection exists; Monaco
    // still highlights the margin, which is a separate part in our view.
    if (!context.selection.isEmptyRange()) return;

    final int line =
        context.viewModel?.modelToViewLine(
          context.selection.startLineNumber,
          context.selection.startColumn,
        ) ??
        context.selection.startLineNumber;
    if (!context.geometry.isLineVisible(line)) return;

    final EditorLayerGeometry g = context.geometry;
    final double top = g.lineTop(line);
    final double rowHeight = g.lineHeightFor(line);
    final double width = g.viewport.width - g.contentLeft;

    final ui.Color fillColor = context.focused
        ? color
        : (inactiveColor ?? color);
    if (fillColor.a > 0) {
      final Paint paint = Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill;
      context.canvas.drawRect(
        Rect.fromLTWH(g.contentLeft, top, width, rowHeight),
        paint,
      );
    }

    final ui.Color? border = borderColor;
    if (border != null) {
      final Paint borderPaint = Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      context.canvas.drawRect(
        Rect.fromLTWH(g.contentLeft, top, width, rowHeight).deflate(1),
        borderPaint,
      );
    }
  }
}

/// A theme colour carrier so this file does not depend on the theme system.
///
/// 1:1: the theme resolves `editor.lineHighlightBackground` etc.; the skeleton
/// only needs the resulting colour, so the resolution stays outside.
class EditorLayerColors {
  const EditorLayerColors({
    required this.background,
    required this.foreground,
    required this.selection,
    required this.currentLine,
    this.inactiveLineHighlight,
    this.currentLineBorder,
    this.inactiveSelection,
    this.indentGuide,
    this.indentGuideActive,
    this.cursor,
    this.cursorBackground,
    this.scrollbarSlider,
    this.scrollbarSliderHover,
    this.scrollbarSliderActive,
    this.minimapSlider,
    this.minimapBackground,
    this.buttonForeground,
    this.buttonBackground,
    this.buttonHoverBackground,
    this.buttonBorder,
  });

  final ui.Color background;
  final ui.Color foreground;
  final ui.Color selection;

  /// 1:1: `editor.inactiveSelectionBackground` — used while the editor is unfocused.
  final ui.Color? inactiveSelection;

  /// 1:1: `editor.lineHighlightBackground` — the current line's fill while
  /// the editor is focused (`currentLineHighlight.ts:244-245`).
  final ui.Color currentLine;

  /// 1:1: `editor.inactiveLineHighlightBackground` — the current line's fill
  /// while the editor is unfocused (`currentLineHighlight.ts:248-250`).
  /// Null falls back to [currentLine], the registry default
  /// (`editorColorRegistry.ts:15` registers it with `editorLineHighlight`).
  final ui.Color? inactiveLineHighlight;
  final ui.Color? currentLineBorder;
  final ui.Color? indentGuide;
  final ui.Color? indentGuideActive;
  final ui.Color? cursor;

  /// 1:1: `editorCursor.background` — glyph color painted inside a block caret.
  final ui.Color? cursorBackground;
  final ui.Color? scrollbarSlider;
  final ui.Color? scrollbarSliderHover;
  final ui.Color? scrollbarSliderActive;
  final ui.Color? minimapSlider;

  /// 1:1: `minimap.background` — the minimap canvas background override.
  /// Null when the theme does not set it (upstream's default is `null`), in
  /// which case the minimap falls back to the token colour table's
  /// `DefaultBackground` (`MinimapOptions._getMinimapBackground`,
  /// `browser/viewParts/minimap/minimap.ts:158-164`).
  final ui.Color? minimapBackground;

  /// `.mtkoverflow` foreground (`button.foreground` with the CSS
  /// undefined-variable fallback). The read-only view uses it for the
  /// `Show more` suffix span; null falls back to [foreground].
  final ui.Color? buttonForeground;

  /// `.mtkoverflow` background (`button.background` with the CSS
  /// undefined-variable fallback `editor.background`); null falls back to
  /// [background].
  final ui.Color? buttonBackground;

  /// `.mtkoverflow:hover` background (`button.hoverBackground`); null falls
  /// back to the resolved base button background.
  final ui.Color? buttonHoverBackground;

  /// `.mtkoverflow` border (`contrastBorder`); null falls back to `currentColor`
  /// (the resolved button foreground), like CSS' undefined-variable handling.
  final ui.Color? buttonBorder;
}

/// Convenience: the current line for a caret-only selection.
///
/// 1:1: `ViewCursor.getPosition()`'s line.
int caretLine(Range selection) => selection.startLineNumber;
