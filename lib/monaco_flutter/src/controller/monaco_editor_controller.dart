import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../engine/engine_binding.dart';
import '../host/i_monaco_host.dart';
import 'monaco_editor_options.dart';
import 'monaco_theme.dart';

/// 1-based position inside the editor.
class MonacoPosition {
  const MonacoPosition(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  @override
  bool operator ==(Object other) =>
      other is MonacoPosition &&
      other.lineNumber == lineNumber &&
      other.column == column;

  @override
  int get hashCode => Object.hash(lineNumber, column);

  @override
  String toString() => 'MonacoPosition($lineNumber, $column)';
}

/// A selection between [anchor] and [active] (both 1-based).
class MonacoSelection {
  const MonacoSelection(this.anchor, this.active);

  final MonacoPosition anchor;
  final MonacoPosition active;

  bool get isEmpty => anchor == active;

  static MonacoSelection caret(MonacoPosition position) =>
      MonacoSelection(position, position);

  @override
  bool operator ==(Object other) =>
      other is MonacoSelection && other.anchor == anchor && other.active == active;

  @override
  int get hashCode => Object.hash(anchor, active);
}

/// Owns editor state and drives the (M0 in-memory) engine binding.
///
/// The controller is render-agnostic: it exposes plain Dart state and notifies
/// listeners. The Flutter widget listens and repaints.
class MonacoEditorController extends ChangeNotifier {
  MonacoEditorController({
    String text = '',
    this._languageId = 'plaintext',
    this._options = const MonacoEditorOptions(),
    this._theme = MonacoTheme.light,
    EngineBinding? binding,
  }) : _binding = binding ?? InMemoryEngineBinding(text) {
    if (binding != null) {
      _binding.setText(text);
    }
    _selection = MonacoSelection.caret(const MonacoPosition(1, 1));
  }

  final EngineBinding _binding;
  String _languageId;
  MonacoEditorOptions _options;
  MonacoTheme _theme;
  late MonacoSelection _selection;
  IMonacoHost? _host;
  int _version = 0;

  /// Monotonically increasing counter bumped on every content edit.
  ///
  /// Rendering caches (e.g. [LineLayoutCache]) compare against this to know
  /// when to invalidate laid-out line painters.
  int get version => _version;

  EngineBinding get engine => _binding;
  String get languageId => _languageId;
  MonacoEditorOptions get options => _options;
  MonacoTheme get theme => _theme;
  MonacoSelection get selection => _selection;
  IMonacoHost? get host => _host;

  String get text => _binding.text;
  int get lineCount => _binding.lineCount;
  String lineAt(int lineNumber) => _binding.lineAt(lineNumber);
  int lineLength(int lineNumber) => _binding.lineLength(lineNumber);

  /// Widest line length, used for M0 content sizing.
  int get widestLineLength {
    int widest = 1;
    for (int i = 1; i <= lineCount; i++) {
      final int len = lineLength(i);
      if (len > widest) widest = len;
    }
    return widest;
  }

  void attachHost(IMonacoHost? host) {
    _host = host;
  }

  void setText(String text) {
    if (text == _binding.text) return;
    _binding.setText(text);
    _version++;
    _selection = _clampSelection(_selection);
    notifyListeners();
  }

  void setSelection(MonacoSelection selection) {
    _selection = _clampSelection(selection);
    notifyListeners();
  }

  void setCursor(MonacoPosition position) {
    setSelection(MonacoSelection.caret(position));
  }

  void setOptions(MonacoEditorOptions options) {
    if (identical(options, _options)) return;
    _options = options;
    notifyListeners();
  }

  void setTheme(MonacoTheme theme) {
    _theme = theme;
    notifyListeners();
  }

  void setLanguageId(String languageId) {
    _languageId = languageId;
    notifyListeners();
  }

  MonacoSelection _clampSelection(MonacoSelection selection) {
    return MonacoSelection(
      _clampPosition(selection.anchor),
      _clampPosition(selection.active),
    );
  }

  MonacoPosition _clampPosition(MonacoPosition position) {
    final int line = position.lineNumber.clamp(1, lineCount < 1 ? 1 : lineCount);
    final int maxColumn = lineLength(line) + 1;
    final int column = position.column.clamp(1, maxColumn < 1 ? 1 : maxColumn);
    return MonacoPosition(line, column);
  }

  @override
  void dispose() {
    _binding.dispose();
    super.dispose();
  }
}
