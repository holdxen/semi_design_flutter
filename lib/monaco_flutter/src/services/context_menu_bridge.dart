import 'package:flutter/material.dart';

import '../controller/editor_command.dart';
import '../controller/monaco_editor_controller.dart';
import '../input/clipboard.dart';

/// Builds and shows the editor's right-click context menu from the command
/// registry. Items are enabled/disabled via each command's `canRun` predicate.
class ContextMenuBridge {
  ContextMenuBridge({
    required this.controller,
    this.onChanged,
    this.clipboard = const PlatformEditorClipboard(),
  });

  final MonacoEditorController controller;
  final VoidCallback? onChanged;
  final EditorClipboard clipboard;

  /// Menu layout; `null` entries are separators.
  static const List<String?> defaultLayout = <String?>[
    'undo',
    'redo',
    null,
    'cut',
    'copy',
    'paste',
    null,
    'selectAll',
    null,
    'addCursorAbove',
    'addCursorBelow',
    'clearSecondaryCursors',
  ];

  EditorCommandContext get _context => EditorCommandContext(
        controller: controller,
        clipboard: clipboard,
        onChanged: onChanged,
      );

  /// The list of (commandId, enabled) that would appear, for testing.
  List<({String id, bool enabled})> entries() {
    final EditorCommandContext ctx = _context;
    final List<({String id, bool enabled})> result = <({String id, bool enabled})>[];
    for (final String? id in defaultLayout) {
      if (id == null) continue;
      final EditorCommand? cmd = controller.commands[id];
      if (cmd == null) continue;
      result.add((id: id, enabled: controller.commands.canExecute(id, ctx)));
    }
    return result;
  }

  Future<String?> showMenuAt(BuildContext context, Offset globalPosition) async {
    final EditorCommandContext ctx = _context;
    final List<PopupMenuEntry<String>> items = <PopupMenuEntry<String>>[];
    for (final String? id in defaultLayout) {
      if (id == null) {
        items.add(const PopupMenuDivider());
        continue;
      }
      final EditorCommand? cmd = controller.commands[id];
      if (cmd == null) continue;
      items.add(PopupMenuItem<String>(
        value: id,
        enabled: controller.commands.canExecute(id, ctx),
        child: Text(cmd.label),
      ));
    }

    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final Size size = overlay.size;
    final String? selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        size.width - globalPosition.dx,
        size.height - globalPosition.dy,
      ),
      items: items,
    );
    if (selected != null) {
      controller.executeCommand(selected, clipboard: clipboard, onChanged: onChanged);
    }
    return selected;
  }
}
