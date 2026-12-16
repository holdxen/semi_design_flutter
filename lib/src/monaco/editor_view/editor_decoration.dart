// Decorations painted *under* the glyphs: whole-line backgrounds, inline
// character highlights, and the diagonal fill used by a side-by-side diff.
//
// 1:1 reference: Monaco's `DecorationsOverlay` (the `Decorations` entry in
// `contentViewOverlays`, painted after indent guides and before `ViewLines`).
// The diff editor feeds three decoration shapes into it:
//
//   * `isWholeLine` decorations (`line-insert` / `line-delete`) — a full-width
//     strip per line;
//   * inline decorations (`char-insert` / `char-delete`) — a rectangle covering a
//     character range;
//   * `diffEditor.diagonalFill` for the empty alignment rows on the side that has
//     no line for a pairing.

import 'dart:ui' show Color;

import '../textbuffer/range.dart';

/// What a decoration paints.
enum EditorDecorationKind {
  /// A full-width strip for every line in [EditorDecoration.range].
  line,

  /// A character-range rectangle (`range` columns are respected).
  inline,

  /// A full-width strip filled with diagonal lines (Monaco's diagonal fill).
  spacer,

  /// An underline along the bottom of a character range (diagnostics).
  underline,

  /// A fill + outline around a bracket (Monaco's bracket-match highlight).
  bracketMatch,
}

/// One decoration, expressed in the coordinates of the document being painted.
class EditorDecoration {
  const EditorDecoration({
    required this.range,
    required this.color,
    required this.kind,
    this.borderColor,
  });

  /// A whole-line background.
  const EditorDecoration.line({required this.range, required this.color})
    : kind = EditorDecorationKind.line,
      borderColor = null;

  /// A character-range background.
  const EditorDecoration.inline({required this.range, required this.color})
    : kind = EditorDecorationKind.inline,
      borderColor = null;

  /// A diagonal-filled whole-line strip.
  const EditorDecoration.spacer({required this.range, required this.color})
    : kind = EditorDecorationKind.spacer,
      borderColor = null;

  /// An underline along the bottom of the range (diagnostics).
  const EditorDecoration.underline({required this.range, required this.color})
    : kind = EditorDecorationKind.underline,
      borderColor = null;

  /// A bracket-match highlight with a fill and an outline.
  const EditorDecoration.bracketMatch({
    required this.range,
    required this.color,
    required this.borderColor,
  }) : kind = EditorDecorationKind.bracketMatch;

  /// 1-based range. For [EditorDecorationKind.line] and
  /// [EditorDecorationKind.spacer] only the line numbers are read; for
  /// [EditorDecorationKind.inline] the columns select the highlighted characters.
  final Range range;

  final Color color;
  final EditorDecorationKind kind;
  final Color? borderColor;

  @override
  String toString() => 'EditorDecoration(${kind.name}, $range, $color)';
}
