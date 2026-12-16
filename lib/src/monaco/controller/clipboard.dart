// Clipboard seam for the editor controller.
//
// The controller is pure Dart, so it cannot call Flutter's Clipboard directly.
// Hosts inject an implementation; `SemiCodeEditor` uses the default Flutter
// adapter, while tests use a synchronous in-memory fake.
import 'dart:async';

abstract interface class MonacoClipboard {
  Future<String?> readText();
  Future<void> writeText(String text);
}

/// A simple in-memory clipboard, useful in tests and headless hosts.
class MemoryMonacoClipboard implements MonacoClipboard {
  MemoryMonacoClipboard([this._text]);

  String? _text;

  String? get text => _text;

  @override
  Future<String?> readText() async => _text;

  @override
  Future<void> writeText(String text) async {
    _text = text;
  }
}
