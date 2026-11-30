import 'dart:async' show FutureOr, unawaited;

import 'package:flutter/foundation.dart' show VoidCallback;

import '../input/clipboard.dart';
import 'monaco_editor_controller.dart';

/// Execution context passed to an [EditorCommand].
class EditorCommandContext {
  const EditorCommandContext({
    required this.controller,
    required this.clipboard,
    this.onChanged,
  });

  final MonacoEditorController controller;
  final EditorClipboard clipboard;
  final VoidCallback? onChanged;
}

/// A named, executable editor action.
class EditorCommand {
  const EditorCommand({
    required this.id,
    required this.label,
    required this.run,
    this.canRun,
  });

  final String id;
  final String label;

  /// The action. May be synchronous or return a `Future`.
  final FutureOr<void> Function(EditorCommandContext ctx) run;

  /// Optional enablement predicate (e.g. `canUndo`, `!readOnly`).
  final bool Function(EditorCommandContext ctx)? canRun;
}

/// A registry of [EditorCommand]s keyed by id.
///
/// Users can [register] custom commands; the built-in set is produced by
/// [EditorCommandRegistry.standard].
class EditorCommandRegistry {
  EditorCommandRegistry();

  final Map<String, EditorCommand> _commands = <String, EditorCommand>{};

  void register(EditorCommand command) {
    _commands[command.id] = command;
  }

  void registerAll(Iterable<EditorCommand> commands) {
    for (final EditorCommand c in commands) {
      register(c);
    }
  }

  EditorCommand? operator [](String id) => _commands[id];

  bool contains(String id) => _commands.containsKey(id);

  Iterable<EditorCommand> get all => _commands.values;

  bool canExecute(String id, EditorCommandContext ctx) {
    final EditorCommand? cmd = _commands[id];
    if (cmd == null) return false;
    final bool Function(EditorCommandContext)? canRun = cmd.canRun;
    return canRun == null || canRun(ctx);
  }

  /// Executes [id] against [ctx]. Returns `false` when unknown or disabled.
  bool execute(String id, EditorCommandContext ctx) {
    final EditorCommand? cmd = _commands[id];
    if (cmd == null) return false;
    final bool Function(EditorCommandContext)? canRun = cmd.canRun;
    if (canRun != null && !canRun(ctx)) return false;
    final FutureOr<void> result = cmd.run(ctx);
    if (result is Future<void>) unawaited(result);
    return true;
  }

  /// The default command set used by the editor.
  factory EditorCommandRegistry.standard() {
    final EditorCommandRegistry r = EditorCommandRegistry();
    void changed(EditorCommandContext c) => c.onChanged?.call();

    r.registerAll(<EditorCommand>[
      EditorCommand(
        id: 'undo',
        label: 'Undo',
        canRun: (EditorCommandContext c) => c.controller.canUndo,
        run: (EditorCommandContext c) {
          c.controller.undo();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'redo',
        label: 'Redo',
        canRun: (EditorCommandContext c) => c.controller.canRedo,
        run: (EditorCommandContext c) {
          c.controller.redo();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'selectAll',
        label: 'Select All',
        run: (EditorCommandContext c) {
          c.controller.selectAll();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'deleteLeft',
        label: 'Delete Left',
        canRun: (EditorCommandContext c) => !c.controller.readOnly,
        run: (EditorCommandContext c) {
          c.controller.deleteBackward();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'deleteRight',
        label: 'Delete Right',
        canRun: (EditorCommandContext c) => !c.controller.readOnly,
        run: (EditorCommandContext c) {
          c.controller.deleteForward();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'copy',
        label: 'Copy',
        canRun: (EditorCommandContext c) => c.controller.selectedText.isNotEmpty,
        run: (EditorCommandContext c) async {
          final String text = c.controller.selectedText;
          if (text.isNotEmpty) await c.clipboard.writeText(text);
        },
      ),
      EditorCommand(
        id: 'cut',
        label: 'Cut',
        canRun: (EditorCommandContext c) =>
            !c.controller.readOnly && c.controller.selectedText.isNotEmpty,
        run: (EditorCommandContext c) async {
          final String text = c.controller.selectedText;
          if (text.isEmpty) return;
          await c.clipboard.writeText(text);
          c.controller.deleteBackward();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'paste',
        label: 'Paste',
        canRun: (EditorCommandContext c) => !c.controller.readOnly,
        run: (EditorCommandContext c) async {
          final String? text = await c.clipboard.readText();
          if (text != null && text.isNotEmpty) {
            c.controller.insertText(text);
            changed(c);
          }
        },
      ),
      EditorCommand(
        id: 'addCursorAbove',
        label: 'Add Cursor Above',
        run: (EditorCommandContext c) {
          c.controller.addCursorAbove();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'addCursorBelow',
        label: 'Add Cursor Below',
        run: (EditorCommandContext c) {
          c.controller.addCursorBelow();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'clearSecondaryCursors',
        label: 'Clear Secondary Cursors',
        run: (EditorCommandContext c) {
          c.controller.clearSecondarySelections();
          changed(c);
        },
      ),
      EditorCommand(
        id: 'find',
        label: 'Find',
        run: (EditorCommandContext c) => c.controller.toggleFind(),
      ),
      EditorCommand(
        id: 'moveLeft',
        label: 'Move Left',
        run: (EditorCommandContext c) => c.controller.moveCursor(0, -1),
      ),
      EditorCommand(
        id: 'moveRight',
        label: 'Move Right',
        run: (EditorCommandContext c) => c.controller.moveCursor(0, 1),
      ),
      EditorCommand(
        id: 'moveUp',
        label: 'Move Up',
        run: (EditorCommandContext c) => c.controller.moveCursor(-1, 0),
      ),
      EditorCommand(
        id: 'moveDown',
        label: 'Move Down',
        run: (EditorCommandContext c) => c.controller.moveCursor(1, 0),
      ),
    ]);
    return r;
  }
}
