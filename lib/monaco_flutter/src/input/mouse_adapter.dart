import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/services.dart' show HardwareKeyboard;

import '../controller/monaco_editor_controller.dart';

/// Resolves a viewport-local pixel offset to a document position.
typedef PositionResolver = MonacoPosition Function(Offset localPosition);

/// Translates pointer gestures into selection operations.
///
/// Tap → set caret; double-tap → select word; drag → extend selection from the
/// press anchor. Scrolling on drag (read-only mode) stays in the widget.
class MouseAdapter {
  MouseAdapter({
    required this.controller,
    required this.resolvePosition,
    this.onChanged,
  });

  final MonacoEditorController controller;
  final PositionResolver resolvePosition;
  final VoidCallback? onChanged;

  MonacoPosition? _anchor;

  bool get isEditable => !controller.readOnly;

  void onTap(Offset localPosition) {
    final MonacoPosition pos = resolvePosition(localPosition);
    if (!controller.readOnly && HardwareKeyboard.instance.isAltPressed) {
      // Alt+click adds a secondary cursor (Monaco-style).
      controller.addCursorAt(pos);
    } else {
      controller.setCursor(pos);
    }
    onChanged?.call();
  }

  void onDoubleTap(Offset localPosition) {
    final MonacoPosition pos = resolvePosition(localPosition);
    final ({MonacoPosition start, MonacoPosition end})? word = wordRangeAt(pos);
    if (word != null) {
      controller.setSelection(MonacoSelection(word.start, word.end));
    } else {
      controller.setCursor(pos);
    }
    onChanged?.call();
  }

  /// Touch long-press selects the word under the pointer.
  void onLongPress(Offset localPosition) => onDoubleTap(localPosition);

  void onPanStart(Offset localPosition) {
    _anchor = resolvePosition(localPosition);
    controller.setCursor(_anchor!);
    onChanged?.call();
  }

  void onPanUpdate(Offset localPosition) {
    final MonacoPosition? anchor = _anchor;
    if (anchor == null) return;
    controller.setSelection(MonacoSelection(anchor, resolvePosition(localPosition)));
    onChanged?.call();
  }

  void onPanEnd() {
    _anchor = null;
  }

  /// Returns the word (identifier-ish run) around [pos], or null if none.
  ({MonacoPosition start, MonacoPosition end})? wordRangeAt(MonacoPosition pos) {
    final String line = controller.lineAt(pos.lineNumber);
    bool isWord(int c) =>
        (c >= 0x30 && c <= 0x39) ||
        (c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        c == 0x5F;

    int i = (pos.column - 1).clamp(0, line.length);
    if (i > 0 && (i == line.length || !isWord(line.codeUnitAt(i)))) i--;
    if (line.isEmpty || !isWord(line.codeUnitAt(i))) return null;

    int start = i;
    while (start > 0 && isWord(line.codeUnitAt(start - 1))) {
      start--;
    }
    int end = i;
    while (end < line.length && isWord(line.codeUnitAt(end))) {
      end++;
    }
    return (
      start: MonacoPosition(pos.lineNumber, start + 1),
      end: MonacoPosition(pos.lineNumber, end + 1),
    );
  }
}
