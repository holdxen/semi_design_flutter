// Cursor appearance, shared by the canvas layer and the render object.
//
// 1:1 reference: `EditorOption.cursorStyle` / `cursorBlinking` in
// `editorOptions.ts`. The two enums live here rather than inside one of the
// implementations so a canvas-based layer and a `RenderBox`-based layer can both
// be driven by the same configuration without one importing the other.

import 'dart:ui' show Color;

/// 1:1: `EditorOption.cursorStyle`.
enum EditorCursorStyle {
  /// A vertical bar `editor.cursorWidth` wide.
  line,

  /// A vertical bar one pixel wide, regardless of `cursorWidth`.
  lineThin,

  /// A filled rectangle over the character.
  block,

  /// The outline of the block (used when the block would hide the glyph).
  blockOutline,

  /// A horizontal bar under the character.
  underline,

  /// A horizontal bar one pixel thick.
  underlineThin,
}

/// 1:1: `cursorStyleToString` (`editorOptions.ts:1665-1674`).
String editorCursorStyleToString(EditorCursorStyle style) {
  switch (style) {
    case EditorCursorStyle.line:
      return 'line';
    case EditorCursorStyle.block:
      return 'block';
    case EditorCursorStyle.underline:
      return 'underline';
    case EditorCursorStyle.lineThin:
      return 'line-thin';
    case EditorCursorStyle.blockOutline:
      return 'block-outline';
    case EditorCursorStyle.underlineThin:
      return 'underline-thin';
  }
}

/// 1:1: `EditorEnumOption.validate` + `cursorStyleFromString`
/// (`editorOptions.ts:1452-1459, 1679-1689, 6384-6390`): only the six allowed
/// strings convert; any other or non-string input falls back to
/// `TextEditorCursorStyle.Line` (`'line'`).
EditorCursorStyle editorCursorStyleFromString(Object? value) {
  switch (value) {
    case 'line':
      return EditorCursorStyle.line;
    case 'block':
      return EditorCursorStyle.block;
    case 'underline':
      return EditorCursorStyle.underline;
    case 'line-thin':
      return EditorCursorStyle.lineThin;
    case 'block-outline':
      return EditorCursorStyle.blockOutline;
    case 'underline-thin':
      return EditorCursorStyle.underlineThin;
    default:
      return EditorCursorStyle.line;
  }
}

/// 1:1: `EditorOption.cursorBlinking`.
enum EditorCursorBlinking {
  /// The caret is never painted.
  hidden,

  blink,

  /// Fade instead of pop.
  smooth,

  /// Blink in phase with the previous caret.
  phase,

  /// Grow/shrink.
  expand,

  /// Always visible.
  solid,
}

/// 1:1: `viewCursors.ts` cursor theming — block-caret glyphs use
/// `editorCursor.background` (`viewCursors.ts:461-466`); when absent Monaco uses
/// `caret.opposite()`, which is channel-wise inversion `RGBA(255-r, 255-g, 255-b, a)`
/// (`color.ts:474-476`), not a luminance-threshold black/white switch.
Color cursorGlyphColor(Color cursor, {Color? background}) =>
    background ??
    Color.from(
      alpha: cursor.a,
      red: (255 - (cursor.r * 255).round()) / 255.0,
      green: (255 - (cursor.g * 255).round()) / 255.0,
      blue: (255 - (cursor.b * 255).round()) / 255.0,
    );
