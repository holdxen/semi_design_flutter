import 'package:flutter/foundation.dart' show VoidCallback;

import '../controller/monaco_editor_controller.dart';
import 'clipboard.dart';
import 'keyboard_adapter.dart';
import 'mouse_adapter.dart';

/// Facade grouping the keyboard and mouse adapters behind one object so the
/// widget only wires a single [InputAdapter]. (The IME/text-input bridge lives
/// separately in `MonacoTextInputBridge` because it owns a platform connection.)
class InputAdapter {
  InputAdapter({
    required MonacoEditorController controller,
    required PositionResolver resolvePosition,
    VoidCallback? onChanged,
    EditorClipboard clipboard = const PlatformEditorClipboard(),
  })  : keyboard = KeyboardAdapter(
          controller: controller,
          clipboard: clipboard,
          onChanged: onChanged,
        ),
        mouse = MouseAdapter(
          controller: controller,
          resolvePosition: resolvePosition,
          onChanged: onChanged,
        );

  final KeyboardAdapter keyboard;
  final MouseAdapter mouse;
}
