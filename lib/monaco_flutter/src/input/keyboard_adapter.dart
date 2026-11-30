import 'dart:math' as math;

import 'package:flutter/services.dart'
    show
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter/foundation.dart' show VoidCallback;

import '../controller/editor_command.dart';
import '../controller/keybinding.dart';
import '../controller/monaco_editor_controller.dart';
import 'clipboard.dart';
import 'cursor_command.dart';

/// Translates hardware [KeyEvent]s into [MonacoEditorController] operations.
///
/// Resolves user-extensible chords via a [KeybindingRegistry] → [EditorCommand]
/// first, then falls back to built-in navigation (arrows / page / home / end,
/// with shift-extend). Printable characters and Backspace/Enter intentionally
/// flow through the platform text-input pipeline (see `MonacoTextInputBridge`).
class KeyboardAdapter {
  KeyboardAdapter({
    required this.controller,
    this.clipboard = const PlatformEditorClipboard(),
    this.onChanged,
    EditorCommandRegistry? commands,
    KeybindingRegistry? keybindings,
  })  : commands = commands ?? EditorCommandRegistry.standard(),
        keybindings = keybindings ?? KeybindingRegistry.standard();

  final MonacoEditorController controller;
  final EditorClipboard clipboard;
  final VoidCallback? onChanged;
  final EditorCommandRegistry commands;
  final KeybindingRegistry keybindings;

  KeyEventResult handleKey(
    KeyEvent event, {
    required double viewportHeight,
    required double lineHeight,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    // 0) Suggestion popup captures Up/Down/Enter/Esc while visible.
    final LogicalKeyboardKey key0 = event.logicalKey;
    final suggest = controller.suggestState;
    if (suggest != null && !suggest.isEmpty) {
      if (key0 == LogicalKeyboardKey.arrowDown) {
        controller.selectNextSuggest();
        onChanged?.call();
        return KeyEventResult.handled;
      }
      if (key0 == LogicalKeyboardKey.arrowUp) {
        controller.selectPrevSuggest();
        onChanged?.call();
        return KeyEventResult.handled;
      }
      if (key0 == LogicalKeyboardKey.enter ||
          key0 == LogicalKeyboardKey.numpadEnter) {
        controller.acceptSuggest();
        onChanged?.call();
        return KeyEventResult.handled;
      }
      if (key0 == LogicalKeyboardKey.escape) {
        controller.hideSuggestions();
        onChanged?.call();
        return KeyEventResult.handled;
      }
    }

    // 1) User-extensible keybindings → commands.
    final String? commandId = keybindings.resolve(event);
    if (commandId != null) {
      final EditorCommandContext ctx = EditorCommandContext(
        controller: controller,
        clipboard: clipboard,
        onChanged: onChanged,
      );
      if (commands.execute(commandId, ctx)) return KeyEventResult.handled;
    }

    // 2) Built-in navigation, expressed in the engine's command vocabulary.
    //
    // `cursorCommandForKey` decides *what* the key means (including the engine's
    // distinction between `cursorHome` and `cursorLeft`, and between a `line`
    // and a `page` move); this adapter only executes it.
    final int page = math.max(1, (viewportHeight / lineHeight).floor() - 1);
    final EditorCursorCommand? cursorCommand =
        cursorCommandForKey(event, pageSize: page);
    if (cursorCommand == null) return KeyEventResult.ignored;

    switch (cursorCommand.id) {
      case 'cursorHome':
      case 'cursorHomeSelect':
        return _navTo(
            controller.selection.active.lineNumber, 1, cursorCommand.id.endsWith('Select'));
      case 'cursorEnd':
      case 'cursorEndSelect':
        final int line = controller.selection.active.lineNumber;
        return _navTo(line, controller.lineLength(line) + 1,
            cursorCommand.id.endsWith('Select'));
      default:
        final ({int deltaLine, int deltaColumn}) delta =
            resolveCursorMove(cursorCommand, pageSize: page);
        return _nav(delta.deltaLine, delta.deltaColumn, cursorCommand.select);
    }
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
