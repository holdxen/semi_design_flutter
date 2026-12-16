// 1:1 semantics for `contrib/middleScroll/browser/middleScrollController.ts`.
//
// Monaco scrolls the editor while the middle mouse button is held down:
//
//   * the press must be on the middle button and `scrollOnMiddleClick` must be
//     enabled;
//   * movement is measured from the press point and the first 5px on each axis
//     are swallowed (`Point.withThreshold(5)`);
//   * every animation frame the editor scrolls by `mouseDelta * frameMs / 32`,
//     so a frame that took twice as long scrolls twice as far;
//   * the drag direction is reported as `n`/`s`/`w`/`e` (combined, e.g. `se`)
//     and shown through the scroll dot/`data-scroll-direction` attribute;
//   * releasing the mouse ends the session only after it actually scrolled;
//     any keydown or a later press clears a lingering session.
//
// The arithmetic lives here so it can be tested without a widget; the view only
// owns the gesture lifecycle and ticker.

import 'dart:ui' show Offset;

/// Pixels of pointer movement swallowed before middle-drag scrolling starts.
///
/// 1:1: `mousePos.subtract(initialPos).withThreshold(5)`.
const double kMiddleScrollThreshold = 5;

/// The reference frame duration. Upstream scrolls by `mouseDelta` every 32ms,
/// scaling by `frameDurationMs / 32` for frames that took longer or shorter.
const double kMiddleScrollReferenceFrameMs = 32;

/// Default frame duration used for the very first tick when the ticker reports
/// zero elapsed time. Upstream's first animation frame arrives ~16ms after the
/// press; Flutter's [Ticker] reports zero elapsed on its first tick.
const Duration kMiddleScrollFirstFrame = Duration(milliseconds: 16);

/// Whether the middle button press should start a scroll session.
bool middleScrollEnabled(Object? scrollOnMiddleClickOption) =>
    scrollOnMiddleClickOption == true;

/// Scroll delta after the 5px dead zone.
///
/// Each axis is independent: a 4px diagonal movement yields zero on both axes,
/// a 20px movement yields 15px.
Offset middleScrollDelta(
  Offset mousePosition,
  Offset initialPosition, {
  double threshold = kMiddleScrollThreshold,
}) {
  double axis(double value) {
    if (value > threshold) return value - threshold;
    if (value < -threshold) return value + threshold;
    return 0;
  }

  return Offset(
    axis(mousePosition.dx - initialPosition.dx),
    axis(mousePosition.dy - initialPosition.dy),
  );
}

/// Scales [mouseDelta] by the frame duration (`frameMs / 32`).
Offset middleScrollFrameDelta(Offset mouseDelta, Duration frameDuration) {
  final double factor =
      frameDuration.inMicroseconds / (kMiddleScrollReferenceFrameMs * 1000);
  return Offset(mouseDelta.dx * factor, mouseDelta.dy * factor);
}

/// `data-scroll-direction`: `n`/`s` for vertical, `w`/`e` for horizontal.
String middleScrollDirection(Offset mouseDelta) {
  final StringBuffer buffer = StringBuffer();
  if (mouseDelta.dy < 0) {
    buffer.write('n');
  } else if (mouseDelta.dy > 0) {
    buffer.write('s');
  }
  if (mouseDelta.dx < 0) {
    buffer.write('w');
  } else if (mouseDelta.dx > 0) {
    buffer.write('e');
  }
  return buffer.toString();
}

/// State of one middle-button drag.
///
/// Mirrors the upstream `scrollingSession` object: it records the press point
/// (for the dot) and whether the session has scrolled yet (which decides
/// whether releasing the button ends it).
class MiddleScrollSession {
  MiddleScrollSession({required this.pointer, required this.initialPosition})
    : mousePosition = initialPosition;

  /// Pointer that started the session.
  final int pointer;

  /// Press point in editor-local coordinates; the dot is drawn here.
  final Offset initialPosition;

  /// Latest pointer position in editor-local coordinates.
  Offset mousePosition;

  /// Whether any frame produced a non-zero scroll delta.
  bool didScroll = false;

  /// Whether the initiating pointer is still down. The session can outlive the
  /// release when no scrolling happened (upstream keeps it until the next press
  /// or keydown).
  bool pointerDown = true;

  /// Current movement after the dead zone.
  Offset get deltaAfterThreshold =>
      middleScrollDelta(mousePosition, initialPosition);

  /// Current direction (`n`/`s`/`w`/`e`), empty when inside the dead zone.
  String get direction => middleScrollDirection(deltaAfterThreshold);
}
