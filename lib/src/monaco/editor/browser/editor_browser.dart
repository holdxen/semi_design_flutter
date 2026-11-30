// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/editorBrowser.ts @bfbf12b (1545 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations:
//   - The source is overwhelmingly type-level (37 `export interface` /
//     `export type` declarations). They are erased per the repo convention
//     (see `common/model.dart`); only the runtime surface is ported:
//     5 const enums + 6 type guards/accessors.
// ---------------------------------------------------------------------------

import '../common/editor_common.dart' show EditorType;

/// 1:1: `export const enum ContentWidgetPositionPreference`
class ContentWidgetPositionPreference {
  const ContentWidgetPositionPreference._();

  /// Place the content widget exactly at a position
  static const int EXACT = 0;
  /// Place the content widget above a position
  static const int ABOVE = 1;
  /// Place the content widget below a position
  static const int BELOW = 2;
}

/// 1:1: `export const enum OverlayWidgetPositionPreference`
class OverlayWidgetPositionPreference {
  const OverlayWidgetPositionPreference._();

  /// Position the overlay widget in the top right corner
  static const int TOP_RIGHT_CORNER = 0;
  /// Position the overlay widget in the bottom right corner
  static const int BOTTOM_RIGHT_CORNER = 1;
  /// Position the overlay widget in the top center
  static const int TOP_CENTER = 2;
}

/// 1:1: `export const enum MouseTargetType`
class MouseTargetType {
  const MouseTargetType._();

  /// Mouse is on top of an unknown element.
  static const int UNKNOWN = 0;
  /// Mouse is on top of the textarea used for input.
  static const int TEXTAREA = 1;
  /// Mouse is on top of the glyph margin
  static const int GUTTER_GLYPH_MARGIN = 2;
  /// Mouse is on top of the line numbers
  static const int GUTTER_LINE_NUMBERS = 3;
  /// Mouse is on top of the line decorations
  static const int GUTTER_LINE_DECORATIONS = 4;
  /// Mouse is on top of the whitespace left in the gutter by a view zone.
  static const int GUTTER_VIEW_ZONE = 5;
  /// Mouse is on top of text in the content.
  static const int CONTENT_TEXT = 6;
  /// Mouse is on top of empty space in the content (e.g. after line text or
  /// below last line)
  static const int CONTENT_EMPTY = 7;
  /// Mouse is on top of a view zone in the content.
  static const int CONTENT_VIEW_ZONE = 8;
  /// Mouse is on top of a content widget.
  static const int CONTENT_WIDGET = 9;
  /// Mouse is on top of the decorations overview ruler.
  static const int OVERVIEW_RULER = 10;
  /// Mouse is on top of a scrollbar.
  static const int SCROLLBAR = 11;
  /// Mouse is on top of an overlay widget.
  static const int OVERLAY_WIDGET = 12;
  /// Mouse is outside of the editor.
  static const int OUTSIDE_EDITOR = 13;
}

/// 1:1: `export const enum DiffEditorState`
class DiffEditorState {
  const DiffEditorState._();

  static const int Idle = 0;
  static const int ComputingDiff = 1;
  static const int DiffComputed = 2;
}

/// 1:1: `export function isCodeEditor`
bool isCodeEditor(Object? thing) {
  if (thing != null && _hasGetEditorType(thing)) {
    return (thing as dynamic).getEditorType() == EditorType.ICodeEditor;
  } else {
    return false;
  }
}

/// 1:1: `export function isDiffEditor`
bool isDiffEditor(Object? thing) {
  if (thing != null && _hasGetEditorType(thing)) {
    return (thing as dynamic).getEditorType() == EditorType.IDiffEditor;
  } else {
    return false;
  }
}

/// 1:1: `export function isCompositeEditor`
bool isCompositeEditor(Object? thing) =>
    thing != null &&
    thing is Object &&
    _hasOnDidChangeActiveEditor(thing);

/// 1:1: `export function getCodeEditor`
Object? getCodeEditor(Object? thing) {
  if (isCodeEditor(thing)) {
    return thing;
  }

  if (isDiffEditor(thing)) {
    return (thing as dynamic).getModifiedEditor() as Object?;
  }

  if (isCompositeEditor(thing) &&
      isCodeEditor((thing as dynamic).activeCodeEditor as Object?)) {
    return (thing as dynamic).activeCodeEditor as Object?;
  }

  return null;
}

/// 1:1: `export function getIEditor`
Object? getIEditor(Object? thing) {
  if (isCodeEditor(thing) || isDiffEditor(thing)) {
    return thing;
  }

  return null;
}

/// 1:1: `export function isIOverlayWidgetPositionCoordinates`
bool isIOverlayWidgetPositionCoordinates(Object? thing) =>
    thing != null &&
    thing is Object &&
    _hasTopLeft(thing);


/// JS property access on a missing member yields `undefined`; Dart throws.
/// Each helper performs the dynamic access inside a try/catch to bridge that.
bool _hasGetEditorType(Object thing) {
  try {
    return (thing as dynamic).getEditorType is Function;
  } catch (_) {
    return false;
  }
}

bool _hasOnDidChangeActiveEditor(Object thing) {
  try {
    return (thing as dynamic).onDidChangeActiveEditor is Function;
  } catch (_) {
    return false;
  }
}

bool _hasTopLeft(Object thing) {
  try {
    final dynamic d = thing;
    return d.top is num && d.left is num;
  } catch (_) {
    return false;
  }
}
