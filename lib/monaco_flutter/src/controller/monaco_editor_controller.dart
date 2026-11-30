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
  final List<_EditSnapshot> _undoStack = <_EditSnapshot>[];
  final List<_EditSnapshot> _redoStack = <_EditSnapshot>[];
  bool _coalescing = false;
  static const int _maxUndo = 100;

  /// Monotonically increasing counter bumped on every content edit.
  ///
  /// Rendering caches (e.g. [LineLayoutCache]) compare against this to know
  /// when to invalidate laid-out line painters.
  int get version => _version;

  bool get readOnly => _options.readOnly;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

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
    _undoStack.clear();
    _redoStack.clear();
    _coalescing = false;
    _selection = _clampSelection(_selection);
    notifyListeners();
  }

  void setSelection(MonacoSelection selection) {
    final MonacoSelection clamped = _clampSelection(selection);
    if (clamped == _selection) return;
    _selection = clamped;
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

  // ---------------------------------------------------------------------------
  // Offset <-> position conversion
  // ---------------------------------------------------------------------------

  /// UTF-16 offset of [position] within the document.
  int offsetAt(MonacoPosition position) {
    final MonacoPosition p = _clampPosition(position);
    int offset = 0;
    for (int i = 1; i < p.lineNumber; i++) {
      offset += _binding.lineLength(i) + 1; // +1 for '\n'
    }
    return offset + (p.column - 1);
  }

  /// 1-based position at UTF-16 [offset].
  MonacoPosition positionAt(int offset) => _positionInText(_binding.text, offset);

  /// Offset range covered by the selection, always `start <= end`.
  ({int start, int end}) get selectionOffsets {
    final int a = offsetAt(_selection.anchor);
    final int b = offsetAt(_selection.active);
    return (start: a < b ? a : b, end: a < b ? b : a);
  }

  String get selectedText {
    final ({int start, int end}) r = selectionOffsets;
    return _binding.text.substring(r.start, r.end);
  }

  static MonacoPosition _positionInText(String text, int offset) {
    final int clamped = offset < 0 ? 0 : offset;
    int remaining = clamped;
    int lineStart = 0;
    for (int i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A /* \n */) {
        final int len = i - lineStart;
        if (remaining <= len) return MonacoPosition(_lineOf(text, lineStart), remaining + 1);
        remaining -= len + 1;
        lineStart = i + 1;
      }
    }
    final int len = text.length - lineStart;
    final int line = _lineOf(text, lineStart);
    return MonacoPosition(line, (remaining <= len ? remaining : len) + 1);
  }

  static int _lineOf(String text, int lineStart) {
    int line = 1;
    for (int i = 0; i < lineStart; i++) {
      if (text.codeUnitAt(i) == 0x0A) line++;
    }
    return line;
  }

  static bool _isHighSurrogate(int c) => c >= 0xD800 && c <= 0xDBFF;
  static bool _isLowSurrogate(int c) => c >= 0xDC00 && c <= 0xDFFF;

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  /// Inserts [text] at the current selection (replacing it if non-empty).
  void insertText(String text) {
    if (readOnly || text.isEmpty) return;
    final ({int start, int end}) r = selectionOffsets;
    _applyEdit(r.start, r.end, text);
  }

  /// Replaces the current selection with [text] (alias of [insertText]).
  void replaceSelection(String text) => insertText(text);

  /// Replaces the offset range `[start, end)` with [replacement].
  void replaceRange(int start, int end, String replacement,
      {MonacoSelection? selection}) {
    if (readOnly) return;
    _applyEdit(start, end, replacement, selection: selection);
  }

  void deleteBackward() {
    if (readOnly) return;
    final ({int start, int end}) r = selectionOffsets;
    if (r.start != r.end) {
      _applyEdit(r.start, r.end, '');
      return;
    }
    if (r.start <= 0) return;
    final String text = _binding.text;
    int start = r.start - 1;
    // Keep surrogate pairs intact.
    if (start > 0 &&
        _isHighSurrogate(text.codeUnitAt(start - 1)) &&
        _isLowSurrogate(text.codeUnitAt(start))) {
      start--;
    }
    _applyEdit(start, r.start, '');
  }

  void deleteForward() {
    if (readOnly) return;
    final ({int start, int end}) r = selectionOffsets;
    if (r.start != r.end) {
      _applyEdit(r.start, r.end, '');
      return;
    }
    final String text = _binding.text;
    if (r.end >= text.length) return;
    int end = r.end + 1;
    if (end < text.length &&
        _isHighSurrogate(text.codeUnitAt(r.end)) &&
        _isLowSurrogate(text.codeUnitAt(end))) {
      end++;
    }
    _applyEdit(r.start, end, '');
  }

  void _applyEdit(int start, int end, String replacement,
      {MonacoSelection? selection}) {
    if (readOnly) return;
    final String text = _binding.text;
    int s = start.clamp(0, text.length);
    int e = end.clamp(0, text.length);
    if (s > e) {
      final int t = s;
      s = e;
      e = t;
    }
    if (s == e && replacement.isEmpty) return;

    if (!_coalescing) _pushUndo();
    final String newText = text.replaceRange(s, e, replacement);
    _binding.setText(newText);
    _version++;
    _selection = _clampSelection(
      selection ??
          MonacoSelection.caret(_positionInText(newText, s + replacement.length)),
    );
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Undo / redo
  // ---------------------------------------------------------------------------

  /// Begins an IME composition: the first edit records one undo entry, and
  /// subsequent composing edits are coalesced into it.
  void beginComposition() {
    if (readOnly || _coalescing) return;
    _pushUndo();
    _coalescing = true;
  }

  /// Ends an IME composition so subsequent edits record separate undo entries.
  void endComposition() {
    _coalescing = false;
  }

  void _pushUndo() {
    _undoStack.add(_EditSnapshot(_binding.text, _selection));
    if (_undoStack.length > _maxUndo) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void undo() {
    if (readOnly || _undoStack.isEmpty) return;
    _redoStack.add(_EditSnapshot(_binding.text, _selection));
    final _EditSnapshot s = _undoStack.removeLast();
    _restore(s);
  }

  void redo() {
    if (readOnly || _redoStack.isEmpty) return;
    _undoStack.add(_EditSnapshot(_binding.text, _selection));
    final _EditSnapshot s = _redoStack.removeLast();
    _restore(s);
  }

  void _restore(_EditSnapshot s) {
    _coalescing = false;
    _binding.setText(s.text);
    _version++;
    _selection = _clampSelection(s.selection);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Cursor movement (used by keyboard adapter)
  // ---------------------------------------------------------------------------

  /// Moves the cursor by [deltaLine] / [deltaColumn].
  ///
  /// When [extend] is true the selection is extended (anchor kept).
  void moveCursor(int deltaLine, int deltaColumn, {bool extend = false}) {
    final MonacoPosition active = _selection.active;
    final int line =
        (active.lineNumber + deltaLine).clamp(1, lineCount < 1 ? 1 : lineCount);
    final int column = deltaColumn == 0
        ? active.column
        : active.column + deltaColumn;
    final MonacoPosition newActive = _clampPosition(MonacoPosition(line, column));
    _selection = _clampSelection(extend
        ? MonacoSelection(_selection.anchor, newActive)
        : MonacoSelection.caret(newActive));
    notifyListeners();
  }

  void selectAll() {
    final int last = lineCount < 1 ? 1 : lineCount;
    _selection = MonacoSelection(
      const MonacoPosition(1, 1),
      MonacoPosition(last, lineLength(last) + 1),
    );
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

/// Immutable snapshot for the in-memory undo stack.
class _EditSnapshot {
  const _EditSnapshot(this.text, this.selection);

  final String text;
  final MonacoSelection selection;
}
