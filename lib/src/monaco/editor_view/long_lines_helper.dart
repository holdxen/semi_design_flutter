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
