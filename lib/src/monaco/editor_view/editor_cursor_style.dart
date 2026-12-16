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
/// `editorCursor.background`; when absent Monaco uses `caret.opposite()`.
Color cursorGlyphColor(Color cursor, {Color? background}) =>
    background ??
    (cursor.computeLuminance() > 0.5
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF));
