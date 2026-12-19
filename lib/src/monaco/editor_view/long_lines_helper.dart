// Rendering + click-to-expand semantics for `editor.stopRenderingLineAfter`.
//
// 1:1 references:
//   * `common/viewLayout/viewLineRenderer.ts` — when `stopRenderingLineAfter`
//     is non-negative and shorter than the line, the line is cut to that many
//     characters and a `Show more (<n> chars)` button is appended;
//   * `contrib/longLinesHelper/browser/longLinesHelper.ts` — mousedown on a
//     line whose clicked column is `>= stopRenderingLineAfter` updates the
//     option to `-1`, which re-renders the full line.
//
// The pure helpers live here so they can be tested without a widget and reused
// by both `EditorViewport` (rendering) and `MonacoEditorView` (click handling).

import 'package:flutter/widgets.dart' show Color, TextDecoration;

import 'display_text.dart';

/// Default of `editor.stopRenderingLineAfter`.
const int kDefaultStopRenderingLineAfter = 10000;

/// Sentinel meaning "render the whole line".
const int kStopRenderingLineAfterDisabled = -1;

/// Upstream `renderOverflowingCharCount`: `<n> chars`, `x.y KB`, `x.y MB`.
String formatOverflowingCharCount(int count) {
  if (count < 1024) return '$count chars';
  if (count < 1024 * 1024) return '${(count / 1024).toStringAsFixed(1)} KB';
  return '${(count / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// The `Show more (…)` suffix upstream appends to a truncated line.
String overflowingLineSuffix(int overflowingCharCount) =>
    'Show more (${formatOverflowingCharCount(overflowingCharCount)})';

/// Description of a line that has to be cut for rendering.
class RenderedLineTruncation {
  const RenderedLineTruncation({
    required this.limit,
    required this.overflowingCharCount,
    required this.suffix,
  });

  /// Number of characters of the original line that are rendered.
  final int limit;

  /// Number of characters hidden behind the `Show more` suffix.
  final int overflowingCharCount;

  /// The `Show more (…)` suffix appended after the rendered prefix.
  final String suffix;

  /// The full rendered text: the prefix plus the suffix.
  String applyTo(String text) => '${text.substring(0, limit)}$suffix';
}

/// Returns the truncation for [text], or null when the whole line is rendered.
///
/// A null [stopRenderingLineAfter] means the caller did not opt into the
/// option; a negative value is the upstream "render everything" sentinel.
RenderedLineTruncation? truncateLineForRendering(
  String text,
  int? stopRenderingLineAfter,
) {
  if (stopRenderingLineAfter == null ||
      stopRenderingLineAfter < 0 ||
      stopRenderingLineAfter >= text.length) {
    return null;
  }
  final int overflowing = text.length - stopRenderingLineAfter;
  return RenderedLineTruncation(
    limit: stopRenderingLineAfter,
    overflowingCharCount: overflowing,
    suffix: overflowingLineSuffix(overflowing),
  );
}

/// Upstream `LongLinesHelper`: expand when the clicked column is at or past the
/// truncation point on a line that is actually being truncated.
///
/// [column] is the 1-based model column under the pointer. Upstream compares
/// `position.column >= stopRenderingLineAfter` — i.e. the Nth character (1-based
/// offset N) already counts as "on the truncated line", and `-1` disables the
/// helper.
bool shouldExpandLineAfterClick({
  required int stopRenderingLineAfter,
  required int column,
}) => stopRenderingLineAfter >= 0 && column >= stopRenderingLineAfter;

// ---------------------------------------------------------------------------
// `Show more` button styling (`viewLines.css` `.mtkoverflow`)
// ---------------------------------------------------------------------------

/// `.mtkoverflow { border-width: 1px }`.
const double kOverflowingLineBorderWidth = 1.0;

/// `.mtkoverflow { border-radius: 2px }`.
const double kOverflowingLineBorderRadius = 2.0;

/// `.mtkoverflow { padding: 4px }`.
const double kOverflowingLinePadding = 4.0;

/// `.mtkoverflow { background-color: var(--vscode-button-background,
/// var(--vscode-editor-background)) }`.
const String kOverflowingLineBackgroundColorKey = 'button.background';

/// `.mtkoverflow { color: var(--vscode-button-foreground,
/// var(--vscode-editor-foreground)) }`.
const String kOverflowingLineForegroundColorKey = 'button.foreground';

/// `.mtkoverflow:hover { background-color: var(--vscode-button-hoverBackground)
/// }` (a missing variable keeps the base background).
const String kOverflowingLineHoverBackgroundColorKey = 'button.hoverBackground';

/// `.mtkoverflow { border-color: var(--vscode-contrastBorder) }`; an undefined
/// variable falls back to CSS `currentColor`, i.e. the button foreground.
const String kOverflowingLineBorderColorKey = 'contrastBorder';

/// The 0-based display column where the `Show more (…)` suffix starts.
///
/// Upstream truncates the raw line first and appends the suffix *after* the
/// rendered (whitespace/tab transformed) prefix, so the column is the display
/// width of that prefix, not its raw character count.
int overflowingSuffixDisplayColumn(String rawPrefix, int tabSize) =>
    visualColumnForRawIndex(rawPrefix, rawPrefix.length, tabSize);

/// The `Show more` button's width: the suffix text plus `.mtkoverflow`'s
/// horizontal padding and border.
double overflowingLineButtonWidth(int suffixLength, double charWidth) =>
    suffixLength * charWidth +
    2 * (kOverflowingLinePadding + kOverflowingLineBorderWidth);

/// Colours + decorations of the upstream `.mtkoverflow` button.
class OverflowingLineStyle {
  const OverflowingLineStyle({
    required this.background,
    required this.foreground,
    required this.border,
    required this.hoverBackground,
  });

  /// `--vscode-button-background` (fallback: editor background).
  final Color background;

  /// `--vscode-button-foreground` (fallback: editor foreground).
  final Color foreground;

  /// `--vscode-contrastBorder` (fallback: `currentColor` = [foreground]).
  final Color border;

  /// `--vscode-button-hoverBackground` (fallback: [background]).
  final Color hoverBackground;

  /// `.mtkoverflow:hover` swaps the background colour.
  Color backgroundFor({required bool hovered}) =>
      hovered ? hoverBackground : background;

  /// The paint counterpart of `.mtkoverflow { cursor: pointer }`: the suffix is
  /// underlined while hovered.
  TextDecoration decorationFor({required bool hovered}) =>
      hovered ? TextDecoration.underline : TextDecoration.none;
}
