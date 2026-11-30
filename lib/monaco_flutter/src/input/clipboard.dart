import 'package:flutter/services.dart' show Clipboard, ClipboardData;

/// Abstraction over the system clipboard so adapters/commands stay testable.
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
