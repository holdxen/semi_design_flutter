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
//     no line for a pairing;
//   * `selection-anchor` (`contrib/anchorSelect`) — a 2px bar at a collapsed
//     position; `bracketMatch` is shared with find/search highlights.
//   * `linked-editing-decoration` (`contrib/linkedEditing`) — the tinted
//     character-range rectangles of the current linked-editing session. Like
//     upstream's stylesheet rule it keeps a 1px minimum width so an empty
//     range stays visible.
//   * `unicode-highlight` (`contrib/unicodeHighlighter`) — a character-range
//     rectangle with a 1px border, matching upstream's
//     `.monaco-editor .unicode-highlight { border: 1px solid ...;
//     background-color: ... }` rule.
//   * `inline-progress` (`contrib/inlineProgress`) — the placeholder the
//     `inline-editor-progress-decoration` after-content decoration reserves at
//     the operation's anchor. Upstream paints no visible content (a 1em
//     inline-block span); the spinner is the content widget. The layer keeps
//     the decoration for layout/position queries and paints nothing for it.
//   * `value-set-replacement` (`contrib/inPlaceReplace`) — upstream's
//     `.valueSetReplacement` `outline: solid 2px editorBracketMatch.border`
//     around the freshly replaced value, shown for 350 ms.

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

  /// A 2px vertical bar at a collapsed position (Monaco's
  /// `selection-anchor` decoration from `contrib/anchorSelect`).
  anchor,

  /// A linked-editing range (`linked-editing-decoration` from
  /// `contrib/linkedEditing`).
  linkedEditing,

  /// A unicode highlight (`unicode-highlight` from `contrib/unicodeHighlighter`).
  unicodeHighlight,

  /// The inline progress placeholder (`inline-progress-widget` from
  /// `contrib/inlineProgress`). Positional only; see [EditorDecoration.inlineProgress].
  inlineProgress,

  /// The in-place replacement highlight (`valueSetReplacement` from
  /// `contrib/inPlaceReplace`): a 2px outline around the inserted value.
  valueSetReplacement,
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

  /// The selection-anchor marker: a 2px bar at a collapsed [range].
  ///
  /// Upstream selects the zero-width decoration with the `selection-anchor`
  /// class, whose stylesheet rule is `background-color: #007ACC; width: 2px`.
  const EditorDecoration.anchor({
    required this.range,
    this.color = const Color(0xFF007ACC),
  }) : kind = EditorDecorationKind.anchor,
       borderColor = null;

  /// A linked-editing range, painted with `editor.linkedEditingBackground`.
  ///
  /// Upstream's CSS gives `.linked-editing-decoration` a 1px minimum width so
  /// an empty range remains visible; the content-decoration layer implements
  /// that minimum while painting.
  const EditorDecoration.linkedEditing({
    required this.range,
    required this.color,
  }) : kind = EditorDecorationKind.linkedEditing,
       borderColor = null;

  /// A unicode-highlight range painted with a 1px border and an optional fill.
  ///
  /// Upstream's `.unicode-highlight` rule is
  /// `border: 1px solid editorUnicodeHighlight.border;
  /// background-color: editorUnicodeHighlight.background` (the background is
  /// unset/transparent by default). The content-decoration layer follows the
  /// same shape as [EditorDecoration.bracketMatch]: fill first, then a 1px
  /// stroke inset by half a pixel.
  const EditorDecoration.unicodeHighlight({
    required this.range,
    required this.color,
    this.borderColor,
  }) : kind = EditorDecorationKind.unicodeHighlight;

  /// The `valueSetReplacement` outline shown for 350 ms after
  /// `editor.action.inPlaceReplace.up/down`.
  ///
  /// Upstream's stylesheet rule is
  /// `.monaco-editor.vs .valueSetReplacement {
  ///   outline: solid 2px var(--vscode-editorBracketMatch-border); }`.
  /// [color] is that border colour ([EditorDecoration.borderColor] stays
  /// null because the outline is a single-colour stroke).
  const EditorDecoration.valueSetReplacement({
    required this.range,
    required this.color,
  }) : kind = EditorDecorationKind.valueSetReplacement,
       borderColor = null;

  /// An inline-progress placeholder anchored at an empty [range].
  ///
  /// Upstream's `inlineProgressDecoration` is a zero-width after-content
  /// decoration whose `inline-editor-progress-decoration` span reserves a 1em
  /// inline slot; the visible spinner is the `InlineProgressWidget` content
  /// widget at the same anchor. The content-decoration layer therefore paints
  /// nothing for this kind and only records it so the anchor participates in
  /// the decoration pipeline.
  const EditorDecoration.inlineProgress({
    required this.range,
    required this.color,
  }) : kind = EditorDecorationKind.inlineProgress,
       borderColor = null;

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
