import 'dart:math' as math;

import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter/foundation.dart' show VoidCallback;

import '../controller/monaco_editor_controller.dart';

/// Abstraction over the system clipboard so adapters stay testable.
abstract class EditorClipboard {
  Future<String?> readText();
  Future<void> writeText(String text);
}

/// [EditorClipboard] backed by Flutter's `Clipboard` service.
class PlatformEditorClipboard implements EditorClipboard {
  const PlatformEditorClipboard();

  @override
  Future<String?> readText() async =>
      (await Clipboard.getData('text/plain'))?.text;

  @override
  Future<void> writeText(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}

/// Translates hardware [KeyEvent]s into [MonacoEditorController] operations.
///
/// Handles navigation (arrows / page / home / end, with shift-extend),
/// undo/redo, select-all and clipboard shortcuts. Printable characters and
/// Backspace/Enter are intentionally *not* handled here — they flow through the
/// platform text-input pipeline (see `MonacoTextInputBridge`).
class KeyboardAdapter {
  KeyboardAdapter({
    required this.controller,
    this.clipboard = const PlatformEditorClipboard(),
    this.onChanged,
  });

  final MonacoEditorController controller;
  final EditorClipboard clipboard;
  final VoidCallback? onChanged;

  KeyEventResult handleKey(
    KeyEvent event, {
    required double viewportHeight,
    required double lineHeight,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final LogicalKeyboardKey key = event.logicalKey;
    final bool shift = HardwareKeyboard.instance.isShiftPressed;
    final bool alt = HardwareKeyboard.instance.isAltPressed;
    final bool mod = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final MonacoPosition active = controller.selection.active;
    final int page =
        math.max(1, (viewportHeight / lineHeight).floor() - 1);

    if (mod) {
      if (key == LogicalKeyboardKey.keyZ) {
        shift ? controller.redo() : controller.undo();
        onChanged?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        controller.redo();
        onChanged?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyA) {
        controller.selectAll();
        onChanged?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC) {
        copy();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX) {
        cut();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV) {
        paste();
        return KeyEventResult.handled;
      }
    }

    if (alt && key == LogicalKeyboardKey.arrowUp) {
      controller.addCursorAbove();
      onChanged?.call();
      return KeyEventResult.handled;
    }
    if (alt && key == LogicalKeyboardKey.arrowDown) {
      controller.addCursorBelow();
      onChanged?.call();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.arrowDown) return _nav(1, 0, shift);
    if (key == LogicalKeyboardKey.arrowUp) return _nav(-1, 0, shift);
    if (key == LogicalKeyboardKey.arrowLeft) return _nav(0, -1, shift);
    if (key == LogicalKeyboardKey.arrowRight) return _nav(0, 1, shift);
    if (key == LogicalKeyboardKey.pageDown) return _nav(page, 0, shift);
    if (key == LogicalKeyboardKey.pageUp) return _nav(-page, 0, shift);
    if (key == LogicalKeyboardKey.home) {
      return _navTo(active.lineNumber, 1, shift);
    }
    if (key == LogicalKeyboardKey.end) {
      return _navTo(
          active.lineNumber, controller.lineLength(active.lineNumber) + 1, shift);
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _nav(int dLine, int dColumn, bool extend) {
    controller.moveCursor(dLine, dColumn, extend: extend);
    onChanged?.call();
    return KeyEventResult.handled;
  }

  KeyEventResult _navTo(int line, int column, bool extend) {
    final MonacoPosition target = MonacoPosition(line, column);
    controller.setSelection(extend
        ? MonacoSelection(controller.selection.anchor, target)
        : MonacoSelection.caret(target));
    onChanged?.call();
    return KeyEventResult.handled;
  }

  Future<void> copy() async {
    final String text = controller.selectedText;
    if (text.isEmpty) return;
    await clipboard.writeText(text);
  }

  Future<void> cut() async {
    final ({int start, int end}) r = controller.selectionOffsets;
    if (r.start == r.end) return;
    await copy();
    controller.deleteBackward();
    onChanged?.call();
  }

  Future<void> paste() async {
    final String? text = await clipboard.readText();
    if (text != null && text.isNotEmpty) {
      controller.insertText(text);
      onChanged?.call();
    }
  }
}
