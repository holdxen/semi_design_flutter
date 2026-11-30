import 'dart:ui' show Offset, Size;

/// The single seam between the ported Monaco engine and Flutter.
///
/// The engine must never touch `dart:ui` / `package:flutter` directly. Instead
/// it asks the host for the small set of primitives it needs (viewport size,
/// text measurement, coordinate transforms, frame scheduling, IME toggling).
///
/// M0 defines the contract; later milestones add the remaining primitives
/// (overlays, clipboard, accessibility announcements, ...).
abstract class IMonacoHost {
  /// The current viewport (editor content box) size in logical pixels.
  Size get viewportSize;

  /// Effective line height in logical pixels.
  double get lineHeight;

  /// Measures the advance width of [text] with the editor's text style.
  double measureTextWidth(String text);

  /// Maps a 1-based line/column position to a viewport-relative offset.
  Offset positionToViewport(int lineNumber, int column);

  /// Maps a viewport-relative offset to a 1-based line/column position.
  ///
  /// The returned line is always clamped to `[1, lineCount]`.
  ({int lineNumber, int column}) viewportToPosition(Offset offset);

  /// Requests a repaint on the next frame.
  void requestFrame();

  /// Enables or disables the platform IME (soft keyboard / composition).
  void setImeEnabled(bool enabled);
}
