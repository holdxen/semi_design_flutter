// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/color_picker/browser/hover_color_picker/hoverColorPicker.ts
// (15 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../browser/editor_browser.dart' show MouseTargetType;

/// 1:1: `ColorDecorationInjectedTextMarker` (colorDetector.ts pending).
final Object colorDecorationInjectedTextMarker = Object();

/// 1:1: `isOnColorDecorator(mouseEvent)`.
bool isOnColorDecorator(Object mouseEvent) {
  final dynamic e = mouseEvent;
  final Object? target = e.target;
  if (target == null) return false;
  final dynamic t = target;
  if (t.type != MouseTargetType.CONTENT_TEXT) return false;
  final dynamic detail = t.detail;
  if (detail == null) return false;
  final dynamic injectedText = detail.injectedText;
  if (injectedText == null) return false;
  final dynamic options = injectedText.options;
  if (options == null) return false;
  return identical(
      options.attachedData, colorDecorationInjectedTextMarker);
}
